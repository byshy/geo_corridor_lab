import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:geo_corridor/geo_corridor.dart';
import 'package:geofence_foreground_service/constants/geofence_event_type.dart';
import 'package:geofence_foreground_service/exports.dart' as gfs;
import 'package:geofence_foreground_service/geofence_foreground_service.dart';
import 'package:geofence_foreground_service/models/zone.dart';
import 'package:geolocator/geolocator.dart';

import 'active_route.dart';
import 'background.dart';
import 'device.dart';
import 'log.dart';
import 'notify.dart';
import 'store.dart';
import 'words.dart';

/// Everything the app does. The pages only show it.
class Lab extends ChangeNotifier with WidgetsBindingObserver {
  Lab(this.store);

  final LabStore store;
  final _corridor = GeoCorridor.instance;
  final _plugin = GeofenceForegroundService();

  DeviceCheck? check;
  CorridorProgress? progress;
  ActiveRoute? active;
  Position? position;

  /// Where the device has been since the app was opened.
  final List<GeoPoint> track = [];

  /// Events since the app was opened, and where the device was.
  final List<(CorridorEvent, GeoPoint?)> events = [];

  /// What went wrong last, for the user to see.
  String? error;
  bool busy = false;

  StreamSubscription<Position>? _positions;
  String? _streamSettings;
  Timer? _refreshTimer;
  DateTime _lastBeat = DateTime.now();

  bool get isFollowing =>
      progress != null && progress!.status != CorridorStatus.arrived;

  /// iOS has room for 20 geofences, the ones placed by hand included.
  int get fenceLimit => Platform.isIOS ? 20 : 100;

  /// The settings for the next route, with room left for the geofences placed
  /// by hand.
  CorridorSettings get _routeSettings => store.settings.copyWith(
    maxActiveFences: math.min(
      store.settings.maxActiveFences,
      fenceLimit - store.fences.length,
    ),
  );

  /// Whether there are too few geofences for the chosen routes.
  bool get hasTooManyRoutes =>
      store.chosen.length > 1 &&
      !hasRoomFor([
        for (final route in store.chosenRoutes) route.points,
      ], _routeSettings);

  // ---- Starting up ------------------------------------------------------

  Future<void> init() async {
    WidgetsBinding.instance.addObserver(this);
    _corridor.events.listen((event) {
      FileLog.add('STREAM', describeEvent(event));
      events.insert(0, (event, here));
      // The background handler notifies about what geofences notice.
      if (store.notify && event.source == CorridorEventSource.location) {
        unawaited(notify(titleOf(event, store), detailsOf(event)));
      }
      unawaited(_afterEvent(event));
    });
    await runCheck();
    await _guard('resume', () async {
      final service = store.labOwnsService
          ? null
          : serviceFor(store.updateMode);
      progress = await _corridor.resume(service: service);
      FileLog.add('ACTION', 'resume: $progress');
      if (store.fences.isNotEmpty) await _startOwnService();
    });
    await refresh();
    _updateStream();
    _refreshTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _beat();
      if (_isInFront) unawaited(refresh());
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _positions?.cancel();
    super.dispose();
  }

  bool get _isInFront =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  /// A gap between two of these lines is time in which the system did not let
  /// the app run.
  void _beat() {
    final now = DateTime.now();
    final gap = now.difference(_lastBeat);
    if (gap < const Duration(seconds: 60)) return;
    _lastBeat = now;
    FileLog.add(
      'ALIVE',
      '${WidgetsBinding.instance.lifecycleState?.name}, '
          '${gap.inSeconds} s since the last one, $progress',
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    FileLog.add('LIFE', state.name);
    if (state == AppLifecycleState.resumed) {
      _updateStream();
      unawaited(runCheck().then((_) => refresh()));
    }
  }

  @override
  void didHaveMemoryPressure() => FileLog.add('LIFE', 'memory is low');

  Future<void> runCheck() async {
    check = await DeviceCheck.run();
    FileLog.add('DEVICE', check);
    notifyListeners();
  }

  Future<void> fix(DeviceProblem problem) async {
    await _guard('fix ${problem.name}', problem.fix);
    await runCheck();
    _updateStream();
  }

  Future<void> refresh() async {
    try {
      progress = await _corridor.current();
      active = await ActiveRoute.read();
    } catch (error, stack) {
      FileLog.error('refresh', error, stack);
    }
    notifyListeners();
  }

  // ---- Location ---------------------------------------------------------

  GeoPoint? get here => position == null
      ? null
      : GeoPoint(position!.latitude, position!.longitude);

  void _updateStream() {
    final permission = check?.raw['locationPermission'];
    final allowed =
        permission == LocationPermission.always.name ||
        permission == LocationPermission.whileInUse.name;
    // Started by the system for a geofence: nobody is looking.
    if (!allowed || (!_isInFront && _positions == null)) return;
    final settings = '${store.intervalSeconds}';
    if (_positions != null && settings == _streamSettings) return;
    _streamSettings = settings;
    unawaited(_positions?.cancel());
    FileLog.add(
      'ACTION',
      'listening to locations, every ${store.intervalSeconds} s',
    );
    _positions =
        Geolocator.getPositionStream(
          locationSettings: Platform.isAndroid
              ? AndroidSettings(
                  intervalDuration: Duration(seconds: store.intervalSeconds),
                )
              : const LocationSettings(),
        ).listen(
          _onPosition,
          onError: (Object error) {
            FileLog.error('locations', error);
            _positions = null;
          },
          onDone: () => _positions = null,
        );
  }

  DateTime _lastPosition = DateTime.fromMillisecondsSinceEpoch(0);

  void _onPosition(Position next) {
    // iOS has no interval of its own.
    final since = next.timestamp.difference(_lastPosition);
    if (since.inMilliseconds.abs() < store.intervalSeconds * 1000 - 300) return;
    _lastPosition = next.timestamp;

    position = next;
    final point = here!;
    if (track.isEmpty || track.last.distanceTo(point) > 5) track.add(point);
    if (track.length > 5000) track.removeRange(0, 1000);

    final truth = active?.measure(point);
    final fences = [
      for (final fence in store.fences)
        if (fence.center.distanceTo(point) <= fence.radius) fence.name,
    ];
    FileLog.add(
      'LOCATION',
      '${next.latitude.toStringAsFixed(6)},${next.longitude.toStringAsFixed(6)} '
          '±${next.accuracy.round()} m, ${(next.speed * 3.6).round()} km/h, '
          'heading ${next.heading.round()}'
          '${truth == null ? '' : ', really ${_measureText(truth)}'}'
          '${fences.isEmpty ? '' : ', really in $fences'}'
          '${next.isMocked ? ', MOCKED' : ''}'
          '${store.passLocations ? '' : ', not passed on'}',
    );
    if (store.passLocations && isFollowing) {
      _corridor.addLocation(_fix(next)).catchError((
        Object error,
        StackTrace stack,
      ) {
        FileLog.error('addLocation', error, stack);
      });
    }
    notifyListeners();
  }

  static String _measureText(List<Measure> truth) => truth.length == 1
      ? '${truth.single.offset.round()} m from the line at ${truth.single.along.round()} m'
      : [
          for (final (i, m) in truth.indexed)
            '${m.offset.round()} m from route $i at ${m.along.round()} m',
        ].join(' and ');

  LocationFix _fix(Position position) => LocationFix(
    point: GeoPoint(position.latitude, position.longitude),
    timestamp: position.timestamp,
    accuracyMeters: position.accuracy,
  );

  // ---- Route ------------------------------------------------------------

  /// What [undo] goes back to. Not kept when the app is closed.
  final List<List<GeoPoint>> _earlier = [];

  bool get canUndo => _earlier.isNotEmpty;

  /// Draws a new route.
  Future<void> drawNew() => _draw(
    Drawing(null, store.freeName('Route ${store.routes.length + 1}'), const []),
  );

  /// Draws [route] again, or with [asNew] another one that begins like it.
  Future<void> drawFrom(LabRoute route, {bool asNew = false}) => _draw(
    Drawing(
      asNew ? null : route.id,
      asNew ? store.freeName(route.name) : route.name,
      route.points,
    ),
  );

  Future<void> _draw(Drawing drawing) => _edit(() {
    FileLog.add(
      'USER',
      'draw ${drawing.id == null ? 'a new route' : '"${drawing.name}"'}, '
          'from ${drawing.points.length} points',
    );
    _earlier.clear();
    store.drawing = drawing;
  });

  Future<void> addPoint(GeoPoint point) =>
      _redraw('route point $point', (points) => [...points, point]);

  Future<void> removePoint(int index) => _redraw(
    'remove route point ${index + 1}',
    (points) => [...points]..removeAt(index),
  );

  Future<void> removeFrom(int index) => _redraw(
    'remove route points from ${index + 1}',
    (points) => points.sublist(0, index),
  );

  Future<void> _redraw(
    String what,
    List<GeoPoint> Function(List<GeoPoint> points) change,
  ) => _edit(() {
    final drawing = store.drawing;
    if (drawing == null) return;
    FileLog.add('USER', what);
    _earlier.add(drawing.points);
    store.drawing = drawing.withPoints(change(drawing.points));
  });

  Future<void> undo() => _edit(() {
    final drawing = store.drawing;
    if (drawing == null || _earlier.isEmpty) return;
    FileLog.add('USER', 'undo');
    store.drawing = drawing.withPoints(_earlier.removeLast());
  });

  Future<void> cancelDrawing() => _edit(() {
    FileLog.add('USER', 'cancel drawing');
    _earlier.clear();
    store.drawing = null;
  });

  /// Saves the drawn route as [name]. A new one is chosen at once.
  Future<void> finishDrawing(String name) => _edit(() {
    final drawing = store.drawing;
    if (drawing == null || drawing.points.length < 2) return;
    FileLog.add('USER', 'save the drawn route as "$name"');
    final at = store.routes.indexWhere((route) => route.id == drawing.id);
    if (at >= 0) {
      store.routes[at] = store.routes[at].copyWith(
        name: name,
        points: drawing.points,
      );
    } else {
      store.chosen.add(store.addRoute(name, drawing.points).id);
    }
    _earlier.clear();
    store.drawing = null;
  });

  /// Chooses [route] to be followed, after those chosen before, or not.
  Future<void> toggleRoute(LabRoute route) => _edit(() {
    if (!store.chosen.remove(route.id)) store.chosen.add(route.id);
    FileLog.add('USER', 'chosen: ${store.chosenRoutes.map((r) => r.name)}');
  });

  Future<void> renameRoute(LabRoute route, String name) => _edit(() {
    FileLog.add('USER', 'rename "${route.name}" to "$name"');
    _replace(route.copyWith(name: name));
  });

  Future<void> reverseRoute(LabRoute route) => _edit(() {
    FileLog.add('USER', 'reverse "${route.name}"');
    _replace(route.copyWith(points: route.points.reversed.toList()));
  });

  void _replace(LabRoute route) =>
      store.routes[store.routes.indexWhere((r) => r.id == route.id)] = route;

  Future<void> deleteRoute(LabRoute route) => _edit(() {
    FileLog.add('USER', 'delete "${route.name}"');
    store.routes.removeWhere((r) => r.id == route.id);
    store.chosen.remove(route.id);
  });

  Future<void> toggleFences() => _edit(() {
    store.showFences = !store.showFences;
    FileLog.add(
      'USER',
      '${store.showFences ? 'show' : 'hide'} the geofences of the route',
    );
  });

  Future<void> saveSettings() => _edit(() {
    FileLog.add('USER', 'settings: ${jsonEncode(store.toJson())}');
    _updateStream();
  });

  Future<void> _edit(void Function() change) async {
    await _guard('save', () async {
      change();
      await store.save();
    });
  }

  Future<void> startRoute() => _guard('start', () async {
    await runCheck();
    final blocker = check!.problems.where((p) => p.blocks).firstOrNull;
    if (blocker != null) throw CorridorException(blocker.text);

    final routes = store.chosenRoutes;
    if (routes.isEmpty) throw const CorridorException('Choose a route first.');
    store
      ..labOwnsService = store.fences.isNotEmpty
      ..followed = [for (final route in routes) route.label];
    final settings = _routeSettings;
    FileLog.add(
      'ACTION',
      'start, labOwnsService=${store.labOwnsService}, '
          'mode=${store.updateMode.name}, passLocations=${store.passLocations}, '
          'settings=${jsonEncode(settings.toJson())}, '
          'routes=${[
            for (final route in routes) '"${route.name}": ${[for (final p in route.points) '${p.latitude},${p.longitude}']}',
          ]}',
    );
    await store.save();
    if (store.labOwnsService) await _startOwnService();
    events.clear();
    track.clear();
    final last = position;
    await _corridor.start(
      routes: [for (final route in routes) route.points],
      settings: settings,
      service: store.labOwnsService ? null : serviceFor(store.updateMode),
      currentLocation: last == null ? null : _fix(last),
    );
    FileLog.add('ACTION', 'started');
  });

  Future<void> stopRoute() => _guard('stop', () async {
    FileLog.add('USER', 'stop the route');
    await _corridor.stop();
    await _afterRoute();
  });

  Future<void> _afterEvent(CorridorEvent event) async {
    if (event.type == CorridorEventType.arrived) {
      await _guard('after arriving', _afterRoute);
    }
    await refresh();
  }

  /// The package stops the service with the route only if it started it.
  Future<void> _afterRoute() async {
    if (store.fences.isNotEmpty) {
      await _startOwnService();
    } else if (store.labOwnsService) {
      FileLog.add(
        'ACTION',
        'stop the service: ${await _plugin.stopGeofencingService()}',
      );
    }
  }

  // ---- Geofences placed by hand -----------------------------------------

  Future<void> addFence(
    GeoPoint center,
    double radius,
    String name,
  ) => _guard('add geofence', () async {
    if (check?.raw['locationPermission'] != LocationPermission.always.name) {
      throw CorridorException(DeviceProblem.notAlways.text);
    }
    final fence = LabFence(
      '${LabFence.idPrefix}${DateTime.now().millisecondsSinceEpoch}',
      name,
      center,
      radius,
    );
    await _startOwnService();
    // Saved first, so the background handler knows the name of the first event.
    store.fences.add(fence);
    await store.save();
    final added = await _plugin.addGeofenceZone(
      zone: Zone(
        id: fence.id,
        radius: radius,
        coordinates: [gfs.LatLng.degree(center.latitude, center.longitude)],
        triggers: const [GeofenceEventType.enter, GeofenceEventType.exit],
        initialTriggers: const [
          GeofenceEventType.enter,
          GeofenceEventType.exit,
        ],
        notificationResponsivenessMs: 0,
      ),
    );
    FileLog.add('ACTION', 'add geofence ${fence.toJson()}: $added');
    if (!added) {
      store.fences.remove(fence);
      await store.save();
      throw const CorridorException(
        'The system refused the geofence. An active route may be using all '
        'of them: lower "Geofences at once" in the settings.',
      );
    }
  });

  Future<void> removeFence(LabFence fence) =>
      _guard('remove geofence', () async {
        final removed = await _plugin.removeGeofenceZone(zoneId: fence.id);
        FileLog.add('ACTION', 'remove geofence "${fence.name}": $removed');
        if (!removed) {
          throw const CorridorException('The geofence was not removed.');
        }
        store.fences.remove(fence);
        await store.save();
        if (store.fences.isEmpty && !isFollowing) {
          FileLog.add(
            'ACTION',
            'stop the service: ${await _plugin.stopGeofencingService()}',
          );
        }
      });

  Future<void> _startOwnService() async {
    if (await _plugin.isForegroundServiceRunning()) return;
    final service = serviceFor(store.updateMode);
    final started = await _plugin.startGeofencingService(
      notificationChannelId: service.notificationChannelId,
      contentTitle: service.notificationTitle,
      contentText: service.notificationText,
      callbackDispatcher: service.callbackDispatcher,
      locationUpdateMode: service.locationUpdateMode,
    );
    FileLog.add('ACTION', 'start the service for the geofences: $started');
    if (!started) throw const CorridorException('The service did not start.');
  }

  // ---- Log --------------------------------------------------------------

  /// What the tester saw, next to what the app thought at that moment.
  void mark(String text) {
    FileLog.add('MARK', '"$text", at $here, $progress');
  }

  Future<File> exportLog() async {
    await runCheck();
    await refresh();
    return FileLog.export(
      [
        'Geo Corridor Lab, exported ${FileLog.stamp(DateTime.now())}',
        'Device: $check',
        'Settings: ${jsonEncode(store.toJson())}',
        'Now: $progress, registered: ${active?.fences.map((f) => f.key).toList()}, '
            'inside: ${active?.inside}',
        'Error shown: $error',
      ].join('\n'),
    );
  }

  Future<void> _guard(String what, Future<void> Function() action) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await action();
    } catch (failure, stack) {
      FileLog.error(what, failure, stack);
      error = switch (failure) {
        CorridorException() => failure.message,
        ArgumentError() => '${failure.message}',
        _ => '$failure',
      };
    }
    busy = false;
    await refresh();
  }
}

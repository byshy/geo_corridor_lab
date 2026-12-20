import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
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

  double? get draftLength =>
      store.draft.length < 2 ? null : lengthOf(store.draft);

  /// Whether opening another route would lose the drawn one.
  bool get isDraftUnsaved =>
      store.draft.length > 1 &&
      !store.saved.any((route) => listEquals(route.points, store.draft));

  /// iOS has room for 20 geofences, the ones placed by hand included.
  int get fenceLimit => Platform.isIOS ? 20 : 100;

  // ---- Starting up ------------------------------------------------------

  Future<void> init() async {
    WidgetsBinding.instance.addObserver(this);
    _corridor.events.listen((event) {
      FileLog.add('STREAM', describeEvent(event));
      events.insert(0, (event, here));
      // The background handler notifies about what geofences notice.
      if (store.notify && event.source == CorridorEventSource.location) {
        unawaited(
          notify(
            'Route: ${event.type.name}',
            '${event.distanceMeters.round()} of '
                '${event.routeLengthMeters.round()} m, from a location',
          ),
        );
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
          '${truth == null ? '' : ', really ${truth.offset.round()} m from the line at ${truth.along.round()} m'}'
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

  LocationFix _fix(Position position) => LocationFix(
    point: GeoPoint(position.latitude, position.longitude),
    timestamp: position.timestamp,
    accuracyMeters: position.accuracy,
  );

  // ---- Route ------------------------------------------------------------

  Future<void> addPoint(GeoPoint point) => _edit(() {
    FileLog.add('USER', 'route point ${store.draft.length + 1}: $point');
    store.draft.add(point);
  });

  Future<void> removePoint(int index) => _edit(() {
    FileLog.add('USER', 'remove route point ${index + 1}');
    store.draft.removeAt(index);
  });

  Future<void> clearDraft() => _edit(() {
    FileLog.add('USER', 'clear the drawn route');
    store.draft.clear();
  });

  Future<void> reverseDraft() => _edit(() {
    FileLog.add('USER', 'reverse the drawn route');
    store.draft = store.draft.reversed.toList();
  });

  /// Keeps the drawn route as [name], in place of one with the same name.
  Future<void> saveDraft(String name) => _edit(() {
    FileLog.add('USER', 'save the drawn route as "$name"');
    store.saved
      ..removeWhere((route) => route.name == name)
      ..insert(0, SavedRoute(name, List.of(store.draft)));
  });

  Future<void> openSaved(SavedRoute route) => _edit(() {
    FileLog.add('USER', 'open the saved route "${route.name}"');
    store.draft = List.of(route.points);
  });

  Future<void> deleteSaved(SavedRoute route) => _edit(() {
    FileLog.add('USER', 'delete the saved route "${route.name}"');
    store.saved.remove(route);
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

    store.labOwnsService = store.fences.isNotEmpty;
    final room = fenceLimit - store.fences.length;
    final settings = store.settings.copyWith(
      maxActiveFences: math.min(store.settings.maxActiveFences, room),
    );
    FileLog.add(
      'ACTION',
      'start, labOwnsService=${store.labOwnsService}, '
          'mode=${store.updateMode.name}, passLocations=${store.passLocations}, '
          'settings=${jsonEncode(settings.toJson())}, route=${[for (final p in store.draft) '${p.latitude},${p.longitude}']}',
    );
    await store.save();
    if (store.labOwnsService) await _startOwnService();
    final last = position;
    await _corridor.start(
      route: List.of(store.draft),
      settings: settings,
      service: store.labOwnsService ? null : serviceFor(store.updateMode),
      currentLocation: last == null ? null : _fix(last),
    );
    FileLog.add('ACTION', 'started');
    events.clear();
    track.clear();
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
      error = failure is CorridorException ? failure.message : '$failure';
    }
    busy = false;
    await refresh();
  }
}

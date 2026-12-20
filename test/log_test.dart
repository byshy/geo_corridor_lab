// The package does not export what it saves, and the lab reads that.
// ignore_for_file: implementation_imports

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geo_corridor/geo_corridor.dart';
import 'package:geo_corridor/src/core/engine.dart';
import 'package:geo_corridor/src/core/ports.dart';
import 'package:geo_corridor/src/io/file_store.dart';
import 'package:geo_corridor_lab/active_route.dart';
import 'package:geo_corridor_lab/log.dart';
import 'package:geo_corridor_lab/store.dart';

/// Takes every geofence.
class _Monitor implements FenceMonitor {
  @override
  Future<Set<String>> add(
    List<Fence> fences,
    String Function(String key) idOf, {
    Set<String> probes = const {},
    Set<String> again = const {},
  }) async => {for (final fence in fences) fence.key};

  @override
  Future<bool> remove(String id) async => true;

  @override
  Future<void> stopService() async {}
}

void main() {
  late Directory directory;
  setUp(() => directory = Directory.systemTemp.createTempSync('lab'));
  tearDown(() => directory.deleteSync(recursive: true));

  test('the shared file has the lines of both isolates in order', () async {
    for (final (role, text) in [
      ('app', 'one'),
      ('bg', 'two'),
      ('app', 'three'),
    ]) {
      await FileLog.open(role, directory: directory);
      FileLog.add('TEST', text);
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    FileLog.error('here', StateError('broken'), StackTrace.fromString('a\nb'));
    final file = await FileLog.export('header');
    final lines = file.readAsLinesSync();
    expect(lines.take(2), ['header', '']);
    expect(lines.skip(2).map((line) => line.split(RegExp(' +')).last), [
      'one',
      'two',
      'three',
      'b',
    ]);
    expect(lines[3], contains('[bg $pid] TEST'));
    expect(lines.last, contains('here: Bad state: broken | a | b'));
    expect(DateTime.tryParse(lines[2].split(' ').first), isNotNull);

    await FileLog.clear();
    FileLog.add('TEST', 'goes on');
    expect(await FileLog.lines(), hasLength(1));
  });

  test('the log of an earlier version is moved once', () {
    final from = Directory('${directory.path}/from')..createSync();
    final to = Directory('${directory.path}/to')..createSync();
    File('${from.path}/app.log').writeAsStringSync('old');
    File('${from.path}/bg.log').writeAsStringSync('other');
    FileLog.moveOld('app', from, to);
    expect(File('${to.path}/app.log').readAsStringSync(), 'old');
    expect(File('${from.path}/app.log').existsSync(), isFalse);
    expect(File('${from.path}/bg.log').existsSync(), isTrue);

    File('${from.path}/app.log').writeAsStringSync('older');
    FileLog.moveOld('app', from, to);
    expect(File('${to.path}/app.log').readAsStringSync(), 'old');
  });

  LabStore again(LabStore store) =>
      LabStore()
        ..read(jsonDecode(jsonEncode(store.toJson())) as Map<String, Object?>);

  test('what was drawn and set survives a restart', () {
    final store = LabStore();
    final work = store.addRoute('Work', const [
      GeoPoint(1, 2),
      GeoPoint(1, 2.01),
    ]);
    final coast = store.addRoute('Coast', const [
      GeoPoint(1, 2),
      GeoPoint(3, 4.5),
    ]);
    store
      ..chosen = [coast.id, work.id]
      ..drawing = Drawing(work.id, 'Work', const [GeoPoint(7, 8)])
      ..followed = [coast.label]
      ..fences = const [LabFence('lab/1', 'Home', GeoPoint(5, 6), 150)]
      ..settings = const CorridorSettings.walking()
      ..updateMode = LocationUpdateMode.off
      ..passLocations = false
      ..showFences = false;
    final copy = again(store);
    expect(copy.toJson(), store.toJson());
    expect(copy.chosenRoutes.map((r) => r.name), ['Coast', 'Work']);
    expect(copy.chosenRoutes.last.lengthMeters, closeTo(1112, 2));
    expect(copy.routes.map((r) => r.label.color), [0, 1]);
    expect(copy.labelOf(0).name, 'Coast');
    expect(copy.labelOf(1).name, 'Route 2');
  });

  group('routes of an earlier version', () {
    Map<String, Object?> old(Map<String, Object?> routes) => LabStore().toJson()
      ..removeWhere(
        (key, _) => const {
          'routes',
          'chosen',
          'drawing',
          'followed',
          'showFences',
        }.contains(key),
      )
      ..addAll(routes);

    test('keep the saved ones and the drawn one', () {
      final store = LabStore()
        ..read(
          old({
            'draft': [1, 2, 3, 4],
            'saved': [
              {
                'name': 'My route',
                'points': [5, 6, 7, 8],
              },
            ],
          }),
        );
      expect(store.routes.map((r) => r.name), ['My route', 'My route 2']);
      expect(store.chosenRoutes.single.points.first, const GeoPoint(1, 2));
      expect(store.showFences, isTrue);
      expect(again(store).toJson(), store.toJson());
    });

    test('are not doubled when the drawn one is saved', () {
      final store = LabStore()
        ..read(
          old({
            'draft': [1, 2, 3, 4],
            'saved': [
              {
                'name': 'Work',
                'points': [1, 2, 3, 4],
              },
            ],
          }),
        );
      expect(store.routes, hasLength(1));
      expect(store.chosenRoutes.single.name, 'Work');
    });

    test('can be missing', () {
      final store = LabStore()..read(old({'draft': <double>[]}));
      expect(store.routes, isEmpty);
      expect(store.chosen, isEmpty);
    });
  });

  test('all geofences of a route are known before it starts', () {
    // About 11.1 km: more geofences than are registered at once.
    const route = [GeoPoint(0, 0), GeoPoint(0, 0.1)];
    const settings = CorridorSettings.driving();
    final fences = plannedFences(route, settings);
    final keys = {for (final fence in fences) fence.key};
    final last = (lengthOf(route) / settings.fenceSpacingMeters).ceil();
    expect(last, greaterThan(settings.maxActiveFences));
    expect(keys, {
      for (var i = 0; i <= last; i++) FenceKey.route(i),
      FenceKey.arrival,
    });
    expect(fences, hasLength(keys.length));
    final start = fences.singleWhere((f) => f.key == FenceKey.route(0));
    expect(start.center.distanceTo(route.first), lessThan(1));
    expect(start.radiusMeters, settings.fenceRadiusMeters);

    expect(plannedFences(const [], settings), isEmpty);
    expect(
      plannedFences(const [GeoPoint(1, 1), GeoPoint(1, 1)], settings),
      isEmpty,
    );
  });

  test('reads the route and geofences the package saved', () async {
    const route = [GeoPoint(0, 0), GeoPoint(0, 0.1)];
    final engine = CorridorEngine(
      FileCorridorStore(directory: () async => directory),
      _Monitor(),
    );
    await engine.start(
      routes: const [route],
      settings: const CorridorSettings.driving(),
      ownsService: false,
      fix: LocationFix(
        point: route.first,
        timestamp: DateTime.now(),
        accuracyMeters: 5,
      ),
    );

    // Also as 0.1.0 saved it: a route may go on after an update.
    final file = File('${directory.path}/route.json');
    final saved = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    final old = {...saved, 'route': (saved['routes']! as List).single}
      ..remove('routes');
    for (final (uid, content) in [(1, saved), (2, old)]) {
      file.writeAsStringSync(jsonEncode({...content, 'uid': uid}));
      final state = File('${directory.path}/state.json');
      state.writeAsStringSync(
        jsonEncode({
          ...jsonDecode(state.readAsStringSync()) as Map,
          'uid': uid,
        }),
      );
      final active = await ActiveRoute.read(directory: directory);
      expect(active!.routes, [route]);
      expect(active.fences, isNotEmpty);
      expect(active.fences.map((f) => f.key), contains(FenceKey.route(0)));
      expect(
        active.measure(const GeoPoint(0, 0.05)).single.offset,
        lessThan(1),
      );
    }
  });
}

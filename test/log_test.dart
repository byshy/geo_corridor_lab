import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geo_corridor/geo_corridor.dart';
import 'package:geo_corridor_lab/active_route.dart';
import 'package:geo_corridor_lab/log.dart';
import 'package:geo_corridor_lab/store.dart';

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

  test('what was drawn and set survives a restart', () {
    final store = LabStore()
      ..draft = const [GeoPoint(1, 2), GeoPoint(3, 4.5)]
      ..saved = const [
        SavedRoute('Work', [GeoPoint(1, 2), GeoPoint(1, 2.01)]),
      ]
      ..fences = const [LabFence('lab/1', 'Home', GeoPoint(5, 6), 150)]
      ..settings = const CorridorSettings.walking()
      ..updateMode = LocationUpdateMode.off
      ..passLocations = false
      ..showFences = false;
    final copy = LabStore()
      ..read(jsonDecode(jsonEncode(store.toJson())) as Map<String, Object?>);
    expect(copy.toJson(), store.toJson());
    expect(copy.draft, store.draft);
    expect(copy.saved.single.name, 'Work');
    expect(copy.saved.single.lengthMeters, closeTo(1112, 2));
  });

  test('what the first version stored can still be read', () {
    final json = LabStore().toJson()
      ..remove('saved')
      ..remove('showFences');
    final store = LabStore()..read(json);
    expect(store.saved, isEmpty);
    expect(store.showFences, isTrue);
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
}

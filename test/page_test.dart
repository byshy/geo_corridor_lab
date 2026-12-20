// The package does not export what it saves, and the lab reads that.
// ignore_for_file: implementation_imports

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_corridor/geo_corridor.dart';
import 'package:geo_corridor/src/core/engine.dart';
import 'package:geo_corridor/src/core/ports.dart';
import 'package:geo_corridor/src/io/file_store.dart';
import 'package:geo_corridor_lab/active_route.dart';
import 'package:geo_corridor_lab/lab.dart';
import 'package:geo_corridor_lab/main.dart';
import 'package:geo_corridor_lab/store.dart';
import 'package:geo_corridor_lab/words.dart';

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

/// Does not ask the package, which has one instance for all tests.
class _Lab extends Lab {
  _Lab(super.store);

  @override
  Future<void> refresh() async => notifyListeners();
}

// They share the first 5.6 km, then the second turns north.
const straight = [GeoPoint(0, 0), GeoPoint(0, 0.1)];
const north = [GeoPoint(0, 0), GeoPoint(0, 0.05), GeoPoint(0.05, 0.05)];

void main() {
  late Directory directory;
  late LabStore store;
  late Lab lab;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('lab');
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => directory.path,
        );
    store = LabStore();
    lab = _Lab(store);
  });
  tearDown(() => directory.deleteSync(recursive: true));

  /// Files need real time, which a widget test does not have by itself.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> open(WidgetTester tester, {Size size = const Size(360, 740)}) {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(LabApp(lab)).then((_) => settle(tester));
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> tapMap(WidgetTester tester, Offset at) async {
    await tester.tapAt(at);
    // The map waits whether it becomes a double tap.
    await tester.pump(const Duration(milliseconds: 400));
    await settle(tester);
  }

  testWidgets('draws the first route and chooses it', (tester) async {
    await open(tester);
    await tap(tester, find.text('Draw a route'));
    expect(find.text('New route'), findsOneWidget);
    await tapMap(tester, const Offset(100, 200));
    await tapMap(tester, const Offset(200, 200));
    await tapMap(tester, const Offset(200, 300));
    expect(find.textContaining('3 points'), findsOneWidget);
    await tap(tester, find.text('Undo'));
    expect(find.textContaining('2 points'), findsOneWidget);

    await tap(tester, find.text('Save the route'));
    await tester.enterText(find.byType(TextField), 'Home');
    await tester.pump();
    await tap(tester, find.text('Save'));
    expect(find.text('Follow "Home"'), findsOneWidget);
    expect(store.routes.single.points, hasLength(2));
    expect(store.drawing, isNull);
  });

  testWidgets('chooses several routes in the order they are tapped', (
    tester,
  ) async {
    final a = store.addRoute('Highway', straight);
    final b = store.addRoute('Old road', north);
    await open(tester);
    expect(find.text('Choose a route'), findsOneWidget);
    await tap(tester, find.text('Old road'));
    await tap(tester, find.text('Highway'));
    expect(store.chosen, [b.id, a.id]);
    expect(find.text('Follow 2 routes'), findsOneWidget);
    await tap(tester, find.text('Old road'));
    expect(find.text('Follow "Highway"'), findsOneWidget);
  });

  testWidgets('does not follow more routes than there are geofences for', (
    tester,
  ) async {
    for (var i = 1; i <= 8; i++) {
      store.chosen.add(store.addRoute('Road $i', straight).id);
    }
    await open(tester);
    expect(find.textContaining('Too many for 20 geofences'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Follow 8 routes'),
        matching: find.bySubtype<FilledButton>(),
      ),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('a variant begins like the route it was drawn from', (
    tester,
  ) async {
    store.addRoute('Highway', straight);
    await open(tester);
    await tap(tester, find.byTooltip('Edit, rename or delete'));
    await tap(tester, find.text('Draw another one that begins like it'));
    expect(store.drawing!.points, straight);
    expect(store.drawing!.name, 'Highway 2');
    await tap(tester, find.text('Save the route'));
    expect(find.text('Highway 2'), findsWidgets);
    await tap(tester, find.text('Save'));
    expect(store.routes.map((r) => r.name), ['Highway', 'Highway 2']);
  });

  testWidgets('asks before it loses a drawing', (tester) async {
    await open(tester);
    await tap(tester, find.text('Draw a route'));
    await tapMap(tester, const Offset(100, 200));
    await tap(tester, find.byTooltip('Close'));
    await tap(tester, find.text('Go on'));
    expect(store.drawing, isNotNull);
    await tap(tester, find.byTooltip('Close'));
    await tap(tester, find.text('Stop drawing'));
    expect(store.drawing, isNull);
  });

  testWidgets('shows which of several routes the device is on', (tester) async {
    final engine = CorridorEngine(
      FileCorridorStore(directory: () async => directory),
      _Monitor(),
    );
    Future<void> refresh() async {
      await tester.runAsync(() async {
        lab
          ..progress = await engine.current()
          ..active = await ActiveRoute.read(directory: directory);
      });
      await lab.refresh();
      await settle(tester);
    }

    LocationFix at(double latitude, double longitude) => LocationFix(
      point: GeoPoint(latitude, longitude),
      timestamp: DateTime.now(),
      accuracyMeters: 5,
    );
    final a = store.addRoute('Highway', straight);
    final b = store.addRoute('Old road', north);
    store
      ..chosen = [a.id, b.id]
      ..followed = [a.label, b.label];
    await tester.runAsync(
      () => engine.start(
        routes: const [straight, north],
        settings: const CorridorSettings.driving(),
        ownsService: false,
        fix: at(0, 0.01),
      ),
    );
    // The smallest phone, with large text.
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await open(tester, size: const Size(320, 568));
    await refresh();
    expect(find.text('On "Highway"'), findsOneWidget);
    expect(lab.active!.routes, const [straight, north]);
    expect(lab.active!.fences.map(ActiveRoute.routeOf).toSet(), {0, 1});

    final events = <CorridorEvent>[];
    for (final latitude in [0.01, 0.02, 0.03]) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        events.addAll(await engine.addLocation(at(latitude, 0.05)));
      });
    }
    await refresh();
    expect(find.text('On "Old road"'), findsOneWidget);
    final change = events.firstWhere((e) => e.previousRouteIndex != null);
    expect(titleOf(change, store), 'Changed to "Old road"');
    final measures = lab.active!.measure(const GeoPoint(0.03, 0.05));
    expect(measures.first.offset, closeTo(3336, 5));
    expect(measures.last.offset, lessThan(1));

    expect(find.text('Stop'), findsOneWidget);
    await tap(tester, find.text('Stop'));
    expect(find.text('Stop following?'), findsOneWidget);
  });
}

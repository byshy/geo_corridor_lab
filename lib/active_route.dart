// The package does not tell apps which geofences it has registered. This app
// is for testing the package, so it looks inside.
// ignore_for_file: implementation_imports

import 'dart:convert';
import 'dart:io';

import 'package:geo_corridor/geo_corridor.dart';
import 'package:geo_corridor/src/core/fence.dart';
import 'package:geo_corridor/src/core/route_group.dart';
import 'package:geo_corridor/src/core/route_line.dart';
import 'package:geo_corridor/src/core/state.dart';
import 'package:geo_corridor/src/core/tracker.dart';
import 'package:path_provider/path_provider.dart';

export 'package:geo_corridor/src/core/fence.dart';

/// Every geofence the package will use along [points], also those it registers
/// only later on the way. Empty when there is no route yet.
List<Fence> plannedFences(List<GeoPoint> points, CorridorSettings settings) {
  final RouteLine line;
  try {
    line = RouteLine(points);
  } on ArgumentError {
    return const []; // Fewer than two different points.
  }
  // At the end of the route, with room for all the fences behind it.
  const all = 1 << 30;
  return CorridorTracker(
    line,
    settings.copyWith(maxActiveFences: all, fencesBehind: all),
  ).fences(
    TrackerState(status: CorridorStatus.onRoute, windowCenter: line.length),
  );
}

/// Whether [settings] leave enough geofences to follow [routes] at once.
bool hasRoomFor(List<List<GeoPoint>> routes, CorridorSettings settings) {
  final lines = [for (final points in routes) RouteLine(points)];
  try {
    RouteGroup(lines, settings);
    return true;
  } on ArgumentError {
    return false;
  }
}

/// Where a point really is, seen from one route.
typedef Measure = ({double offset, double along});

/// The saved state of the package: the routes it follows.
class ActiveRoute {
  ActiveRoute._(this.uid, this.routes, this._group, this.fences, this.inside);

  final int uid;
  final List<List<GeoPoint>> routes;
  final RouteGroup _group;

  /// The geofences that are registered now.
  final List<Fence> fences;

  /// Keys of the geofences the package thinks the device is in.
  final Set<String> inside;

  /// The route [fence] belongs to.
  static int routeOf(Fence fence) => FenceKey.split(fence.key).$1;

  /// Whether [fence] is the one around a device away from the route.
  static bool isAnchor(Fence fence) =>
      FenceKey.isAnchor(FenceKey.split(fence.key).$2);

  /// How far [point] really is from every route, and how far along.
  List<Measure> measure(GeoPoint point) => [
    for (final tracker in _group.trackers)
      if (tracker.route.nearest(point) case final match)
        (offset: match.offset, along: match.along),
  ];

  static ActiveRoute? _last;

  /// From [directory] in tests, otherwise from where the package keeps it.
  static Future<ActiveRoute?> read({Directory? directory}) async {
    final folder =
        directory?.path ??
        '${(await getApplicationSupportDirectory()).path}/geo_corridor';
    try {
      final state = _json('$folder/state.json');
      final uid = state['uid']! as int;
      final RouteGroup group;
      final List<List<GeoPoint>> routes;
      final previous = _last;
      if (previous != null && previous.uid == uid) {
        routes = previous.routes;
        group = previous._group;
      } else {
        final route = _json('$folder/route.json');
        if (route['uid'] != uid) return null;
        routes = [
          // Version 0.1.0 of the package saved its only route as `route`.
          for (final flat in route['routes'] as List? ?? [route['route']])
            _points(flat! as List),
        ];
        group = RouteGroup(
          [for (final points in routes) RouteLine(points)],
          CorridorSettings.fromJson(route['settings']! as Map<String, Object?>),
        );
      }
      final saved = GroupState.fromJson(
        state['tracker']! as Map<String, Object?>,
      );
      final active = (state['active']! as List).cast<String>().toSet();
      return _last = ActiveRoute._(
        uid,
        routes,
        group,
        [
          for (final fence in group.fences(saved))
            if (active.contains(fence.key)) fence,
        ],
        {
          for (final (i, route) in saved.routes.indexed)
            for (final key in route.inside)
              routes.length == 1 ? key : FenceKey.ofRoute(i, key),
        },
      );
    } on PathNotFoundException {
      return null; // No active route.
    }
  }

  static List<GeoPoint> _points(List<Object?> flat) => [
    for (var i = 0; i < flat.length; i += 2)
      GeoPoint((flat[i]! as num).toDouble(), (flat[i + 1]! as num).toDouble()),
  ];

  static Map<String, Object?> _json(String path) =>
      jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;
}

// The package does not tell apps which geofences it has registered. This app
// is for testing the package, so it looks inside.
// ignore_for_file: implementation_imports

import 'dart:convert';
import 'dart:io';

import 'package:geo_corridor/geo_corridor.dart';
import 'package:geo_corridor/src/core/fence.dart';
import 'package:geo_corridor/src/core/route_line.dart';
import 'package:geo_corridor/src/core/state.dart';
import 'package:geo_corridor/src/core/tracker.dart';
import 'package:path_provider/path_provider.dart';

export 'package:geo_corridor/src/core/fence.dart';

/// The saved state of the package.
class ActiveRoute {
  ActiveRoute._(this.uid, this.points, this._line, this.fences, this.inside);

  final int uid;
  final List<GeoPoint> points;
  final RouteLine _line;

  /// The geofences that are registered now.
  final List<Fence> fences;

  /// Keys of the geofences the package thinks the device is in.
  final Set<String> inside;

  /// How far [point] really is from the line, and how far along.
  ({double offset, double along}) measure(GeoPoint point) {
    final match = _line.nearest(point);
    return (offset: match.offset, along: match.along);
  }

  static ActiveRoute? _last;

  static Future<ActiveRoute?> read() async {
    final support = await getApplicationSupportDirectory();
    final folder = '${support.path}/geo_corridor';
    try {
      final state = _json('$folder/state.json');
      final uid = state['uid']! as int;
      final CorridorTracker tracker;
      final List<GeoPoint> points;
      final previous = _last;
      if (previous != null && previous.uid == uid) {
        points = previous.points;
        tracker = _tracker!;
      } else {
        final route = _json('$folder/route.json');
        if (route['uid'] != uid) return null;
        final flat = (route['route']! as List).cast<num>();
        points = [
          for (var i = 0; i < flat.length; i += 2)
            GeoPoint(flat[i].toDouble(), flat[i + 1].toDouble()),
        ];
        tracker = _tracker = CorridorTracker(
          RouteLine(points),
          CorridorSettings.fromJson(route['settings']! as Map<String, Object?>),
        );
      }
      final saved = TrackerState.fromJson(
        state['tracker']! as Map<String, Object?>,
      );
      final active = (state['active']! as List).cast<String>().toSet();
      return _last = ActiveRoute._(uid, points, tracker.route, [
        for (final fence in tracker.fences(saved))
          if (active.contains(fence.key)) fence,
      ], saved.inside);
    } on PathNotFoundException {
      return null; // No active route.
    }
  }

  static CorridorTracker? _tracker;

  static Map<String, Object?> _json(String path) =>
      jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;
}

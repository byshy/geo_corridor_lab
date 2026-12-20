import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geo_corridor/geo_corridor.dart';
import 'package:path_provider/path_provider.dart';

/// A geofence placed by hand. Not part of a route.
class LabFence {
  const LabFence(this.id, this.name, this.center, this.radius);

  final String id;
  final String name;
  final GeoPoint center;
  final double radius;

  static const idPrefix = 'lab/';

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'lat': center.latitude,
    'lng': center.longitude,
    'radius': radius,
  };

  factory LabFence.fromJson(Map<String, Object?> json) => LabFence(
    json['id']! as String,
    json['name']! as String,
    GeoPoint(
      (json['lat']! as num).toDouble(),
      (json['lng']! as num).toDouble(),
    ),
    (json['radius']! as num).toDouble(),
  );
}

/// What a route is called and how it is drawn. [color] counts in the colors
/// of the app.
class RouteLabel {
  const RouteLabel(this.name, this.color);

  final String name;
  final int color;

  Map<String, Object?> toJson() => {'name': name, 'color': color};

  factory RouteLabel.fromJson(Map<String, Object?> json) =>
      RouteLabel(json['name']! as String, json['color']! as int);
}

/// A route the user has drawn.
class LabRoute {
  const LabRoute(this.id, this.label, this.points);

  final int id;
  final RouteLabel label;
  final List<GeoPoint> points;

  String get name => label.name;
  double get lengthMeters => lengthOf(points);

  LabRoute copyWith({String? name, List<GeoPoint>? points}) => LabRoute(
    id,
    RouteLabel(name ?? label.name, label.color),
    points ?? this.points,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    ...label.toJson(),
    'points': flatten(points),
  };

  factory LabRoute.fromJson(Map<String, Object?> json) => LabRoute(
    json['id']! as int,
    RouteLabel.fromJson(json),
    unflatten(json['points']! as List),
  );
}

/// A route that is being drawn. [id] is the one it replaces, null for a new
/// one, and [name] what to call it unless the user changes that.
class Drawing {
  const Drawing(this.id, this.name, this.points);

  final int? id;
  final String name;
  final List<GeoPoint> points;

  Drawing withPoints(List<GeoPoint> points) => Drawing(id, name, points);

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'points': flatten(points),
  };

  factory Drawing.fromJson(Map<String, Object?> json) => Drawing(
    json['id'] as int?,
    json['name']! as String,
    unflatten(json['points']! as List),
  );
}

List<double> flatten(List<GeoPoint> points) => [
  for (final p in points) ...[p.latitude, p.longitude],
];

List<GeoPoint> unflatten(List<Object?> flat) => [
  for (var i = 0; i + 1 < flat.length; i += 2)
    GeoPoint((flat[i]! as num).toDouble(), (flat[i + 1]! as num).toDouble()),
];

double lengthOf(List<GeoPoint> points) {
  var length = 0.0;
  for (var i = 1; i < points.length; i++) {
    length += points[i - 1].distanceTo(points[i]);
  }
  return length;
}

/// What the app remembers. Only the app writes it; the background handler
/// reads it.
class LabStore {
  List<LabRoute> routes = [];

  /// Ids of the routes to follow, in the order in which the package gets them.
  List<int> chosen = [];

  /// Kept, so that closing the app does not lose it.
  Drawing? drawing;

  /// The routes that were started last, as the package counts them.
  List<RouteLabel> followed = [];
  List<LabFence> fences = [];
  CorridorSettings settings = const CorridorSettings.driving();
  LocationUpdateMode updateMode = LocationUpdateMode.highAccuracy;

  /// Whether the app passes its own locations to the package.
  bool passLocations = true;
  int intervalSeconds = 1;
  bool notify = true;

  /// Whether the map shows the geofences of the route.
  bool showFences = true;

  /// Whether the active route was started without giving the package the
  /// service, because geofences placed by hand need it too.
  bool labOwnsService = false;

  static Future<File> _file() async =>
      File('${(await getApplicationSupportDirectory()).path}/lab.json');

  static Future<LabStore> load() async {
    final store = LabStore();
    final file = await _file();
    if (!file.existsSync()) return store;
    return store
      ..read(jsonDecode(file.readAsStringSync()) as Map<String, Object?>);
  }

  void read(Map<String, Object?> json) {
    if (json['routes'] case final List<Object?> list) {
      routes = [
        for (final route in list)
          LabRoute.fromJson(route! as Map<String, Object?>),
      ];
      chosen = (json['chosen']! as List).cast<int>().toList();
      final drawn = json['drawing'] as Map<String, Object?>?;
      drawing = drawn == null ? null : Drawing.fromJson(drawn);
      followed = [
        for (final label in json['followed']! as List)
          RouteLabel.fromJson(label as Map<String, Object?>),
      ];
    } else {
      _readOldRoutes(json);
    }
    fences = [
      for (final fence in json['fences']! as List)
        LabFence.fromJson(fence as Map<String, Object?>),
    ];
    settings = CorridorSettings.fromJson(
      json['settings']! as Map<String, Object?>,
    );
    updateMode = LocationUpdateMode.values.byName(
      json['updateMode']! as String,
    );
    passLocations = json['passLocations']! as bool;
    intervalSeconds = json['intervalSeconds']! as int;
    notify = json['notify']! as bool;
    // Not there in older files.
    showFences = json['showFences'] as bool? ?? true;
    labOwnsService = json['labOwnsService']! as bool;
  }

  /// Earlier versions had one drawn route and, later, saved ones.
  void _readOldRoutes(Map<String, Object?> json) {
    routes = [];
    chosen = [];
    for (final saved in (json['saved'] as List? ?? const [])) {
      final route = saved as Map<String, Object?>;
      addRoute(route['name']! as String, unflatten(route['points']! as List));
    }
    final draft = unflatten(json['draft'] as List? ?? const []);
    if (draft.length < 2) return;
    final same = routes.where((r) => listEquals(r.points, draft)).firstOrNull;
    chosen = [(same ?? addRoute(freeName('My route'), draft)).id];
  }

  LabRoute addRoute(String name, List<GeoPoint> points) {
    final id = routes.fold(0, (last, route) => math.max(last, route.id)) + 1;
    final used = {for (final route in routes) route.label.color};
    var color = 0;
    while (used.contains(color)) {
      color++;
    }
    final route = LabRoute(id, RouteLabel(name, color), points);
    routes.add(route);
    return route;
  }

  bool hasName(String name, {int? except}) =>
      routes.any((route) => route.name == name && route.id != except);

  /// [name], with a number when there is one like that already.
  String freeName(String name) {
    if (!hasName(name)) return name;
    var number = 2;
    while (hasName('$name $number')) {
      number++;
    }
    return '$name $number';
  }

  List<LabRoute> get chosenRoutes => [
    for (final id in chosen) ...routes.where((route) => route.id == id),
  ];

  /// What the route at [index] of those that are followed is called.
  RouteLabel labelOf(int index) => index < followed.length
      ? followed[index]
      : RouteLabel('Route ${index + 1}', index);

  Map<String, Object?> toJson() => {
    'routes': [for (final route in routes) route.toJson()],
    'chosen': chosen,
    'drawing': drawing?.toJson(),
    'followed': [for (final label in followed) label.toJson()],
    'fences': [for (final fence in fences) fence.toJson()],
    'settings': settings.toJson(),
    'updateMode': updateMode.name,
    'passLocations': passLocations,
    'intervalSeconds': intervalSeconds,
    'notify': notify,
    'showFences': showFences,
    'labOwnsService': labOwnsService,
  };

  Future<void> save() async {
    final file = await _file();
    final temporary = File('${file.path}.tmp')
      ..writeAsStringSync(jsonEncode(toJson()), flush: true);
    temporary.renameSync(file.path);
  }
}

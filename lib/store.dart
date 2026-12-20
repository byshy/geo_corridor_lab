import 'dart:convert';
import 'dart:io';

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

/// A drawn route kept for later.
class SavedRoute {
  const SavedRoute(this.name, this.points);

  final String name;
  final List<GeoPoint> points;

  double get lengthMeters => lengthOf(points);

  Map<String, Object?> toJson() => {'name': name, 'points': flatten(points)};

  factory SavedRoute.fromJson(Map<String, Object?> json) =>
      SavedRoute(json['name']! as String, unflatten(json['points']! as List));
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
  List<GeoPoint> draft = [];
  List<SavedRoute> saved = [];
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
    draft = unflatten(json['draft']! as List);
    // Not there in files of the first version.
    saved = [
      for (final route in json['saved'] as List? ?? const [])
        SavedRoute.fromJson(route as Map<String, Object?>),
    ];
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

  Map<String, Object?> toJson() => {
    'draft': flatten(draft),
    'saved': [for (final route in saved) route.toJson()],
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

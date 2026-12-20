import 'package:geo_corridor/geo_corridor.dart';

import 'store.dart';

/// For the screen and the notifications. The log has the names of the package.
String distance(double meters) => meters < 1000
    ? '${meters.round()} m'
    : '${(meters / 1000).toStringAsFixed(1)} km';

String titleOf(CorridorEvent event, LabStore store) {
  final name = '"${store.labelOf(event.routeIndex).name}"';
  return switch (event.type) {
    CorridorEventType.progress =>
      event.previousRouteIndex == null ? 'On $name' : 'Changed to $name',
    CorridorEventType.offRoute =>
      store.followed.length > 1 ? 'Left all routes' : 'Left $name',
    CorridorEventType.backOnRoute => 'Back on $name',
    CorridorEventType.arrived => 'Arrived on $name',
  };
}

String detailsOf(CorridorEvent event) =>
    '${distance(event.distanceMeters)} of '
    '${distance(event.routeLengthMeters)}, ${sourceOf(event)}';

String sourceOf(CorridorEvent event) => switch (event.source) {
  CorridorEventSource.geofence => 'from a geofence',
  CorridorEventSource.location => 'from a live location',
};

/// Where the package thinks the device is.
String statusOf(CorridorProgress progress, LabStore store) {
  final several = store.followed.length > 1;
  final name = '"${store.labelOf(progress.routeIndex ?? 0).name}"';
  return switch (progress.status) {
    CorridorStatus.approaching =>
      several ? 'Not on a route yet' : 'Not on $name yet',
    CorridorStatus.onRoute => 'On $name',
    CorridorStatus.offRoute => several ? 'Off all routes' : 'Off $name',
    CorridorStatus.arrived => 'Arrived on $name',
  };
}

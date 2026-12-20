import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geo_corridor/geo_corridor.dart';
import 'package:latlong2/latlong.dart';

import 'active_route.dart';
import 'lab.dart';
import 'route_badge.dart';
import 'store.dart';

LatLng onMap(GeoPoint point) => LatLng(point.latitude, point.longitude);

/// Routes, geofences, events and the device on the map.
class LabMap extends StatelessWidget {
  const LabMap(
    this.lab, {
    required this.controller,
    required this.onTap,
    required this.onTapPoint,
    required this.onTapFence,
    required this.onReady,
    required this.onMovedByHand,
    super.key,
  });

  final Lab lab;
  final MapController controller;
  final void Function(GeoPoint at) onTap;
  final void Function(int index) onTapPoint;
  final void Function(LabFence fence) onTapFence;
  final VoidCallback onReady;
  final VoidCallback onMovedByHand;

  @override
  Widget build(BuildContext context) {
    final store = lab.store;
    final here = lab.here;
    final drawing = store.drawing;
    final active = lab.progress == null ? null : lab.active;
    // What is followed, or else what was chosen to be.
    final routes = [
      if (active != null)
        for (final (i, points) in active.routes.indexed)
          (store.labelOf(i).color, points)
      else
        for (final route in store.chosenRoutes)
          if (route.id != drawing?.id) (route.label.color, route.points),
    ];
    final drawn = drawing == null
        ? null
        : routeColor(_colorOf(drawing) ?? store.routes.length);
    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: routes.isEmpty
            ? const LatLng(25.2048, 55.2708)
            : onMap(routes.first.$2.first),
        initialZoom: 13,
        onTap: (_, at) => onTap(GeoPoint(at.latitude, at.longitude)),
        onMapReady: onReady,
        onPositionChanged: (_, byHand) {
          if (byHand) onMovedByHand();
        },
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.f2fk.geo_corridor_lab',
        ),
        CircleLayer(
          circles: [
            if (store.showFences && drawing == null)
              if (active != null)
                for (final fence in active.fences)
                  _circle(
                    fence,
                    ActiveRoute.isAnchor(fence)
                        ? Colors.deepOrange
                        : routeColor(
                            store.labelOf(ActiveRoute.routeOf(fence)).color,
                          ),
                    isInside: active.inside.contains(fence.key),
                  )
              else
                // Before the start all that will be used on the way.
                for (final (color, points) in routes)
                  for (final fence in plannedFences(points, store.settings))
                    _circle(fence, routeColor(color)),
            for (final fence in store.fences)
              CircleMarker(
                point: onMap(fence.center),
                radius: fence.radius,
                useRadiusInMeter: true,
                color: Colors.purple.withValues(alpha: 0.2),
                borderColor: Colors.purple,
                borderStrokeWidth: 2,
              ),
          ],
        ),
        PolylineLayer(
          polylines: [
            // The first is the widest, so that all show on a shared road.
            for (final (i, (color, points)) in routes.indexed)
              Polyline(
                points: points.map(onMap).toList(),
                strokeWidth: 4.0 + 5 * (routes.length - 1 - i),
                color: routeColor(
                  color,
                ).withValues(alpha: drawing == null ? 1 : 0.35),
              ),
            if (drawing != null && drawing.points.length > 1)
              Polyline(
                points: drawing.points.map(onMap).toList(),
                strokeWidth: 5,
                color: drawn!,
              ),
            if (lab.track.length > 1)
              Polyline(
                points: lab.track.map(onMap).toList(),
                strokeWidth: 3,
                color: Colors.black87,
                pattern: const StrokePattern.dotted(),
              ),
          ],
        ),
        MarkerLayer(
          markers: [
            if (drawing == null)
              for (final (color, points) in routes) ...[
                _marker(points.first, 16, _Dot('', routeColor(color))),
                _marker(
                  points.last,
                  26,
                  _Pin(Icons.sports_score, routeColor(color)),
                ),
              ]
            else
              for (final (i, point) in drawing.points.indexed)
                _marker(
                  point,
                  // Larger than it looks, to be easy to hit.
                  40,
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onTapPoint(i),
                    child: Padding(
                      padding: const EdgeInsets.all(7),
                      child: _Dot('${i + 1}', drawn!),
                    ),
                  ),
                ),
            for (final fence in store.fences)
              _marker(
                fence.center,
                40,
                GestureDetector(
                  onTap: () => onTapFence(fence),
                  child: const Icon(
                    Icons.radio_button_checked,
                    color: Colors.purple,
                  ),
                ),
              ),
            for (final (event, at) in lab.events)
              if (at != null &&
                  (event.type != CorridorEventType.progress ||
                      event.previousRouteIndex != null))
                _marker(
                  at,
                  28,
                  _Pin(switch (event.type) {
                    CorridorEventType.progress => Icons.swap_horiz,
                    CorridorEventType.offRoute => Icons.call_split,
                    CorridorEventType.backOnRoute => Icons.merge,
                    CorridorEventType.arrived => Icons.sports_score,
                  }, Colors.deepOrange),
                ),
            if (here != null)
              _marker(
                here,
                22,
                const IgnorePointer(child: _Dot('', Colors.blue)),
              ),
          ],
        ),
        const Align(
          alignment: Alignment.bottomLeft,
          child: ColoredBox(
            color: Colors.white70,
            child: Text(
              ' © OpenStreetMap contributors ',
              style: TextStyle(fontSize: 11, color: Colors.black87),
            ),
          ),
        ),
      ],
    );
  }

  int? _colorOf(Drawing drawing) => lab.store.routes
      .where((route) => route.id == drawing.id)
      .firstOrNull
      ?.label
      .color;

  static CircleMarker _circle(
    Fence fence,
    Color color, {
    bool isInside = false,
  }) => CircleMarker(
    point: onMap(fence.center),
    radius: fence.radiusMeters,
    useRadiusInMeter: true,
    color: color.withValues(alpha: isInside ? 0.35 : 0.08),
    borderColor: color.withValues(alpha: 0.7),
    borderStrokeWidth: isInside ? 2.5 : 1,
  );

  static Marker _marker(GeoPoint at, double size, Widget child) =>
      Marker(point: onMap(at), width: size, height: size, child: child);
}

class _Dot extends StatelessWidget {
  const _Dot(this.text, this.color);

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: 2),
    ),
    child: Center(
      child: Text(
        text,
        style: const TextStyle(color: Colors.white, fontSize: 11),
      ),
    ),
  );
}

class _Pin extends StatelessWidget {
  const _Pin(this.icon, this.color);

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 2),
      ),
      child: Center(child: Icon(icon, size: 17, color: color)),
    ),
  );
}

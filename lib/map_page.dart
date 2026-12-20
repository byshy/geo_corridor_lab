import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geo_corridor/geo_corridor.dart';
import 'package:latlong2/latlong.dart';

import 'active_route.dart';
import 'lab.dart';
import 'log_page.dart';
import 'saved_routes_page.dart';
import 'settings_page.dart';
import 'store.dart';

enum MapMode { look, route, geofence }

LatLng _onMap(GeoPoint point) => LatLng(point.latitude, point.longitude);

class MapPage extends StatefulWidget {
  const MapPage(this.lab, {super.key});

  final Lab lab;

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  final _map = MapController();
  var _mode = MapMode.route;
  var _follow = true;
  var _ready = false;
  GeoPoint? _shown;

  Lab get lab => widget.lab;
  LabStore get store => lab.store;

  @override
  void initState() {
    super.initState();
    lab.addListener(_keepInView);
  }

  @override
  void dispose() {
    lab.removeListener(_keepInView);
    _map.dispose();
    super.dispose();
  }

  void _keepInView() {
    final here = lab.here;
    if (!_ready || !_follow || here == null || here == _shown) return;
    final first = _shown == null;
    _shown = here;
    _map.move(_onMap(here), first ? 15 : _map.camera.zoom);
  }

  void _toMe() {
    setState(() => _follow = true);
    _shown = null;
    _keepInView();
  }

  void _onTap(LatLng at) {
    final point = GeoPoint(at.latitude, at.longitude);
    switch (_mode) {
      case MapMode.look:
        break;
      case MapMode.route:
        if (lab.isFollowing) {
          _say('Stop the active route before you draw another.');
        } else {
          lab.addPoint(point);
        }
      case MapMode.geofence:
        _askFence(point);
    }
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _askFence(GeoPoint at) async {
    final result = await showDialog<(String, double)>(
      context: context,
      builder: (_) => _FenceDialog('Geofence ${store.fences.length + 1}'),
    );
    if (result != null) await lab.addFence(at, result.$2, result.$1);
  }

  Future<void> _askRemoveFence(LabFence fence) async {
    final remove = await _confirm(
      fence.name,
      'Radius ${fence.radius.round()} m. Remove this geofence?',
      'Remove',
    );
    if (remove) await lab.removeFence(fence);
  }

  Future<bool> _confirm(String title, String text, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _mark() async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => const _MarkDialog(),
    );
    if (text == null || text.isEmpty) return;
    lab.mark(text);
    if (mounted) _say('Written to the log');
  }

  Future<void> _openSaved() async {
    final route = await Navigator.push(
      context,
      MaterialPageRoute<SavedRoute>(builder: (_) => SavedRoutesPage(lab)),
    );
    if (route == null || !mounted) return;
    if (lab.isDraftUnsaved) {
      final replace = await _confirm(
        'Open "${route.name}"?',
        'The route you have drawn is not saved and will be lost.',
        'Open',
      );
      if (!replace) return;
    }
    await lab.openSaved(route);
    if (!mounted) return;
    setState(() => _follow = false);
    _map.fitCamera(
      CameraFit.coordinates(
        coordinates: route.points.map(_onMap).toList(),
        padding: const EdgeInsets.all(48),
        maxZoom: 17,
      ),
    );
  }

  void _open(Widget page) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: lab,
    builder: (context, _) => Scaffold(
      appBar: AppBar(
        title: const Text('Geo Corridor Lab'),
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.tune),
            onPressed: () => _open(SettingsPage(lab)),
          ),
          IconButton(
            tooltip: 'Log',
            icon: const Icon(Icons.article_outlined),
            onPressed: () => _open(LogPage(lab)),
          ),
        ],
      ),
      body: Column(
        children: [
          _StatusPanel(lab),
          Expanded(
            child: Stack(
              children: [
                _buildMap(context),
                Positioned(
                  right: 12,
                  bottom: 32,
                  child: Column(
                    spacing: 12,
                    children: [
                      FloatingActionButton.small(
                        heroTag: 'fences',
                        tooltip: store.showFences
                            ? 'Hide the geofences of the route'
                            : 'Show the geofences of the route',
                        onPressed: lab.toggleFences,
                        child: Icon(
                          store.showFences ? Icons.layers : Icons.layers_clear,
                        ),
                      ),
                      FloatingActionButton.small(
                        heroTag: 'me',
                        tooltip: 'Where I am',
                        onPressed: _toMe,
                        child: Icon(
                          _follow
                              ? Icons.my_location
                              : Icons.location_searching,
                        ),
                      ),
                      FloatingActionButton(
                        heroTag: 'mark',
                        tooltip: 'Write what you see to the log',
                        onPressed: _mark,
                        child: const Icon(Icons.flag),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _buildControls(context),
        ],
      ),
    ),
  );

  Widget _buildMap(BuildContext context) {
    final active = lab.active;
    final here = lab.here;
    final draft = store.draft;
    // Before the start all that will be used, then only the registered ones.
    final routeFences = !store.showFences
        ? const <Fence>[]
        : lab.isFollowing
        ? active?.fences ?? const <Fence>[]
        : plannedFences(draft, store.settings);
    final inside = lab.isFollowing ? active?.inside : null;
    return FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCenter: draft.isNotEmpty
            ? _onMap(draft.first)
            : const LatLng(25.2048, 55.2708),
        initialZoom: 13,
        onTap: (_, at) => _onTap(at),
        onMapReady: () {
          _ready = true;
          _keepInView();
        },
        onPositionChanged: (_, byHand) {
          if (byHand && _follow) setState(() => _follow = false);
        },
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.f2fk.geo_corridor_lab',
        ),
        CircleLayer(
          circles: [
            for (final fence in routeFences)
              CircleMarker(
                point: _onMap(fence.center),
                radius: fence.radiusMeters,
                useRadiusInMeter: true,
                color:
                    (inside?.contains(fence.key) ?? false
                            ? Colors.green
                            : Colors.blue)
                        .withValues(alpha: 0.15),
                borderColor: FenceKey.isAnchor(fence.key)
                    ? Colors.orange
                    : fence.key == FenceKey.arrival
                    ? Colors.green
                    : Colors.blue,
                borderStrokeWidth: 1.5,
              ),
            for (final fence in store.fences)
              CircleMarker(
                point: _onMap(fence.center),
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
            if (draft.length > 1 && !lab.isFollowing)
              Polyline(
                points: draft.map(_onMap).toList(),
                strokeWidth: 4,
                color: Colors.grey.shade700,
              ),
            if (active != null)
              Polyline(
                points: active.points.map(_onMap).toList(),
                strokeWidth: 5,
                color: Colors.indigo,
              ),
            if (lab.track.length > 1)
              Polyline(
                points: lab.track.map(_onMap).toList(),
                strokeWidth: 3,
                color: Colors.red.withValues(alpha: 0.7),
              ),
          ],
        ),
        MarkerLayer(
          markers: [
            if (!lab.isFollowing)
              for (final (i, point) in draft.indexed)
                Marker(
                  point: _onMap(point),
                  width: 30,
                  height: 30,
                  child: GestureDetector(
                    onTap: _mode == MapMode.route
                        ? () async {
                            final remove = await _confirm(
                              'Point ${i + 1}',
                              'Remove it from the route?',
                              'Remove',
                            );
                            if (remove) await lab.removePoint(i);
                          }
                        : null,
                    child: _Dot(
                      '${i + 1}',
                      i == 0
                          ? Colors.green
                          : i == draft.length - 1
                          ? Colors.red
                          : Colors.grey.shade700,
                    ),
                  ),
                ),
            for (final fence in store.fences)
              Marker(
                point: _onMap(fence.center),
                width: 40,
                height: 40,
                child: GestureDetector(
                  onTap: () => _askRemoveFence(fence),
                  child: const Icon(
                    Icons.radio_button_checked,
                    color: Colors.purple,
                  ),
                ),
              ),
            for (final (event, at) in lab.events)
              if (at != null && event.type != CorridorEventType.progress)
                Marker(
                  point: _onMap(at),
                  width: 32,
                  height: 32,
                  child: Icon(switch (event.type) {
                    CorridorEventType.offRoute => Icons.call_split,
                    CorridorEventType.backOnRoute => Icons.merge,
                    _ => Icons.sports_score,
                  }, color: Colors.deepOrange),
                ),
            if (here != null)
              Marker(
                point: _onMap(here),
                width: 22,
                height: 22,
                child: const IgnorePointer(child: _Dot('', Colors.blue)),
              ),
          ],
        ),
        const Align(
          alignment: Alignment.bottomLeft,
          child: ColoredBox(
            color: Colors.white70,
            child: Text(
              ' © OpenStreetMap contributors ',
              style: TextStyle(fontSize: 11),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildControls(BuildContext context) {
    final length = lab.draftLength;
    final following = lab.isFollowing;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            SegmentedButton<MapMode>(
              segments: const [
                ButtonSegment(
                  value: MapMode.look,
                  icon: Icon(Icons.pan_tool_alt_outlined),
                  label: Text('Look'),
                ),
                ButtonSegment(
                  value: MapMode.route,
                  icon: Icon(Icons.route),
                  label: Text('Route'),
                ),
                ButtonSegment(
                  value: MapMode.geofence,
                  icon: Icon(Icons.adjust),
                  label: Text('Geofence'),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (value) =>
                  setState(() => _mode = value.single),
            ),
            if (_mode == MapMode.route && !following)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      store.draft.isEmpty
                          ? 'Tap the map to draw the route'
                          : '${store.draft.length} points, '
                                '${((length ?? 0) / 1000).toStringAsFixed(2)} km',
                    ),
                  ),
                  IconButton(
                    tooltip: 'Saved routes',
                    icon: const Icon(Icons.bookmarks_outlined),
                    onPressed: _openSaved,
                  ),
                  IconButton(
                    tooltip: 'Undo',
                    icon: const Icon(Icons.undo),
                    onPressed: store.draft.isEmpty
                        ? null
                        : () => lab.removePoint(store.draft.length - 1),
                  ),
                  IconButton(
                    tooltip: 'Reverse',
                    icon: const Icon(Icons.swap_horiz),
                    onPressed: store.draft.length < 2 ? null : lab.reverseDraft,
                  ),
                  IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: store.draft.isEmpty ? null : lab.clearDraft,
                  ),
                ],
              ),
            if (_mode == MapMode.geofence)
              Text(
                '${store.fences.length} placed. Tap the map to add one, '
                'or its center to remove it.',
              ),
            SizedBox(
              width: double.infinity,
              child: following || lab.progress != null
                  ? FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.error,
                      ),
                      icon: const Icon(Icons.stop),
                      label: Text(following ? 'Stop the route' : 'Finish'),
                      onPressed: lab.busy ? null : lab.stopRoute,
                    )
                  : FilledButton.icon(
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Follow this route'),
                      onPressed: lab.busy || length == null
                          ? null
                          : lab.startRoute,
                    ),
            ),
          ],
        ),
      ),
    );
  }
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

/// What the package thinks, next to where the device really is.
class _StatusPanel extends StatelessWidget {
  const _StatusPanel(this.lab);

  final Lab lab;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final progress = lab.progress;
    final here = lab.here;
    final truth = here == null ? null : lab.active?.measure(here);
    final last = lab.events.firstOrNull?.$1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final problem in lab.check?.problems ?? const [])
            Row(
              children: [
                Icon(
                  Icons.warning_amber,
                  size: 18,
                  color: problem.blocks ? colors.error : Colors.orange.shade800,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(problem.text)),
                TextButton(
                  onPressed: () => lab.fix(problem),
                  child: const Text('Fix'),
                ),
              ],
            ),
          if (lab.error != null)
            Text(lab.error!, style: TextStyle(color: colors.error)),
          if (progress != null) ...[
            Text(
              '${progress.status.name}, ${progress.distanceMeters.round()} of '
              '${progress.routeLengthMeters.round()} m',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            LinearProgressIndicator(value: progress.fraction),
            Text(
              '${progress.activeFences} geofences'
              '${progress.isFullyMonitored ? '' : ' (some were refused)'}, '
              'notices leaving after about ${progress.detectionMeters.round()} m',
            ),
          ],
          if (truth != null)
            Text(
              'You are ${truth.offset.round()} m from the line, '
              'location ±${lab.position!.accuracy.round()} m',
            ),
          if (last != null)
            Text(
              'Last event: ${last.type.name}, from a ${last.source.name}, '
              '${TimeOfDay.fromDateTime(last.time.toLocal()).format(context)}',
            ),
        ],
      ),
    );
  }
}

class _FenceDialog extends StatefulWidget {
  const _FenceDialog(this.name);

  final String name;

  @override
  State<_FenceDialog> createState() => _FenceDialogState();
}

class _FenceDialogState extends State<_FenceDialog> {
  late final _name = TextEditingController(text: widget.name);
  var _radius = 150.0;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('New geofence'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        const SizedBox(height: 16),
        Text('Radius ${_radius.round()} m'),
        Slider(
          value: _radius,
          min: 50,
          max: 1000,
          divisions: 19,
          onChanged: (value) => setState(() => _radius = value),
        ),
        const Text('Phones do not detect less than 100 to 150 m reliably.'),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, (
          _name.text.trim().isEmpty ? widget.name : _name.text.trim(),
          _radius,
        )),
        child: const Text('Add'),
      ),
    ],
  );
}

class _MarkDialog extends StatefulWidget {
  const _MarkDialog();

  @override
  State<_MarkDialog> createState() => _MarkDialogState();
}

class _MarkDialogState extends State<_MarkDialog> {
  static const _common = [
    'I left the route now',
    'I am back on the route now',
    'I arrived now',
    'I crossed a geofence now',
    'This event was wrong',
    'An event is missing',
  ];

  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('What do you see?'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final text in _common)
            OutlinedButton(
              onPressed: () => Navigator.pop(context, text),
              child: Text(text),
            ),
          TextField(
            controller: _text,
            decoration: const InputDecoration(labelText: 'Something else'),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _text.text.trim()),
        child: const Text('Write'),
      ),
    ],
  );
}

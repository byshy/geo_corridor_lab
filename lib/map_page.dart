import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geo_corridor/geo_corridor.dart';

import 'dialogs.dart';
import 'lab.dart';
import 'lab_map.dart';
import 'log_page.dart';
import 'panels.dart';
import 'settings_page.dart';
import 'store.dart';

/// A map, and below it the one thing to do next: choose routes, draw one,
/// follow them, or place geofences.
class MapPage extends StatefulWidget {
  const MapPage(this.lab, {super.key});

  final Lab lab;

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  final _map = MapController();
  var _placesFences = false;
  var _ready = false;
  var _wasFollowing = false;

  /// Whether the map moves with the device.
  late var _follow = store.chosen.isEmpty;
  GeoPoint? _shown;

  Lab get lab => widget.lab;
  LabStore get store => lab.store;
  bool get _isDrawing => store.drawing != null && lab.progress == null;

  @override
  void initState() {
    super.initState();
    lab.addListener(_onChange);
  }

  @override
  void dispose() {
    lab.removeListener(_onChange);
    _map.dispose();
    super.dispose();
  }

  void _onChange() {
    if (lab.isFollowing && !_wasFollowing) _follow = true;
    _wasFollowing = lab.isFollowing;
    _keepInView();
  }

  void _keepInView() {
    final here = lab.here;
    if (!_ready || !_follow || here == null || here == _shown) return;
    final isFirst = _shown == null;
    _shown = here;
    _map.move(onMap(here), isFirst ? 15 : _map.camera.zoom);
  }

  void _toMe() {
    setState(() => _follow = true);
    _shown = null;
    _keepInView();
    if (lab.here == null) _say('Waiting for the first location');
  }

  void _show(Iterable<GeoPoint> points) {
    if (!_ready || points.isEmpty) return;
    setState(() => _follow = false);
    _map.fitCamera(
      CameraFit.coordinates(
        coordinates: points.map(onMap).toList(),
        padding: const EdgeInsets.all(48),
        maxZoom: 17,
      ),
    );
  }

  List<GeoPoint> get _allPoints => [
    if (lab.active case final active? when lab.progress != null)
      ...active.routes.expand((points) => points)
    else
      ...store.chosenRoutes.expand((route) => route.points),
  ];

  void _onTap(GeoPoint at) {
    if (_placesFences) {
      _askFence(at);
    } else if (_isDrawing) {
      lab.addPoint(at);
    }
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _onTapPoint(int index) async {
    final isLast = index == store.drawing!.points.length - 1;
    final all = await choose(context, 'Point ${index + 1}', [
      (Icons.close, 'Remove it', false),
      if (!isLast) (Icons.content_cut, 'Remove it and all after it', true),
    ]);
    if (all == null) return;
    await (all ? lab.removeFrom(index) : lab.removePoint(index));
  }

  Future<void> _askFence(GeoPoint at) async {
    final result = await showDialog<(String, double)>(
      context: context,
      builder: (_) => FenceDialog('Geofence ${store.fences.length + 1}'),
    );
    if (result != null) await lab.addFence(at, result.$2, result.$1);
  }

  Future<void> _askRemoveFence(LabFence fence) async {
    final remove = await confirm(
      context,
      fence.name,
      'Radius ${fence.radius.round()} m. Remove this geofence?',
      'Remove',
    );
    if (remove) await lab.removeFence(fence);
  }

  Future<void> _close() async {
    if (_placesFences) {
      setState(() => _placesFences = false);
      return;
    }
    if (lab.canUndo) {
      final lose = await confirm(
        context,
        'Stop drawing?',
        'What you changed will be lost.',
        'Stop drawing',
        cancel: 'Go on',
      );
      if (!lose) return;
    }
    await lab.cancelDrawing();
  }

  void _open(Widget page) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: lab,
    builder: (context, _) {
      final isDrawing = _isDrawing;
      final isStep = isDrawing || _placesFences;
      final drawing = store.drawing;
      return PopScope(
        canPop: !isStep,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _close();
        },
        child: Scaffold(
          appBar: AppBar(
            leading: isStep
                ? IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close),
                    onPressed: _close,
                  )
                : null,
            title: Text(
              _placesFences
                  ? 'Single geofences'
                  : !isDrawing
                  ? 'Geo Corridor Lab'
                  : drawing!.id == null
                  ? 'New route'
                  : 'Edit "${drawing.name}"',
            ),
            actions: isStep ? null : _actions(),
          ),
          body: Column(
            children: [
              if (!isStep) ProblemBanner(lab),
              Expanded(child: Stack(children: [_buildMap(), _mapButtons()])),
              _Panel(
                child: _placesFences
                    ? FencePanel(
                        lab,
                        onDone: () => setState(() => _placesFences = false),
                      )
                    : lab.progress != null
                    ? FollowPanel(lab)
                    : isDrawing
                    ? DrawPanel(lab)
                    : PlanPanel(
                        lab,
                        onDraw: (from) =>
                            from == null ? _toMe() : _show(from.points),
                      ),
              ),
            ],
          ),
        ),
      );
    },
  );

  List<Widget> _actions() => [
    TextButton.icon(
      icon: const Icon(Icons.article_outlined),
      label: const Text('Log'),
      onPressed: () => _open(LogPage(lab)),
    ),
    PopupMenuButton<VoidCallback>(
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: () => _open(SettingsPage(lab)),
          child: const Text('Settings'),
        ),
        PopupMenuItem(
          value: () => setState(() => _placesFences = true),
          child: const Text('Test single geofences'),
        ),
        PopupMenuItem(
          value: lab.toggleFences,
          child: Text(
            store.showFences
                ? 'Hide the geofences of the routes'
                : 'Show the geofences of the routes',
          ),
        ),
      ],
    ),
  ];

  Widget _buildMap() => LabMap(
    lab,
    controller: _map,
    onTap: _onTap,
    onTapPoint: _onTapPoint,
    onTapFence: _askRemoveFence,
    onReady: () {
      _ready = true;
      // Drawing on the map must wait until it is there.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_follow) {
          _keepInView();
        } else {
          _show(_allPoints);
        }
      });
    },
    onMovedByHand: () {
      if (_follow) setState(() => _follow = false);
    },
  );

  Widget _mapButtons() => Positioned(
    right: 12,
    bottom: 12,
    child: Column(
      spacing: 8,
      children: [
        if (_allPoints.isNotEmpty)
          FloatingActionButton.small(
            heroTag: 'all',
            tooltip: 'Show the whole route',
            onPressed: () => _show(_allPoints),
            child: const Icon(Icons.zoom_out_map),
          ),
        FloatingActionButton.small(
          heroTag: 'me',
          tooltip: 'Where I am',
          onPressed: _toMe,
          child: Icon(_follow ? Icons.my_location : Icons.location_searching),
        ),
      ],
    ),
  );
}

/// Takes at most half of the screen, so that the map stays useful.
class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    elevation: 8,
    child: SafeArea(
      top: false,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 150),
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.5,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: child,
          ),
        ),
      ),
    ),
  );
}

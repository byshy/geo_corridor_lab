import 'package:flutter/material.dart';
import 'package:geo_corridor/geo_corridor.dart';

import 'dialogs.dart';
import 'lab.dart';
import 'route_badge.dart';
import 'store.dart';
import 'words.dart';

/// [content] scrolls when there is no room for all of it; [actions] are always
/// in reach.
class _Content extends StatelessWidget {
  const _Content({required this.content, required this.actions});

  final List<Widget> content;
  final Widget actions;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Flexible(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: content,
          ),
        ),
      ),
      const SizedBox(height: 12),
      actions,
    ],
  );
}

enum _RouteAction { edit, variant, reverse, rename, delete }

/// Below the map before the start: which routes to follow.
class PlanPanel extends StatelessWidget {
  const PlanPanel(this.lab, {required this.onDraw, super.key});

  final Lab lab;

  /// Called after drawing has begun, with the route it began from.
  final void Function(LabRoute? from) onDraw;

  Future<void> _draw() async {
    await lab.drawNew();
    onDraw(null);
  }

  Future<void> _openMenu(BuildContext context, LabRoute route) async {
    final action = await choose(context, route.name, [
      (Icons.edit_location_alt_outlined, 'Edit', _RouteAction.edit),
      (
        Icons.alt_route,
        'Draw another one that begins like it',
        _RouteAction.variant,
      ),
      (Icons.swap_vert, 'Reverse the direction', _RouteAction.reverse),
      (Icons.abc, 'Rename', _RouteAction.rename),
      (Icons.delete_outline, 'Delete', _RouteAction.delete),
    ]);
    if (action == null || !context.mounted) return;
    switch (action) {
      case _RouteAction.edit || _RouteAction.variant:
        await lab.drawFrom(route, asNew: action == _RouteAction.variant);
        onDraw(route);
      case _RouteAction.reverse:
        await lab.reverseRoute(route);
      case _RouteAction.rename:
        final name = await askRouteName(
          context,
          lab.store,
          initial: route.name,
          id: route.id,
        );
        if (name != null) await lab.renameRoute(route, name);
      case _RouteAction.delete:
        final delete = await confirm(
          context,
          'Delete "${route.name}"?',
          'This cannot be undone.',
          'Delete',
        );
        if (delete) await lab.deleteRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final store = lab.store;
    final chosen = store.chosenRoutes;
    if (store.routes.isEmpty) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text('Draw your first route', style: theme.textTheme.titleMedium),
          const Text('Tap the map along the roads you are going to take.'),
          const SizedBox(height: 4),
          FilledButton.icon(
            icon: const Icon(Icons.draw_outlined),
            label: const Text('Draw a route'),
            onPressed: lab.busy ? null : _draw,
          ),
        ],
      );
    }
    return _Content(
      content: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Which routes may you take?',
                style: theme.textTheme.titleMedium,
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Draw'),
              onPressed: lab.busy ? null : _draw,
            ),
          ],
        ),
        Text(
          lab.hasTooManyRoutes
              ? 'Too many for ${store.settings.maxActiveFences} geofences. '
                    'Choose fewer, or allow more geofences in the settings.'
              : switch (chosen.length) {
                  0 => 'Tap a route to choose it.',
                  1 when store.routes.length == 1 =>
                    'To test several routes, draw another one.',
                  1 => 'Tap another one to follow both at once.',
                  _ => 'On a road they share you count as being on number 1.',
                },
          style: theme.textTheme.bodyMedium?.copyWith(
            color: lab.hasTooManyRoutes
                ? theme.colorScheme.error
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
        for (final route in store.routes)
          _RouteTile(
            route,
            number: switch (store.chosen.indexOf(route.id)) {
              -1 => null,
              final at => at + 1,
            },
            onTap: () => lab.toggleRoute(route),
            onMenu: () => _openMenu(context, route),
          ),
      ],
      actions: FilledButton.icon(
        icon: const Icon(Icons.play_arrow),
        label: Text(switch (chosen.length) {
          0 => 'Choose a route',
          1 => 'Follow "${chosen.single.name}"',
          final count => 'Follow $count routes',
        }, overflow: TextOverflow.ellipsis),
        onPressed: lab.busy || chosen.isEmpty || lab.hasTooManyRoutes
            ? null
            : lab.startRoute,
      ),
    );
  }
}

class _RouteTile extends StatelessWidget {
  const _RouteTile(
    this.route, {
    required this.number,
    required this.onTap,
    required this.onMenu,
  });

  final LabRoute route;
  final int? number;
  final VoidCallback onTap;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) => Semantics(
    checked: number != null,
    child: ListTile(
      contentPadding: EdgeInsets.zero,
      minTileHeight: 52,
      leading: RouteBadge(route.label.color, number: number),
      title: Text(route.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(distance(route.lengthMeters)),
      trailing: IconButton(
        tooltip: 'Edit, rename or delete',
        icon: const Icon(Icons.more_vert),
        onPressed: onMenu,
      ),
      onTap: onTap,
    ),
  );
}

/// Below the map while a route is drawn.
class DrawPanel extends StatelessWidget {
  const DrawPanel(this.lab, {super.key});

  final Lab lab;

  Future<void> _save(BuildContext context) async {
    final drawing = lab.store.drawing!;
    final name = drawing.id != null
        ? drawing.name
        : await askRouteName(context, lab.store, initial: drawing.name);
    if (name != null) await lab.finishDrawing(name);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final points = lab.store.drawing!.points;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          points.length < 2
              ? 'No route yet'
              : '${points.length} points, ${distance(lengthOf(points))}',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(switch (points.length) {
          0 => 'Tap the map where you start.',
          1 => 'Now tap along the road, at every bend, up to the end.',
          _ => 'Tap on to make it longer. Tap a point to remove it.',
        }),
        const SizedBox(height: 12),
        Row(
          spacing: 12,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.undo),
              label: const Text('Undo'),
              onPressed: lab.canUndo ? lab.undo : null,
            ),
            Expanded(
              child: FilledButton.icon(
                icon: const Icon(Icons.check),
                label: const Text('Save the route'),
                onPressed: points.length < 2 ? null : () => _save(context),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Below the map while routes are followed, and after arriving: what the
/// package thinks, next to where the device really is.
class FollowPanel extends StatelessWidget {
  const FollowPanel(this.lab, {super.key});

  final Lab lab;

  Future<void> _stop(BuildContext context) async {
    final stop = await confirm(
      context,
      'Stop following?',
      'The trip ends here. The log keeps what happened.',
      'Stop',
      cancel: 'Go on',
    );
    if (stop) await lab.stopRoute();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final store = lab.store;
    final progress = lab.progress!;
    final label = store.labelOf(progress.routeIndex ?? 0);
    final color = switch (progress.status) {
      CorridorStatus.approaching => theme.colorScheme.outline,
      CorridorStatus.offRoute => Colors.deepOrange.shade800,
      _ => routeColor(label.color),
    };
    final here = lab.here;
    final truth = here == null ? null : lab.active?.measure(here);
    final last = lab.events.firstOrNull?.$1;
    final content = <Widget>[
      Text(
        statusOf(progress, store),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.headlineSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.bold,
        ),
      ),
      if (progress.status == CorridorStatus.approaching)
        Text(
          store.followed.length > 1
              ? 'It begins when you reach one of the routes.'
              : 'It begins when you reach the route.',
        )
      else ...[
        LinearProgressIndicator(
          value: progress.fraction,
          minHeight: 8,
          borderRadius: BorderRadius.circular(4),
          color: color,
        ),
        Text(
          '${distance(progress.distanceMeters)} of '
          '${distance(progress.routeLengthMeters)}'
          '${!lab.isFollowing ? '' : '. Leaving is noticed after about ${distance(progress.detectionMeters)}'}',
        ),
      ],
      if (!progress.isFullyMonitored && lab.isFollowing)
        Text(
          'The system refused some geofences.',
          style: TextStyle(color: theme.colorScheme.error),
        ),
      if (truth != null && lab.isFollowing)
        for (final (i, measure) in truth.indexed)
          Row(
            spacing: 8,
            children: [
              RouteBadge(store.labelOf(i).color, number: i + 1, size: 22),
              Expanded(
                child: Text(
                  store.labelOf(i).name,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text('you are ${distance(measure.offset)} from it'),
            ],
          ),
      if (last != null)
        Text(
          'Last event: ${titleOf(last, store)}, '
          '${TimeOfDay.fromDateTime(last.time.toLocal()).format(context)}, '
          '${sourceOf(last)}',
          style: theme.textTheme.bodySmall,
        ),
    ];
    return _Content(
      content: [
        for (final (i, line) in content.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
            child: line,
          ),
      ],
      actions: lab.isFollowing
          ? Row(
              spacing: 12,
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    icon: const Icon(Icons.flag),
                    label: const Text('Note what happened'),
                    onPressed: () => markMoment(context, lab),
                  ),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.colorScheme.error,
                  ),
                  icon: const Icon(Icons.stop),
                  label: const Text('Stop'),
                  onPressed: lab.busy ? null : () => _stop(context),
                ),
              ],
            )
          : FilledButton.icon(
              icon: const Icon(Icons.check),
              label: const Text('Done'),
              onPressed: lab.busy ? null : lab.stopRoute,
            ),
    );
  }
}

/// Below the map while geofences are placed by hand.
class FencePanel extends StatelessWidget {
  const FencePanel(this.lab, {required this.onDone, super.key});

  final Lab lab;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        '${lab.store.fences.length} placed',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 4),
      const Text(
        'Tap the map to add one, or its center to remove it. They work '
        'without a route, and stay until you remove them.',
      ),
      const SizedBox(height: 12),
      Row(
        spacing: 12,
        children: [
          if (lab.store.fences.isNotEmpty)
            OutlinedButton.icon(
              icon: const Icon(Icons.flag),
              label: const Text('Note'),
              onPressed: () => markMoment(context, lab),
            ),
          Expanded(
            child: FilledButton(onPressed: onDone, child: const Text('Done')),
          ),
        ],
      ),
    ],
  );
}

/// What keeps this from working, one thing at a time.
class ProblemBanner extends StatelessWidget {
  const ProblemBanner(this.lab, {super.key});

  final Lab lab;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final problems = [...?lab.check?.problems]
      ..sort((a, b) => (a.blocks ? 0 : 1) - (b.blocks ? 0 : 1));
    final error = lab.error;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (problems.firstOrNull case final problem?)
          ColoredBox(
            color: problem.blocks
                ? colors.errorContainer
                : const Color(0xFFFFF3E0),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
              child: Row(
                spacing: 12,
                children: [
                  Icon(
                    Icons.warning_amber,
                    color: problem.blocks
                        ? colors.error
                        : Colors.orange.shade900,
                  ),
                  Expanded(
                    child: Text(
                      '${problem.text}'
                      '${problems.length > 1 ? ' (and ${problems.length - 1} more)' : ''}',
                      style: const TextStyle(color: Colors.black87),
                    ),
                  ),
                  TextButton(
                    onPressed: () => lab.fix(problem),
                    child: const Text('Fix'),
                  ),
                ],
              ),
            ),
          ),
        if (error != null)
          ColoredBox(
            color: colors.errorContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Text(
                error,
                style: TextStyle(color: colors.onErrorContainer),
              ),
            ),
          ),
      ],
    );
  }
}

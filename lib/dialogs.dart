import 'package:flutter/material.dart';

import 'lab.dart';
import 'store.dart';

Future<bool> confirm(
  BuildContext context,
  String title,
  String text,
  String action, {
  String cancel = 'Cancel',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// Asks for one of [options], shown as large buttons from the bottom.
Future<T?> choose<T>(
  BuildContext context,
  String title,
  List<(IconData, String, T)> options,
) => showModalBottomSheet<T>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(title, style: Theme.of(context).textTheme.titleLarge),
          ),
          for (final (icon, text, value) in options)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              minTileHeight: 56,
              leading: Icon(icon),
              title: Text(text),
              onTap: () => Navigator.pop(context, value),
            ),
        ],
      ),
    ),
  ),
);

/// Asks for text. [problem] tells what is wrong with it, or null.
Future<String?> askText(
  BuildContext context, {
  required String title,
  required String label,
  required String action,
  String initial = '',
  String? Function(String text)? problem,
}) => showDialog<String>(
  context: context,
  builder: (_) => _TextDialog(title, label, action, initial, problem),
);

class _TextDialog extends StatefulWidget {
  const _TextDialog(
    this.title,
    this.label,
    this.action,
    this.initial,
    this.problem,
  );

  final String title;
  final String label;
  final String action;
  final String initial;
  final String? Function(String text)? problem;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _text = TextEditingController(text: widget.initial)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.length,
    );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _text,
    builder: (context, _) {
      final text = _text.text.trim();
      final problem = text.isEmpty ? null : widget.problem?.call(text);
      final done = text.isEmpty || problem != null
          ? null
          : () => Navigator.pop(context, text);
      return AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _text,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (_) => done?.call(),
          decoration: InputDecoration(
            labelText: widget.label,
            errorText: problem,
            helperText: ' ',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(onPressed: done, child: Text(widget.action)),
        ],
      );
    },
  );
}

Future<String?> askRouteName(
  BuildContext context,
  LabStore store, {
  required String initial,
  int? id,
}) => askText(
  context,
  title: 'Name the route',
  label: 'Name',
  action: 'Save',
  initial: initial,
  problem: (name) => store.hasName(name, except: id)
      ? 'There is a route with this name'
      : null,
);

/// What the tester sees goes to the log, next to what the package thinks.
Future<void> markMoment(BuildContext context, Lab lab) async {
  const other = '';
  final several = lab.isFollowing && lab.store.followed.length > 1;
  final choice = await choose(context, 'What happened just now?', [
    (
      Icons.call_split,
      several ? 'I left all routes' : 'I left the route',
      'I left the route now',
    ),
    if (several)
      for (final label in lab.store.followed)
        (Icons.route, 'I am on "${label.name}"', 'I am on "${label.name}" now')
    else
      (Icons.merge, 'I am back on the route', 'I am back on the route now'),
    (Icons.sports_score, 'I arrived', 'I arrived now'),
    if (lab.store.fences.isNotEmpty)
      (Icons.adjust, 'I crossed a geofence', 'I crossed a geofence now'),
    (Icons.error_outline, 'The last event was wrong', 'This event was wrong'),
    (
      Icons.notifications_off_outlined,
      'An event is missing',
      'An event is missing',
    ),
    (Icons.edit_outlined, 'Something else', other),
  ]);
  if (choice == null || !context.mounted) return;
  final text = choice != other
      ? choice
      : await askText(
          context,
          title: 'What happened?',
          label: 'In your words',
          action: 'Write',
        );
  if (text == null) return;
  lab.mark(text);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(const SnackBar(content: Text('Written to the log')));
}

/// The name and radius of a new geofence.
class FenceDialog extends StatefulWidget {
  const FenceDialog(this.name, {super.key});

  final String name;

  @override
  State<FenceDialog> createState() => _FenceDialogState();
}

class _FenceDialogState extends State<FenceDialog> {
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
    content: SingleChildScrollView(
      child: Column(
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

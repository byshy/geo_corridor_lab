import 'package:flutter/material.dart';

import 'lab.dart';
import 'store.dart';

/// Pops with the route to open.
class SavedRoutesPage extends StatelessWidget {
  const SavedRoutesPage(this.lab, {super.key});

  final Lab lab;

  Future<void> _save(BuildContext context) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(lab.store.saved),
    );
    if (name != null) await lab.saveDraft(name);
  }

  Future<void> _delete(BuildContext context, SavedRoute route) async {
    final delete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "${route.name}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (delete ?? false) await lab.deleteSaved(route);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: lab,
    builder: (context, _) {
      final saved = lab.store.saved;
      return Scaffold(
        appBar: AppBar(title: const Text('Saved routes')),
        body: ListView(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton.icon(
                icon: const Icon(Icons.bookmark_add_outlined),
                label: const Text('Save the drawn route'),
                onPressed: lab.isDraftUnsaved ? () => _save(context) : null,
              ),
            ),
            if (lab.store.draft.length < 2)
              const _Hint('Draw a route with at least 2 points to save it.')
            else if (!lab.isDraftUnsaved)
              const _Hint('The drawn route is saved.'),
            for (final route in saved)
              ListTile(
                leading: const Icon(Icons.route),
                title: Text(route.name),
                subtitle: Text(
                  '${route.points.length} points, '
                  '${(route.lengthMeters / 1000).toStringAsFixed(2)} km',
                ),
                trailing: IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _delete(context, route),
                ),
                onTap: () => Navigator.pop(context, route),
              ),
          ],
        ),
      );
    },
  );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    child: Text(text, textAlign: TextAlign.center),
  );
}

class _NameDialog extends StatefulWidget {
  const _NameDialog(this.saved);

  final List<SavedRoute> saved;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _name,
    builder: (context, _) {
      final name = _name.text.trim();
      final exists = widget.saved.any((route) => route.name == name);
      return AlertDialog(
        title: const Text('Save the route'),
        content: TextField(
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: 'Name',
            helperText: exists ? 'Replaces the saved route' : ' ',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: name.isEmpty ? null : () => Navigator.pop(context, name),
            child: Text(exists ? 'Replace' : 'Save'),
          ),
        ],
      );
    },
  );
}

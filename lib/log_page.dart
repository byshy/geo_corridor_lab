import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import 'lab.dart';
import 'log.dart';

class LogPage extends StatefulWidget {
  const LogPage(this.lab, {super.key});

  final Lab lab;

  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  static const _filters = {
    'Events': ['STREAM', 'EVENT', 'FENCE', 'MARK'],
    'Decisions': ['PACKAGE'],
    'Problems': ['ERROR', 'DEVICE'],
    'Everything': <String>[],
  };

  var _filter = 'Events';
  List<String> _lines = const [];
  var _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final lines = await FileLog.lines();
    if (!mounted) return;
    setState(() {
      _lines = lines;
      _loading = false;
    });
  }

  Future<void> _share(BuildContext context) async {
    // iPads need to know where to show the sheet.
    final box = context.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    try {
      final file = await widget.lab.exportLog();
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)], sharePositionOrigin: origin),
      );
    } catch (error, stack) {
      FileLog.error('share', error, stack);
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not share: $error')));
    }
  }

  Future<void> _clear() async {
    final clear = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear the log?'),
        content: const Text('Share it first if you still need it.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (clear != true) return;
    await FileLog.clear();
    FileLog.add('USER', 'cleared the log');
    await widget.lab.runCheck();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final kinds = _filters[_filter]!;
    final shown = [
      for (final line in _lines.reversed)
        if (kinds.isEmpty || kinds.any((kind) => line.contains('] $kind ')))
          line,
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Log'),
        actions: [
          IconButton(
            tooltip: 'Reload',
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
          IconButton(
            tooltip: 'Clear',
            icon: const Icon(Icons.delete_outline),
            onPressed: _clear,
          ),
          Builder(
            builder: (context) => IconButton(
              tooltip: 'Share the file',
              icon: const Icon(Icons.ios_share),
              onPressed: () => _share(context),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              spacing: 8,
              children: [
                for (final name in _filters.keys)
                  ChoiceChip(
                    label: Text(name),
                    showCheckmark: false,
                    selected: name == _filter,
                    onSelected: (_) => setState(() => _filter = name),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : shown.isEmpty
                ? const Center(child: Text('Nothing yet'))
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: SelectableText(
                        shown[i],
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

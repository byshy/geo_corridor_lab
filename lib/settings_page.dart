import 'package:flutter/material.dart';
import 'package:geo_corridor/geo_corridor.dart';

import 'lab.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage(this.lab, {super.key});

  final Lab lab;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  static const _presets = {
    'Driving': CorridorSettings.driving(),
    'Cycling': CorridorSettings.cycling(),
    'Walking': CorridorSettings.walking(),
  };

  static const _labels = {
    'tolerance': 'Distance from the line that is still on it (m)',
    'radius': 'Geofence radius (m)',
    'spacing': 'Distance between geofences (m)',
    'arrival': 'Arrival radius (m)',
    'progress': 'Distance between progress events (m)',
    'maxFences': 'Geofences at once',
    'behind': 'Geofences kept behind',
    'confirmations': 'Locations in a row before offRoute',
    'maxFixAgeMs': 'Oldest location used (ms)',
  };

  static const _whole = {'maxFences', 'behind', 'confirmations', 'maxFixAgeMs'};

  late final _fields = {
    for (final key in _labels.keys) key: TextEditingController(),
  };
  String? _error;

  @override
  void initState() {
    super.initState();
    _show(widget.lab.store.settings);
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  void _show(CorridorSettings settings) {
    settings.toJson().forEach((key, value) {
      _fields[key]!.text = (value! as num).toStringAsFixed(0);
    });
  }

  Future<void> _save() async {
    final lab = widget.lab;
    try {
      final settings = CorridorSettings.fromJson({
        for (final MapEntry(:key, :value) in _fields.entries)
          key: _whole.contains(key)
              ? int.parse(value.text)
              : double.parse(value.text),
      })..validate();
      lab.store.settings = settings;
    } on FormatException {
      setState(() => _error = 'Every field needs a number.');
      return;
    } on ArgumentError catch (error) {
      setState(() => _error = '${error.message}');
      return;
    }
    await lab.saveSettings();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.lab.store;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        actions: [TextButton(onPressed: _save, child: const Text('Save'))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.lab.isFollowing)
            const Text('Route settings hold from the next route you start.'),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Pass locations to the package'),
            subtitle: const Text(
              'Turn off to test geofences alone, as when the app is closed',
            ),
            value: store.passLocations,
            onChanged: (value) => setState(() => store.passLocations = value),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Notify about every event'),
            value: store.notify,
            onChanged: (value) => setState(() => store.notify = value),
          ),
          DropdownButtonFormField<int>(
            decoration: const InputDecoration(labelText: 'A location every'),
            initialValue: store.intervalSeconds,
            items: [
              for (final seconds in const [1, 2, 5, 10, 30])
                DropdownMenuItem(value: seconds, child: Text('$seconds s')),
            ],
            onChanged: (value) => store.intervalSeconds = value!,
          ),
          DropdownButtonFormField<LocationUpdateMode>(
            decoration: const InputDecoration(
              labelText: 'Location use of the background service',
            ),
            initialValue: store.updateMode,
            items: [
              for (final mode in LocationUpdateMode.values)
                DropdownMenuItem(value: mode, child: Text(mode.name)),
            ],
            onChanged: (value) => store.updateMode = value!,
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 8,
            children: [
              for (final MapEntry(:key, :value) in _presets.entries)
                ActionChip(label: Text(key), onPressed: () => _show(value)),
            ],
          ),
          for (final MapEntry(:key, value: label) in _labels.entries)
            TextField(
              controller: _fields[key],
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: label),
            ),
        ],
      ),
    );
  }
}

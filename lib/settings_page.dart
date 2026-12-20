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

  // Only kept when saved.
  late var _passLocations = widget.lab.store.passLocations;
  late var _notify = widget.lab.store.notify;
  late var _seconds = widget.lab.store.intervalSeconds;
  late var _mode = widget.lab.store.updateMode;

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

  void _show(CorridorSettings settings) =>
      _texts(settings).forEach((key, text) => _fields[key]!.text = text);

  static Map<String, String> _texts(CorridorSettings settings) => {
    for (final MapEntry(:key, :value) in settings.toJson().entries)
      key: (value! as num).toStringAsFixed(0),
  };

  /// The preset all fields agree with, if there is one.
  String? get _preset => _presets.entries
      .where(
        (preset) => _texts(
          preset.value,
        ).entries.every((e) => _fields[e.key]!.text == e.value),
      )
      .firstOrNull
      ?.key;

  Future<void> _save() async {
    final lab = widget.lab;
    try {
      final settings = CorridorSettings.fromJson({
        for (final MapEntry(:key, :value) in _fields.entries)
          key: _whole.contains(key)
              ? int.parse(value.text)
              : double.parse(value.text),
      })..validate();
      lab.store
        ..settings = settings
        ..passLocations = _passLocations
        ..notify = _notify
        ..intervalSeconds = _seconds
        ..updateMode = _mode;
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
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.lab.isFollowing)
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: Text('You are on a trip. The next one will use these.'),
            ),
          Text('How you travel', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          ListenableBuilder(
            listenable: Listenable.merge(_fields.values),
            builder: (context, _) => SegmentedButton<String>(
              emptySelectionAllowed: true,
              showSelectedIcon: false,
              segments: [
                for (final name in _presets.keys)
                  ButtonSegment(value: name, label: Text(name)),
              ],
              selected: {?_preset},
              onSelectionChanged: (names) {
                if (names.isNotEmpty) _show(_presets[names.single]!);
              },
            ),
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Use live locations while the app is open'),
            subtitle: const Text(
              'Off: only geofences, as when the app is closed',
            ),
            value: _passLocations,
            onChanged: (value) => setState(() => _passLocations = value),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Notify about every event'),
            value: _notify,
            onChanged: (value) => setState(() => _notify = value),
          ),
          ExpansionTile(
            title: const Text('Advanced'),
            // Fields that are not there cannot be saved.
            maintainState: true,
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 16),
            shape: const Border(),
            children: [
              DropdownButtonFormField<int>(
                decoration: const InputDecoration(
                  labelText: 'Live location every',
                ),
                initialValue: _seconds,
                items: [
                  for (final seconds in const [1, 2, 5, 10, 30])
                    DropdownMenuItem(value: seconds, child: Text('$seconds s')),
                ],
                onChanged: (value) => _seconds = value!,
              ),
              DropdownButtonFormField<LocationUpdateMode>(
                decoration: const InputDecoration(
                  labelText: 'Location use of the background service',
                ),
                initialValue: _mode,
                items: [
                  for (final mode in LocationUpdateMode.values)
                    DropdownMenuItem(value: mode, child: Text(mode.name)),
                ],
                onChanged: (value) => _mode = value!,
              ),
              for (final MapEntry(:key, value: label) in _labels.entries)
                TextField(
                  controller: _fields[key],
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: label),
                ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              if (_error != null)
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              FilledButton(onPressed: _save, child: const Text('Save')),
            ],
          ),
        ),
      ),
    );
  }
}

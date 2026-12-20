import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:geo_corridor/geo_corridor.dart';

import 'lab.dart';
import 'log.dart';
import 'map_page.dart';
import 'notify.dart';
import 'store.dart';

void main() {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    await FileLog.open('app');
    FileLog.add('START', 'app, ${WidgetsBinding.instance.lifecycleState}');
    GeoCorridor.logger = (line) => FileLog.add('PACKAGE', line);
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      FileLog.error('flutter', details.exception, details.stack);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      FileLog.error('uncaught', error, stack);
      return true;
    };

    var store = LabStore();
    try {
      store = await LabStore.load();
    } catch (error, stack) {
      FileLog.error('load', error, stack);
    }
    try {
      await initNotifications();
    } catch (error, stack) {
      FileLog.error('init notifications', error, stack);
    }
    final lab = Lab(store);
    runApp(LabApp(lab));
    await lab.init();
  }, (error, stack) => FileLog.error('zone', error, stack));
}

class LabApp extends StatelessWidget {
  const LabApp(this.lab, {super.key});

  final Lab lab;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Geo Corridor Lab',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorSchemeSeed: Colors.indigo,
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(minimumSize: const Size(64, 48)),
      ),
    ),
    home: MapPage(lab),
  );
}

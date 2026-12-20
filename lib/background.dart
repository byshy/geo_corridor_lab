import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:geo_corridor/geo_corridor.dart';

import 'log.dart';
import 'notify.dart';
import 'store.dart';
import 'words.dart';

const corridorService = 'geo_corridor_lab';

CorridorService serviceFor(LocationUpdateMode mode) => CorridorService(
  callbackDispatcher: callbackDispatcher,
  notificationChannelId: corridorService,
  notificationTitle: 'Geo Corridor Lab',
  notificationText: 'Testing a route or geofences',
  locationUpdateMode: mode,
);

String describeEvent(CorridorEvent event) {
  final delay = DateTime.now().difference(event.time).inMilliseconds / 1000;
  return '${event.type.name} at ${event.distanceMeters.round()} of '
      '${event.routeLengthMeters.round()} m, '
      '${event.offsetMeters?.round() ?? '?'} m from the line, '
      'route=${event.routeIndex}'
      '${event.previousRouteIndex == null ? '' : ' after ${event.previousRouteIndex}'}, '
      'source=${event.source.name}, ${delay.toStringAsFixed(1)} s ago';
}

/// Runs in its own isolate for every geofence event, also when the app is
/// closed.
@pragma('vm:entry-point')
void callbackDispatcher() {
  WidgetsFlutterBinding.ensureInitialized();
  // Not awaited before the handler is set: the event may be waiting already.
  final ready = _prepare();
  GeoCorridor.handleBackground(
    onEvent: (event) async {
      await ready;
      // Read again: another route may have been started since.
      final store = await _loadStore();
      FileLog.add('EVENT', describeEvent(event));
      if (store.notify) {
        await notify(titleOf(event, store), detailsOf(event));
      }
      return true;
    },
    onOtherGeofence: (event) async {
      await ready;
      // Read again: another route may have been started since.
      final store = await _loadStore();
      final name = store.fences
          .where((fence) => fence.id == event.zoneId)
          .firstOrNull
          ?.name;
      final location = event.location;
      FileLog.add(
        'FENCE',
        '${event.type.name} "${name ?? 'unknown'}" (${event.zoneId}), '
            '${location == null ? 'no location' : '${location.coordinate.latitude.degrees},'
                      '${location.coordinate.longitude.degrees} '
                      '±${location.accuracyMeters?.round()} m at '
                      '${FileLog.stamp(location.timestamp.toLocal())}'}',
      );
      if (store.notify) {
        await notify('Geofence: ${event.type.name}', name ?? event.zoneId);
      }
      return true;
    },
  );
}

Future<void> _prepare() async {
  // What the package says before the file is open must not get lost.
  final early = <String>[];
  GeoCorridor.logger = early.add;
  try {
    await FileLog.open('bg');
  } catch (error) {
    debugPrint('LAB cannot open the log: $error');
  }
  GeoCorridor.logger = (line) => FileLog.add('PACKAGE', line);
  for (final line in early) {
    FileLog.add('PACKAGE', '(early) $line');
  }
  FlutterError.onError = (details) =>
      FileLog.error('flutter', details.exception, details.stack);
  PlatformDispatcher.instance.onError = (error, stack) {
    FileLog.error('uncaught', error, stack);
    return true;
  };
  FileLog.add('START', 'background handler');
  try {
    await initNotifications();
  } catch (error) {
    FileLog.error('init notifications', error);
  }
}

Future<LabStore> _loadStore() async {
  try {
    return await LabStore.load();
  } catch (error) {
    FileLog.error('load', error);
    return LabStore();
  }
}

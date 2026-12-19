import 'dart:io';

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import 'log.dart';
import 'notify.dart';

const _channel = MethodChannel('lab/device');

/// Everything in the phone that decides whether this can work.
class DeviceCheck {
  DeviceCheck._(this.raw, this.problems);

  final Map<String, Object?> raw;
  final List<DeviceProblem> problems;

  static Future<DeviceCheck> run() async {
    final raw = <String, Object?>{};
    Future<void> read(String name, Future<Object?> Function() get) async {
      try {
        final value = await get();
        if (value is Map) {
          raw.addAll(value.cast<String, Object?>());
        } else {
          raw[name] = value;
        }
      } catch (error) {
        raw[name] = 'failed: $error';
      }
    }

    await read('device', () => _channel.invokeMethod<Map>('snapshot'));
    await read('locationOn', () => Geolocator.isLocationServiceEnabled());
    await read(
      'locationPermission',
      () async => (await Geolocator.checkPermission()).name,
    );
    await read(
      'locationAccuracy',
      () async => (await Geolocator.getLocationAccuracy()).name,
    );
    await read('notifications', hasNotificationPermission);

    return DeviceCheck._(raw, [
      if (raw['locationOn'] == false) DeviceProblem.locationOff,
      if (raw['locationPermission'] != LocationPermission.always.name)
        DeviceProblem.notAlways,
      if (raw['locationAccuracy'] == LocationAccuracyStatus.reduced.name)
        DeviceProblem.notPrecise,
      if (raw['notifications'] != true) DeviceProblem.noNotifications,
      if (raw['backgroundRefresh'] == false) DeviceProblem.noBackgroundRefresh,
      if (raw['backgroundRestricted'] == true) DeviceProblem.restricted,
      if (raw['batteryUnrestricted'] == false) DeviceProblem.battery,
      if (raw['powerSave'] == true) DeviceProblem.powerSave,
    ]);
  }

  @override
  String toString() => raw.entries.map((e) => '${e.key}=${e.value}').join(', ');
}

enum DeviceProblem {
  locationOff('Location is turned off', blocks: true),
  notAlways('Location is not allowed "always"', blocks: true),
  notPrecise('Precise location is off', blocks: true),
  noNotifications('Notifications are off, so you will not see events'),
  noBackgroundRefresh('Background App Refresh is off: nothing while closed'),
  restricted('Background use is restricted: nothing while closed'),
  battery('Battery use is optimized, which can delay events'),
  powerSave('Power saving is on, which can delay events');

  const DeviceProblem(this.text, {this.blocks = false});

  final String text;

  /// Whether a route cannot start like this.
  final bool blocks;

  Future<void> fix() async {
    FileLog.add('USER', 'fix $name');
    switch (this) {
      case locationOff:
        await Geolocator.openLocationSettings();
      case notAlways:
        await _askAlways();
      case noNotifications:
        if (!await askNotificationPermission()) {
          await Geolocator.openAppSettings();
        }
      case battery:
        await _channel.invokeMethod<void>('batterySettings');
      case notPrecise || noBackgroundRefresh || restricted || powerSave:
        await Geolocator.openAppSettings();
    }
  }

  static Future<void> _askAlways() async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    // "Always" can only be asked for after "while using the app". The system
    // asks at most once; after that only the settings help.
    if (permission == LocationPermission.whileInUse && Platform.isAndroid) {
      permission = await Geolocator.requestPermission();
    }
    FileLog.add('USER', 'location permission: ${permission.name}');
    if (permission != LocationPermission.always) {
      await Geolocator.openAppSettings();
    }
  }
}

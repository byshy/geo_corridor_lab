import CoreLocation
import Flutter
import UIKit
import geofence_foreground_service

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var launchedForLocation = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    launchedForLocation = launchOptions?[.location] != nil
    // Lets the background handler show notifications.
    GeofenceForegroundServicePlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LabDevice") else { return }
    FlutterMethodChannel(name: "lab/device", binaryMessenger: registrar.messenger())
      .setMethodCallHandler { [weak self] call, result in
        guard let self, call.method == "snapshot" else {
          return result(FlutterMethodNotImplemented)
        }
        result(self.snapshot())
      }
  }

  private func snapshot() -> [String: Any] {
    var info = utsname()
    uname(&info)
    let model = withUnsafeBytes(of: &info.machine) {
      String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
    }
    let location = CLLocationManager()
    let refresh = UIApplication.shared.backgroundRefreshStatus
    return [
      "phone": "Apple \(model)",
      "system": "iOS \(UIDevice.current.systemVersion)",
      // Without it iOS does not start the app for a geofence.
      "backgroundRefresh": refresh == .available,
      "powerSave": ProcessInfo.processInfo.isLowPowerModeEnabled,
      "monitoredRegions": location.monitoredRegions.map(\.identifier).sorted(),
      "launchedForLocation": launchedForLocation,
    ]
  }
}

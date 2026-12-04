import Flutter
import UIKit
import GoogleMaps

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    var mapsKey = Bundle.main.object(forInfoDictionaryKey: "GoogleMapsApiKey") as? String ?? ""
    let encoded = Bundle.main.object(forInfoDictionaryKey: "StopIQDartDefines") as? String ?? ""
    for entry in encoded.split(separator: ",") {
      if let data = Data(base64Encoded: String(entry)), let value = String(data: data, encoding: .utf8), value.hasPrefix("GOOGLE_MAPS_API_KEY=") {
        mapsKey = String(value.dropFirst("GOOGLE_MAPS_API_KEY=".count))
      }
    }
    if !mapsKey.isEmpty && !mapsKey.hasPrefix("$(") { GMSServices.provideAPIKey(mapsKey) }
    if let controller = window?.rootViewController as? FlutterViewController {
      FlutterMethodChannel(name: "stopiq/notifications", binaryMessenger: controller.binaryMessenger).setMethodCallHandler { call, result in
        if call.method == "clearBadge" {
          application.applicationIconBadgeNumber = 0
          result(nil)
        } else { result(FlutterMethodNotImplemented) }
      }
    }
    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}

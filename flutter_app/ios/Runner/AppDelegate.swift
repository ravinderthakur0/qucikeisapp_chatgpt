import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "online.quickies/platform",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { call, reply in
      guard call.method == "legacySnapshot" else {
        reply(FlutterMethodNotImplemented)
        return
      }
      let defaults = UserDefaults.standard
      let keys = ["quickies_region", "quickies_dark_theme", "quickies_daily_disabled", "quickies_audio_favourites"]
      let preferences = Dictionary(uniqueKeysWithValues: keys.compactMap { key in
        defaults.object(forKey: key).map { (key, $0) }
      })
      let bookmarks = defaults.data(forKey: "quickies_bookmarks")
        .flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [[String: Any]] ?? []
      if preferences.isEmpty && bookmarks.isEmpty { reply(nil) }
      else { reply(["preferences": preferences, "bookmarks": bookmarks]) }
    }
  }
}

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
    // For lib/ui/feedback/phone.dart.
    FlutterMethodChannel(
      name: "logbook/feedback",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setMethodCallHandler { call, result in
      switch call.method {
      case "openEmail":
        guard let text = call.arguments as? String, let email = URL(string: text) else {
          result(false)
          return
        }
        UIApplication.shared.open(email) { opened in result(opened) }
      case "device":
        // A model's own code, such as "iPhone17,2". UIDevice only says "iPhone".
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: &system.machine) {
          String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
        result(["Device": "Apple \(model)", "iOS": UIDevice.current.systemVersion])
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

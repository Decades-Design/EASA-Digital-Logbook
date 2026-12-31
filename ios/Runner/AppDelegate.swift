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
    // For lib/ui/settings/open_email.dart.
    FlutterMethodChannel(
      name: "logbook/email",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setMethodCallHandler { call, result in
      guard call.method == "open", let text = call.arguments as? String,
        let email = URL(string: text)
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      UIApplication.shared.open(email) { opened in result(opened) }
    }
  }
}

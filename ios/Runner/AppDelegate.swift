import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "hayluz/native_share",
        binaryMessenger: controller.binaryMessenger
      )
      channel.setMethodCallHandler { call, result in
        guard call.method == "openWhatsApp",
              let args = call.arguments as? [String: Any],
              let text = args["text"] as? String else {
          result(FlutterMethodNotImplemented)
          return
        }
        let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let whatsappURL = URL(string: "whatsapp://send?text=\(encoded)")
        let webURL = URL(string: "https://wa.me/?text=\(encoded)")
        if let whatsappURL, UIApplication.shared.canOpenURL(whatsappURL) {
          UIApplication.shared.open(whatsappURL)
          result(true)
          return
        }
        if let webURL {
          UIApplication.shared.open(webURL)
          result(true)
          return
        }
        result(false)
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}

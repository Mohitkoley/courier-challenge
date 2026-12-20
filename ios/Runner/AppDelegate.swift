import Flutter
import UIKit

final class CourierStore {
  private var directory: URL

  init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Courier", isDirectory: true)) {
    self.directory = directory
  }

  private var file: URL { directory.appendingPathComponent("courier.json") }

  func read() throws -> String? {
    do {
      return try String(contentsOf: file, encoding: .utf8)
    } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
      return nil
    }
  }

  func write(_ value: String) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
    var resources = URLResourceValues()
    resources.isExcludedFromBackup = true
    try directory.setResourceValues(resources)
    try Data(value.utf8).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let store = CourierStore()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(name: "app.kerbwise.courier/device", binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [store] call, result in
      do {
        switch call.method {
        case "read":
          result(try store.read())
        case "write":
          guard let value = call.arguments as? String else {
            result(FlutterError(code: "device_error", message: "Invalid storage data.", details: nil))
            return
          }
          try store.write(value)
          result(nil)
        case "dial":
          guard let number = call.arguments as? String else {
            result(FlutterError(code: "device_error", message: "Invalid phone number.", details: nil))
            return
          }
          let normalized = number.filter { !" -()".contains($0) }
          guard normalized.range(of: #"^\+?[0-9]+$"#, options: .regularExpression) != nil,
                let url = URL(string: "tel:\(normalized)") else {
            result(FlutterError(code: "device_error", message: "Invalid phone number.", details: nil))
            return
          }
          UIApplication.shared.open(url, options: [:]) { opened in
            result(opened ? nil : FlutterError(code: "device_error", message: "Could not open the phone app.", details: nil))
          }
        default:
          result(FlutterMethodNotImplemented)
        }
      } catch {
        result(FlutterError(code: "device_error", message: "Device storage unavailable.", details: nil))
      }
    }
  }
}

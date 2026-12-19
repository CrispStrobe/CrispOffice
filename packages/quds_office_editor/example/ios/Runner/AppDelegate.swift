import Flutter
import LocalAuthentication
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var fontCatalog: FlutterMethodChannel?
  private var exchangePolicy: FlutterMethodChannel?
  private static let iosAutoLockVerifiedKey = "crispoffice.exchange.iosAutoLockVerifiedMaxSeconds"

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    let channel = FlutterMethodChannel(
      name: "crispoffice/font-catalog",
      binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "availableFamilies":
        result(UIFont.familyNames)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    fontCatalog = channel

    let policy = FlutterMethodChannel(
      name: "crispoffice/exchange-policy",
      binaryMessenger: messenger)
    policy.setMethodCallHandler { [weak self] call, result in
      guard let seconds = call.arguments as? Int, seconds > 0, seconds < 9999 else {
        result(FlutterError(code: "invalid_timeout", message: nil, details: nil))
        return
      }
      switch call.method {
      case "checkInactivityLock":
        result(Self.iosInactivityLockCompliant(maxSeconds: seconds))
      case "applyInactivityLock":
        DispatchQueue.main.async {
          self?.applyIosInactivityLock(maxSeconds: seconds, result: result)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    exchangePolicy = policy
  }

  private static func iosPasscodeEnabled() -> Bool {
    let context = LAContext()
    var error: NSError?
    return context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
  }

  /// Verifies that an iOS passcode/biometric lock is configured and the user
  /// explicitly confirmed Auto-Lock within [maxSeconds] (iOS does not expose
  /// the Settings -> Auto-Lock timer to third-party apps).
  private static func iosInactivityLockCompliant(maxSeconds: Int) -> Bool {
    guard iosPasscodeEnabled() else { return false }
    let verifiedMax = UserDefaults.standard.integer(forKey: iosAutoLockVerifiedKey)
    return verifiedMax > 0 && verifiedMax <= maxSeconds
  }

  private func applyIosInactivityLock(maxSeconds: Int, result: @escaping FlutterResult) {
    if Self.iosInactivityLockCompliant(maxSeconds: maxSeconds) {
      result(true)
      return
    }
    if !Self.iosPasscodeEnabled() {
      openIosSettings()
      result(false)
      return
    }
    guard let presenter = topViewController() else {
      openIosSettings()
      result(false)
      return
    }
    let limitText: String
    if maxSeconds % 60 == 0 {
      let minutes = max(1, maxSeconds / 60)
      limitText = minutes == 1 ? "1 minute" : "\(minutes) minutes"
    } else {
      limitText = "\(maxSeconds) seconds"
    }
    let alert = UIAlertController(
      title: "Confirm Auto-Lock",
      message:
        "Exchange requires this device to lock after at most \(limitText) of inactivity. "
        + "iOS does not allow apps to read your Auto-Lock timer automatically. "
        + "Ensure Settings → Display & Brightness → Auto-Lock is set to \(limitText) or less (not Never).",
      preferredStyle: .alert)
    alert.addAction(
      UIAlertAction(title: "Confirm Auto-Lock", style: .default) { _ in
        guard Self.iosPasscodeEnabled() else {
          result(false)
          return
        }
        UserDefaults.standard.set(maxSeconds, forKey: Self.iosAutoLockVerifiedKey)
        result(true)
      })
    alert.addAction(
      UIAlertAction(title: "Open Settings", style: .default) { [weak self] _ in
        self?.openIosSettings()
        result(false)
      })
    alert.addAction(
      UIAlertAction(title: "Cancel", style: .cancel) { _ in
        result(false)
      })
    presenter.present(alert, animated: true)
  }

  private func openIosSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) {
      UIApplication.shared.open(url)
    }
  }

  private func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let keyWindow =
      scenes
      .filter { $0.activationState == .foregroundActive }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
      ?? scenes.flatMap { $0.windows }.first { $0.isKeyWindow }
    var current = keyWindow?.rootViewController
    while let presented = current?.presentedViewController {
      current = presented
    }
    return current
  }
}

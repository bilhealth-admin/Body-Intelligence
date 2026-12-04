import Flutter
import LocalAuthentication
import UIKit

final class BILAppLockBridge: NSObject, FlutterPlugin {
  private static let previewPreference = "bil.appLock.recentsHidden.v1"
  private var hidePreview = UserDefaults.standard.object(forKey: BILAppLockBridge.previewPreference) as? Bool ?? true
  private var observers: [NSObjectProtocol] = []
  private var covers: [ObjectIdentifier: UIView] = [:]
  private var authentication: LAContext?
  private var pendingResult: FlutterResult?
  private var authenticationDeadline: DispatchWorkItem?

  override init() {
    super.init()
    let center = NotificationCenter.default
    observers = [
      center.addObserver(forName: UIScene.willDeactivateNotification, object: nil, queue: .main) { [weak self] note in
        if let scene = note.object as? UIWindowScene { self?.hideWindows(in: scene) }
      },
      center.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) { [weak self] note in
        if let scene = note.object as? UIWindowScene { self?.removeCovers(in: scene) }
      },
      center.addObserver(forName: UIScene.didDisconnectNotification, object: nil, queue: .main) { [weak self] note in
        if let scene = note.object as? UIWindowScene { self?.removeCovers(in: scene) }
      },
      center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
        self?.cancelAuthentication()
      },
    ]
  }

  deinit {
    observers.forEach { NotificationCenter.default.removeObserver($0) }
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "bil/app_lock", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(BILAppLockBridge(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "available":
      result(LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil))
    case "credentialUsesSeparateActivity": result(false)
    case "authenticate":
      authenticate(call.arguments as? [String: Any], result: result)
    case "setRecentsPrivacy":
      guard let hidden = call.arguments as? Bool else {
        result(FlutterError(code: "invalid_privacy_choice", message: nil, details: nil)); return
      }
      hidePreview = hidden
      UserDefaults.standard.set(hidden, forKey: Self.previewPreference)
      if !hidden { removeAllCovers() }
      result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func authenticate(_ args: [String: Any]?, result: @escaping FlutterResult) {
    let context = LAContext()
    guard authentication == nil, UIApplication.shared.applicationState == .active,
          context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
      result(false); return
    }
    let reason = (args?["reason"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    context.touchIDAuthenticationAllowableReuseDuration = 0
    if let label = args?["credentialLabel"] as? String, !label.isEmpty {
      context.localizedFallbackTitle = label
    }
    authentication = context
    pendingResult = result
    let deadline = DispatchWorkItem { [weak self, weak context] in
      guard let self, let context, self.authentication === context else { return }
      self.cancelAuthentication()
    }
    authenticationDeadline = deadline
    DispatchQueue.main.asyncAfter(deadline: .now() + 100, execute: deadline)
    let prompt = reason.flatMap { $0.isEmpty ? nil : $0 } ?? "BIL"
    context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: prompt) { [weak self, weak context] ok, _ in
      DispatchQueue.main.async {
        guard let self, let context, self.authentication === context else { return }
        self.authenticationDeadline?.cancel()
        self.authenticationDeadline = nil
        let callback = self.pendingResult
        self.pendingResult = nil
        self.authentication = nil
        callback?(ok && UIApplication.shared.applicationState != .background)
      }
    }
  }

  private func cancelAuthentication() {
    authenticationDeadline?.cancel()
    authenticationDeadline = nil
    let context = authentication
    let callback = pendingResult
    authentication = nil
    pendingResult = nil
    context?.invalidate()
    callback?(false)
  }

  private func hideWindows(in scene: UIWindowScene) {
    guard hidePreview else { return }
    for window in scene.windows where !window.isHidden && window.windowLevel == .normal {
      let id = ObjectIdentifier(window)
      guard covers[id] == nil else { continue }
      let cover = UIView(frame: window.bounds)
      cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      cover.backgroundColor = .systemBackground
      cover.isUserInteractionEnabled = false
      cover.accessibilityElementsHidden = true
      window.addSubview(cover)
      covers[id] = cover
    }
  }

  private func removeCovers(in scene: UIWindowScene) {
    for window in scene.windows { covers.removeValue(forKey: ObjectIdentifier(window))?.removeFromSuperview() }
  }

  private func removeAllCovers() {
    covers.values.forEach { $0.removeFromSuperview() }
    covers.removeAll()
  }

  func detachFromEngine(for registrar: FlutterPluginRegistrar) {
    cancelAuthentication()
    removeAllCovers()
  }
}

import Flutter
import AppTrackingTransparency
import ContactsUI
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, CNContactPickerDelegate {
  private var communityTranslationBridge: BILCommunityTranslationBridge?
  private var speechBridge: BILSpeechBridge?
  private var textToSpeechBridge: BILTextToSpeechBridge?
  private var micSoundBridge: BILMicSoundBridge?
  private var appleSignInLifecycleBridge: BILAppleSignInLifecycleBridge?
  private var appAttestBridge: BILAppAttestBridge?
  private var storeSubscriptionBlockerRecoveryBridge: BILStoreSubscriptionBlockerRecoveryBridge?
  private var facebookOAuthBridge: BILFacebookOAuthBridge?
  private var healthStoragePrivacyChannel: FlutterMethodChannel?
  private var adPrivacyStatusChannel: FlutterMethodChannel?
  private var adTrackingRequestInProgress = false
  private var pushResult: FlutterResult?
  private var pushToken: String?
  private var pushChannel: FlutterMethodChannel?
  private struct RemotePushTap: Equatable {
    let deepLink: String?
    let outboxId: String?

    var channelPayload: [String: String] {
      var payload: [String: String] = [:]
      payload["deepLink"] = deepLink
      payload["outboxId"] = outboxId
      return payload
    }
  }

  private var pendingRemotePushDeepLinks: [RemotePushTap] = []
  private var remotePushDeliveryInFlight = false
  private var contactPickerResult: FlutterResult?
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Reapply to existing/restored files before Flutter can open health data.
    // Dart verifies again and blocks file access if protection cannot be set.
    do { try BILHealthStoragePrivacy.protect() } catch { }
    BILWearableDiaryPhoneSession.shared.start()
    // FlutterAppDelegate forwards local-notification callbacks to registered
    // plugins. Making it the UNUserNotificationCenter delegate also gives BIL
    // one lifecycle-safe seam for remote APNs presentation and tap routing.
    UNUserNotificationCenter.current().delegate = self
    if let userInfo = launchOptions?[.remoteNotification] as? [AnyHashable: Any],
       let payload = remotePushTap(from: userInfo) {
      enqueueRemotePushDeepLink(payload)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    // Read authorization separately from presenting Apple’s system prompt.
    let adPrivacyRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "BILAdPrivacyStatus")!
    let adPrivacyChannel = FlutterMethodChannel(name: "bil/ads_privacy", binaryMessenger: adPrivacyRegistrar.messenger())
    adPrivacyStatusChannel = adPrivacyChannel
    adPrivacyChannel.setMethodCallHandler { [weak self] call, result in
      if call.method == "adMobQaIdentity" {
        result([
          "packageName": Bundle.main.bundleIdentifier,
          "appId": Bundle.main.object(forInfoDictionaryKey: "GADApplicationIdentifier") as? String,
        ].compactMapValues { $0 })
        return
      }
      switch call.method {
      case "iosAdPrivacyStatus":
        result(["trackingAuthorizationStatus": Self.adTrackingAuthorizationStatus()])
      case "requestIosAdTrackingAuthorization":
        guard let self else {
          result(["trackingAuthorizationStatus": "unsupported"])
          return
        }
        self.requestAdTrackingAuthorization(result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let privacyRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "BILHealthStoragePrivacy")!
    let privacyChannel = FlutterMethodChannel(name: "bil/health_storage_privacy", binaryMessenger: privacyRegistrar.messenger())
    healthStoragePrivacyChannel = privacyChannel
    privacyChannel.setMethodCallHandler { call, result in
      guard call.method == "protectHealthStorage" else {
        result(FlutterMethodNotImplemented); return
      }
      do {
        try BILHealthStoragePrivacy.protect()
        result(["scopeVersion": 1, "applicationSupportExcluded": true,
                "documentsExcluded": true, "preferencesExcluded": true])
      } catch {
        result(FlutterError(code: "health_backup_exclusion_failed",
                           message: "Health storage privacy could not be verified.", details: nil))
      }
    }
    BILGlobalHealthBridge.register(with: engineBridge.pluginRegistry.registrar(forPlugin: "BILGlobalHealthBridge")!)
    BILFitnessBleBridge.register(with: engineBridge.pluginRegistry.registrar(forPlugin: "BILFitnessBleBridge")!)
    BILSystemCryptoBridge.register(with: engineBridge.pluginRegistry.registrar(forPlugin: "BILSystemCryptoBridge")!)
    BILSettingsSymbolsBridge.register(with: engineBridge.pluginRegistry.registrar(forPlugin: "BILSettingsSymbolsBridge")!)
    BILTodayWidgetBridge.register(with: engineBridge.pluginRegistry.registrar(forPlugin: "BILTodayWidgetBridge")!)
    BILWearableDiaryBridge.register(with: engineBridge.pluginRegistry.registrar(forPlugin: "BILWearableDiaryBridge")!)
    BILAppLockBridge.register(with: engineBridge.pluginRegistry.registrar(forPlugin: "BILAppLockBridge")!)
    let markdownRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "BILCoachMarkdown")!
    markdownRegistrar.register(BILCoachMarkdownFactory(registrar: markdownRegistrar),
                               withId: "bil/coach_markdown")
    let appleLifecycleRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "BILAppleSignInLifecycleBridge")!
    appleSignInLifecycleBridge = BILAppleSignInLifecycleBridge(messenger: appleLifecycleRegistrar.messenger())
    let appAttestRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "BILAppAttestBridge")!
    appAttestBridge = BILAppAttestBridge(messenger: appAttestRegistrar.messenger())
    let storeRecoveryRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "BILStoreSubscriptionBlockerRecoveryBridge")!
    storeSubscriptionBlockerRecoveryBridge = BILStoreSubscriptionBlockerRecoveryBridge(messenger: storeRecoveryRegistrar.messenger())
    let facebookRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "BILFacebookOAuthBridge")!
    facebookOAuthBridge = BILFacebookOAuthBridge(messenger: facebookRegistrar.messenger())
    let speechRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "BILSpeechBridge")!
    speechBridge = BILSpeechBridge(messenger: speechRegistrar.messenger())
    communityTranslationBridge = BILCommunityTranslationBridge(messenger: speechRegistrar.messenger())
    textToSpeechBridge = BILTextToSpeechBridge(messenger: speechRegistrar.messenger())
    micSoundBridge = BILMicSoundBridge(messenger: speechRegistrar.messenger())
    let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "BILPushBridge")!
    let channel = FlutterMethodChannel(name: "bil/push", binaryMessenger: registrar.messenger())
    pushChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(FlutterError(code: "push_unavailable", message: nil, details: nil)); return }
      switch call.method {
      case "providerStatus":
        UNUserNotificationCenter.current().getNotificationSettings { settings in
          let permissionGranted =
            settings.authorizationStatus == .authorized ||
            settings.authorizationStatus == .provisional ||
            settings.authorizationStatus == .ephemeral
          DispatchQueue.main.async {
            result([
              "configured": true,
              "tokenRegistration": true,
              "remoteTapRouting": true,
              "permissionGranted": permissionGranted,
              "provider": "apns",
            ])
          }
        }
      case "existingPermissionToken":
        UNUserNotificationCenter.current().getNotificationSettings { settings in
          let permissionGranted =
            settings.authorizationStatus == .authorized ||
            settings.authorizationStatus == .provisional ||
            settings.authorizationStatus == .ephemeral
          DispatchQueue.main.async {
            guard permissionGranted else {
              result(nil)
              return
            }
            if let token = self.pushToken {
              result(token)
              return
            }
            guard self.pushResult == nil else {
              result(nil)
              return
            }
            self.pushResult = result
            UIApplication.shared.registerForRemoteNotifications()
          }
        }
      case "setBadgeCount":
        guard let count = call.arguments as? Int, count >= 0 else {
          result(FlutterError(code: "invalid_badge_count", message: nil, details: nil)); return
        }
        if #available(iOS 16.0, *) {
          UNUserNotificationCenter.current().setBadgeCount(count) { error in
            DispatchQueue.main.async {
              if let error {
                result(FlutterError(code: "badge_update_failed", message: error.localizedDescription, details: nil))
              } else { result(nil) }
            }
          }
        } else {
          DispatchQueue.main.async {
            UIApplication.shared.applicationIconBadgeNumber = count
            result(nil)
          }
        }
      case "requestToken":
        if let token = self.pushToken { result(token); return }
        guard self.pushResult == nil else {
          result(FlutterError(code: "push_request_in_progress", message: nil, details: nil)); return
        }
        self.pushResult = result
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, error in
          if let error {
            self.finishPush(FlutterError(
              code: "push_permission_failed",
              message: error.localizedDescription,
              details: nil
            ))
            return
          }
          guard granted else { self.finishPush(FlutterError(code: "push_permission_denied", message: nil, details: nil)); return }
          DispatchQueue.main.async { UIApplication.shared.registerForRemoteNotifications() }
        }
      case "deleteToken":
        self.pushToken = nil
        DispatchQueue.main.async {
          UIApplication.shared.unregisterForRemoteNotifications()
        }
        result(nil)
      case "takeInitialPayload":
        let payloads = self.pendingRemotePushDeepLinks.map { $0.channelPayload }
        self.pendingRemotePushDeepLinks.removeAll(keepingCapacity: true)
        result(payloads)
      default: result(FlutterMethodNotImplemented)
      }
    }
    FlutterMethodChannel(name: "bil/contact_picker", binaryMessenger: registrar.messenger()).setMethodCallHandler { [weak self] call, result in
      guard let self else { result(FlutterError(code: "contact_picker_unavailable", message: nil, details: nil)); return }
      guard call.method == "pick" else { result(FlutterMethodNotImplemented); return }
      guard self.contactPickerResult == nil else {
        result(FlutterError(code: "contact_picker_in_progress", message: nil, details: nil)); return
      }
      self.contactPickerResult = result
      let picker = CNContactPickerViewController()
      picker.delegate = self
      picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
      DispatchQueue.main.async {
        guard let presenter = self.activePresenter() else {
          self.finishContactPicker(FlutterError(
            code: "contact_picker_unavailable",
            message: "No active iOS scene is available to present the contact picker.",
            details: nil
          ))
          return
        }
        presenter.present(picker, animated: true)
      }
    }
  }

  func contactPicker(_ picker: CNContactPickerViewController, didSelect contactProperty: CNContactProperty) {
    let contact = contactProperty.contact
    let name = CNContactFormatter.string(from: contact, style: .fullName) ?? ""
    let phone = (contactProperty.value as? CNPhoneNumber)?.stringValue ?? ""
    finishContactPicker(["name": name, "phone": phone])
  }

  private static func adTrackingAuthorizationStatus() -> String {
    guard #available(iOS 14.0, *) else { return "unsupported" }
    switch ATTrackingManager.trackingAuthorizationStatus {
    case .notDetermined: return "notDetermined"
    case .authorized: return "authorized"
    case .denied: return "denied"
    case .restricted: return "restricted"
    @unknown default: return "unknown"
    }
  }

  private func requestAdTrackingAuthorization(_ result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      let current = Self.adTrackingAuthorizationStatus()
      guard #available(iOS 14.0, *),
            current == "notDetermined",
            UIApplication.shared.applicationState == .active,
            !self.adTrackingRequestInProgress else {
        result(["trackingAuthorizationStatus": current])
        return
      }
      self.adTrackingRequestInProgress = true
      ATTrackingManager.requestTrackingAuthorization { _ in
        DispatchQueue.main.async {
          self.adTrackingRequestInProgress = false
          result(["trackingAuthorizationStatus": Self.adTrackingAuthorizationStatus()])
        }
      }
    }
  }

  func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
    let name = CNContactFormatter.string(from: contact, style: .fullName) ?? ""
    let phone = contact.phoneNumbers.first?.value.stringValue ?? ""
    finishContactPicker(["name": name, "phone": phone])
  }

  func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
    finishContactPicker(nil)
  }

  /// Returns the visible controller for the foreground scene. Once an app
  /// adopts UIScene, AppDelegate.window is allowed to be nil, so presenting
  /// from that legacy property can silently leave the Flutter Future pending.
  private func activePresenter() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .sorted { lhs, rhs in
        lhs.activationState == .foregroundActive && rhs.activationState != .foregroundActive
      }

    for scene in scenes {
      let window = scene.windows.first(where: { $0.isKeyWindow })
        ?? scene.windows.first(where: { !$0.isHidden && $0.alpha > 0 })
      if let root = window?.rootViewController {
        return visibleViewController(from: root)
      }
    }
    return nil
  }

  private func visibleViewController(from controller: UIViewController) -> UIViewController {
    if let presented = controller.presentedViewController {
      return visibleViewController(from: presented)
    }
    if let navigation = controller as? UINavigationController,
       let visible = navigation.visibleViewController {
      return visibleViewController(from: visible)
    }
    if let tabs = controller as? UITabBarController,
       let selected = tabs.selectedViewController {
      return visibleViewController(from: selected)
    }
    return controller
  }

  private func finishContactPicker(_ value: Any?) {
    contactPickerResult?(value)
    contactPickerResult = nil
  }

  private func finishPush(_ value: Any?) {
    DispatchQueue.main.async { self.pushResult?(value); self.pushResult = nil }
  }

  override func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    let token = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()
    pushToken = token
    finishPush(token)
  }

  override func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
    finishPush(FlutterError(code: "apns_registration_failed", message: error.localizedDescription, details: nil))
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    guard notification.request.trigger is UNPushNotificationTrigger else {
      super.userNotificationCenter(
        center,
        willPresent: notification,
        withCompletionHandler: completionHandler
      )
      return
    }

    // A remote notification received while BIL is visible must remain visible
    // to the user. The system still applies the user's notification settings.
    completionHandler([.banner, .list, .sound, .badge])
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    guard response.notification.request.trigger is UNPushNotificationTrigger else {
      super.userNotificationCenter(
        center,
        didReceive: response,
        withCompletionHandler: completionHandler
      )
      return
    }

    if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
       let payload = remotePushTap(
         from: response.notification.request.content.userInfo
       ) {
      deliverRemotePushTap(payload)
    }
    completionHandler()
  }

  private func remotePushTap(from userInfo: [AnyHashable: Any]) -> RemotePushTap? {
    let nested = userInfo["data"] as? [String: Any]
    let direct = userInfo["deep_link"] as? String
    let hint = (direct ?? (nested?["deep_link"] as? String))?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    var deepLink: String?
    if let hint, !hint.isEmpty, hint.utf8.count <= 512,
       URL(string: hint)?.scheme?.lowercased() == "bil" {
      deepLink = hint
    }
    let directId = userInfo["outbox_id"]
    let nestedId = nested?["outbox_id"]
    var outboxId: String?
    if directId != nil || nestedId != nil {
      // An invalid/conflicting new ID must not look like an absent legacy ID.
      outboxId = ""
      if let value = (directId ?? nestedId) as? String, value.utf8.count <= 64,
         directId == nil || nestedId == nil || (directId as? String) == (nestedId as? String) {
        outboxId = value
      }
    }
    guard deepLink != nil || outboxId != nil else { return nil }
    return RemotePushTap(deepLink: deepLink, outboxId: outboxId)
  }

  private func deliverRemotePushTap(_ payload: RemotePushTap) {
    enqueueRemotePushDeepLink(payload)
    deliverNextRemotePushTap()
  }

  private func enqueueRemotePushDeepLink(_ payload: RemotePushTap) {
    guard !pendingRemotePushDeepLinks.contains(payload),
          pendingRemotePushDeepLinks.count < 32 else { return }
    pendingRemotePushDeepLinks.append(payload)
  }

  private func deliverNextRemotePushTap() {
    guard !remotePushDeliveryInFlight,
          let payload = pendingRemotePushDeepLinks.first,
          let channel = pushChannel else { return }
    remotePushDeliveryInFlight = true
    channel.invokeMethod("notificationTap", arguments: payload.channelPayload) { [weak self] result in
      guard let self else { return }
      self.remotePushDeliveryInFlight = false
      if result as? Bool == true, self.pendingRemotePushDeepLinks.first == payload {
        self.pendingRemotePushDeepLinks.removeFirst()
        self.deliverNextRemotePushTap()
      }
    }
  }
}

// Only fixed locations inside this application's sandbox are accepted; Dart
// cannot supply an arbitrary path. Excluding each parent covers SQLite sidecars,
// recovery snapshots, private images and app-domain preference files.
private enum BILHealthStoragePrivacy {
  static func protect() throws {
    let manager = FileManager.default
    var locations = [
      try manager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true),
      try manager.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    ]
    let library = try manager.url(for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    locations.append(library.appendingPathComponent("Preferences", isDirectory: true))
    for var location in locations {
      try manager.createDirectory(at: location, withIntermediateDirectories: true)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try location.setResourceValues(values)
      guard try location.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true else {
        throw NSError(domain: "BILHealthStoragePrivacy", code: 1)
      }
    }
  }
}

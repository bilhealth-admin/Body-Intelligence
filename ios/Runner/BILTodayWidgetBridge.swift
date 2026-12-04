import Flutter
import UIKit
import WidgetKit

enum BILTodayWidgetBridge {
    private static var pendingClear = false
    private static var unlockObserver: NSObjectProtocol?

    static func register(with registrar: FlutterPluginRegistrar) {
        if unlockObserver == nil {
            unlockObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.protectedDataDidBecomeAvailableNotification,
                object: nil,
                queue: .main
            ) { _ in
                if BILTodayWidgetBridge.pendingClear {
                    _ = BILTodayWidgetBridge.clearToday()
                }
            }
        }
        let channel = FlutterMethodChannel(name: "bil/today_widget", binaryMessenger: registrar.messenger())
        channel.setMethodCallHandler { call, result in
            do {
                switch call.method {
                case "publishToday":
                    guard UIApplication.shared.isProtectedDataAvailable,
                          !pendingClear || clearToday() else {
                        result(false)
                        return
                    }
                    let accepted = try BILTodayWidgetStore.publish(call.arguments)
                    WidgetCenter.shared.reloadTimelines(ofKind: BILTodayWidgetStore.kind)
                    result(accepted)
                case "clearToday":
                    result(clearToday())
                case "setLocale":
                    // A locale write never touches the health snapshot or its consent.
                    do {
                        guard let changed = try BILTodayWidgetStore.setLocale(call.arguments) else {
                            result(false)
                            return
                        }
                        if changed {
                            WidgetCenter.shared.reloadTimelines(ofKind: BILTodayWidgetStore.kind)
                        }
                        result(true)
                    } catch {
                        result(false)
                    }
                default:
                    result(FlutterMethodNotImplemented)
                }
            } catch {
                _ = clearToday()
                result(false)
            }
        }
    }

    private static func clearToday() -> Bool {
        guard UIApplication.shared.isProtectedDataAvailable else {
            pendingClear = true
            return false
        }
        let cleared = (try? BILTodayWidgetStore.clear()) == true
        pendingClear = !cleared
        WidgetCenter.shared.reloadTimelines(ofKind: BILTodayWidgetStore.kind)
        return cleared
    }
}

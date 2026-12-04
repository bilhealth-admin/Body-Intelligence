import Flutter
import WatchConnectivity

final class BILWearableDiaryBridge: NSObject, FlutterPlugin {
  private let transport = BILWearableDiaryPhoneSession.shared
  private let channel: FlutterMethodChannel

  private init(channel: FlutterMethodChannel) {
    self.channel = channel
    super.init()
    transport.requestsChanged = { [weak self] in self?.channel.invokeMethod("requestsChanged", arguments: nil) }
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "bil/wearable_diary", binaryMessenger: registrar.messenger())
    let bridge = BILWearableDiaryBridge(channel: channel)
    registrar.addMethodCallDelegate(bridge, channel: channel)
    bridge.transport.start()
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    do {
      switch call.method {
      case "available": result(WCSession.isSupported())
      case "drain": result(try transport.drain())
      case "reply":
        guard let args = call.arguments as? [String: Any], let peer = args["peer"] as? String,
              let body = args["body"] as? String else { result(false); return }
        transport.reply(peer: peer, body: body) { result($0) }
      case "acknowledge":
        guard let args = call.arguments as? [String: Any], let peer = args["peer"] as? String,
              let id = args["id"] as? String else { result(false); return }
        result(try transport.acknowledge(peer: peer, id: id))
      default: result(FlutterMethodNotImplemented)
      }
    } catch {
      result(FlutterError(code: "wearable_transport_storage", message: "Watch transport is temporarily unavailable.", details: nil))
    }
  }
}

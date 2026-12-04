import Foundation
import UIKit
import WatchConnectivity

// WCSession identifies the paired companion. JSON watchId is never trusted as
// native peer identity. Flutter alone authorizes and commits diary operations.
final class BILWearableDiaryPhoneSession: NSObject, WCSessionDelegate {
  static let shared = BILWearableDiaryPhoneSession()
  private let session: WCSession? = WCSession.isSupported() ? .default : nil
  private var store: BILWearableDiaryStore<BILWearableDiaryPhoneMailbox>?
  private var mailbox: BILWearableDiaryPhoneMailbox?
  private var watchDirectory: URL?
  private var observers: [NSObjectProtocol] = []
  private var immediate: [UUID: (Bool) -> Void] = [:]
  var requestsChanged: (() -> Void)?

  func start() {
    dispatchPrecondition(condition: .onQueue(.main))
    session?.delegate = self
    if session?.activationState == .notActivated { session?.activate() }
    if observers.isEmpty {
      for name in [UIApplication.willResignActiveNotification, UIApplication.protectedDataWillBecomeUnavailableNotification] {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
          guard let self else { return }
          for finish in Array(self.immediate.values) { finish(false) }
          self.requestsChanged?()
        })
      }
      for name in [UIApplication.didBecomeActiveNotification, UIApplication.protectedDataDidBecomeAvailableNotification] {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
          self?.requestsChanged?()
        })
      }
    }
  }

  private func bindActiveWatch() throws -> Bool {
    guard let session, session.activationState == .activated, session.isPaired,
          session.isWatchAppInstalled, let directory = session.watchDirectoryURL else { return false }
    if directory == watchDirectory, store != nil, mailbox != nil { return true }
    let nextStore = try BILWearableDiaryStore<BILWearableDiaryPhoneMailbox>(
      directory: directory.appendingPathComponent("BILWearableDiary", isDirectory: true), name: "mailbox-v1.json")
    let state = try nextStore.load(or: BILWearableDiaryPhoneMailbox(peer: UUID().uuidString.lowercased()))
    guard BILWearableDiaryWire.uuid(state.peer), state.inbox.count <= BILWearableDiaryWire.maximumPending,
          state.replies.count <= BILWearableDiaryWire.maximumPending else { throw BILWearableDiaryError.storage }
    for envelope in state.inbox {
      let request = try BILWearableDiaryWire.request(envelope.body)
      guard request.id == envelope.id, request.watchId == envelope.watchId else { throw BILWearableDiaryError.storage }
    }
    for envelope in state.replies {
      let response = try BILWearableDiaryWire.response(envelope.body)
      guard response.isDurableReceipt, response.id == envelope.id, response.watchId == envelope.watchId else {
        throw BILWearableDiaryError.storage
      }
    }
    try nextStore.save(state)
    store = nextStore
    mailbox = state
    watchDirectory = directory
    return true
  }

  func drain() throws -> [[String: String]] {
    guard try bindActiveWatch(), let mailbox else { return [] }
    return mailbox.inbox.map { ["peer": mailbox.peer, "body": $0.body] }
  }

  func reply(peer: String, body: String, completion: @escaping (Bool) -> Void) {
    do {
      guard try bindActiveWatch(), var next = mailbox, next.peer == peer, let store else { completion(false); return }
      let response = try BILWearableDiaryWire.response(body)
      guard let source = next.inbox.first(where: { $0.id == response.id && $0.watchId == response.watchId }) else {
        completion(false); return
      }
      if response.nutrition != nil, try BILWearableDiaryWire.request(source.body).nutritionV != 1 {
        completion(false); return
      }
      if response.status == "paired" || response.status == "ready" {
        // A ticket/total is never put in the native durable outbox. The current
        // foreground phone owner must be revalidated by Dart on every retry.
        guard canSendSnapshot(peer: peer), immediate.count < BILWearableDiaryWire.maximumPending,
              let session else { completion(false); return }
        let token = UUID()
        let finish: (Bool) -> Void = { [weak self] accepted in
          guard let self, self.immediate.removeValue(forKey: token) != nil else { return }
          completion(accepted && self.canSendSnapshot(peer: peer))
        }
        immediate[token] = finish
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { finish(false) }
        session.sendMessage([BILWearableDiaryWire.key: body], replyHandler: { reply in
          DispatchQueue.main.async { finish(reply["accepted"] as? Bool == true) }
        }, errorHandler: { _ in DispatchQueue.main.async { finish(false) } })
      } else {
        try next.reply(body) // Only value-free stored/rejected/retry may queue.
        try store.save(next)
        mailbox = next
        flush()
        completion(true)
      }
    } catch { completion(false) }
  }

  private func canSendSnapshot(peer: String) -> Bool {
    guard UIApplication.shared.applicationState == .active, UIApplication.shared.isProtectedDataAvailable,
          let session, session.activationState == .activated, session.isReachable,
          session.isPaired, session.isWatchAppInstalled, session.watchDirectoryURL == watchDirectory,
          mailbox?.peer == peer else { return false }
    return true
  }

  func acknowledge(peer: String, id: String) throws -> Bool {
    guard try bindActiveWatch(), var next = mailbox, next.peer == peer,
          BILWearableDiaryWire.uuid(id), let store else { return false }
    next.acknowledge(id)
    try store.save(next)
    mailbox = next
    return true
  }

  private func receive(_ message: [String: Any], from directory: URL?) -> Bool {
    do {
      // Capture WCSession's source before the main-queue hop. An old Watch's
      // callback must never enter a newly active Watch's mailbox. Unaccepted
      // commands remain in that Watch's local queue until its next retry.
      guard let directory, try bindActiveWatch(), watchDirectory == directory else { return false }
      guard let body = message[BILWearableDiaryWire.key] as? String,
            var next = mailbox, let store else { return false }
      try next.receive(body)
      try store.save(next)
      mailbox = next
      requestsChanged?()
      return true
    } catch { return false } // No raw request/error bytes leave native storage.
  }

  private func flush() {
    guard let session, session.activationState == .activated, session.isPaired,
          session.isWatchAppInstalled, session.watchDirectoryURL == watchDirectory, let mailbox else { return }
    // Outgoing transfers from a previous active Watch cannot target this one.
    for transfer in session.outstandingUserInfoTransfers {
      if let peer = transfer.userInfo["bilWearableDiaryPeer"] as? String, peer != mailbox.peer { transfer.cancel() }
    }
    for response in mailbox.replies {
      if session.outstandingUserInfoTransfers.contains(where: {
        $0.userInfo[BILWearableDiaryWire.key] as? String == response.body
      }) { continue }
      let info: [String: Any] = [BILWearableDiaryWire.key: response.body, "bilWearableDiaryPeer": mailbox.peer]
      session.transferUserInfo(info)
      if session.isReachable { session.sendMessage(info, replyHandler: nil, errorHandler: { _ in }) }
    }
  }

  func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
               error: Error?) {
    DispatchQueue.main.async { [weak self] in
      guard let self, activationState == .activated, error == nil else { return }
      do { if try self.bindActiveWatch() { self.flush(); self.requestsChanged?() } } catch { }
    }
  }

  func sessionDidBecomeInactive(_ session: WCSession) {
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      for finish in Array(self.immediate.values) { finish(false) }
      self.requestsChanged?()
    }
  }

  func sessionDidDeactivate(_ session: WCSession) {
    DispatchQueue.main.async { [weak self] in
      self?.store = nil
      self?.mailbox = nil
      self?.watchDirectory = nil
      if let self { for finish in Array(self.immediate.values) { finish(false) } }
      self?.requestsChanged?()
      session.activate()
    }
  }

  func sessionWatchStateDidChange(_ session: WCSession) {
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      do { if try self.bindActiveWatch() { self.flush() } } catch { }
      self.requestsChanged?()
    }
  }

  func sessionReachabilityDidChange(_ session: WCSession) {
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      if !session.isReachable { for finish in Array(self.immediate.values) { finish(false) } }
      self.requestsChanged?()
    }
  }

  func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
    let source = session.activationState == .activated ? session.watchDirectoryURL : nil
    DispatchQueue.main.async { [weak self] in _ = self?.receive(userInfo, from: source) }
  }

  func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    let source = session.activationState == .activated ? session.watchDirectoryURL : nil
    DispatchQueue.main.async { [weak self] in _ = self?.receive(message, from: source) }
  }

  func session(_ session: WCSession, didReceiveMessage message: [String: Any],
               replyHandler: @escaping ([String: Any]) -> Void) {
    let source = session.activationState == .activated ? session.watchDirectoryURL : nil
    DispatchQueue.main.async { [weak self] in replyHandler(["accepted": self?.receive(message, from: source) ?? false]) }
  }

  func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
    DispatchQueue.main.async { [weak self] in
      guard let self, error == nil, var next = self.mailbox, let store = self.store,
            userInfoTransfer.userInfo["bilWearableDiaryPeer"] as? String == next.peer,
            let body = userInfoTransfer.userInfo[BILWearableDiaryWire.key] as? String else { return }
      next.replies.removeAll { $0.body == body }
      do { try store.save(next); self.mailbox = next } catch { }
    }
  }
}

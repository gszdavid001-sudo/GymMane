import Foundation
import WatchConnectivity

/// Talks to ios/Runner/Bridges/AppleWatchBridge.swift. The system keeps every
/// transfer until the phone is in reach, so workouts can be logged without it.
final class PhoneLink: NSObject, WCSessionDelegate {
  static let shared = PhoneLink()

  func start() {
    guard WCSession.isSupported() else { return }
    WCSession.default.delegate = self
    WCSession.default.activate()
  }

  func send(_ workout: LoggedWorkout) {
    guard WCSession.default.activationState == .activated else { return }
    WCSession.default.transferUserInfo(["key": workout.key, "session": workout.json])
  }

  /// Workouts stay in the store until the phone says it has them. Any that are
  /// no longer on their way are sent again.
  func resend() {
    guard WCSession.default.activationState == .activated else { return }
    let moving = Set(WCSession.default.outstandingUserInfoTransfers.compactMap { $0.userInfo["key"] as? String })
    Task { @MainActor in
      for w in WorkoutStore.shared.waiting where !moving.contains(w.key) { self.send(w) }
    }
  }

  private func take(_ context: [String: Any]) {
    guard let packed = context["plan"] as? Data,
      let data = try? (packed as NSData).decompressed(using: .zlib) as Data
    else { return }
    Task { @MainActor in WorkoutStore.shared.receive(data) }
  }

  func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
    guard state == .activated else { return }
    take(session.receivedApplicationContext)
    resend()
  }

  func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) { take(context) }
}

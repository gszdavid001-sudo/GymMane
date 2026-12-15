import Flutter
import WatchConnectivity

/// The phone's side of the Apple Watch app (ios/GymManeWatch).
///
/// The watch can deliver a workout while Flutter isn't running, so each one is
/// written to a folder first and only removed once the app says it has it.
final class AppleWatchBridge: NSObject, WCSessionDelegate {
  static let shared = AppleWatchBridge()

  private var channel: FlutterMethodChannel?
  private let inbox: URL = {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return base.appendingPathComponent("apple-watch-inbox", isDirectory: true)
  }()

  /// Must run on every launch, also when the system wakes the app for the watch.
  func start() {
    try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
    guard WCSession.isSupported() else { return }
    WCSession.default.delegate = self
    WCSession.default.activate()
  }

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "gymmane/apple_watch", binaryMessenger: messenger)
    shared.channel = channel
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "state":
        result(shared.state)
      case "publish":
        result(shared.publish(call.arguments as? String))
      case "inbox":
        result(shared.waiting().map(\.text))
      case "clear":
        shared.clear(Set(call.arguments as? [String] ?? []))
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private var state: [String: Bool] {
    guard WCSession.isSupported(), WCSession.default.activationState == .activated else {
      return ["paired": false, "installed": false]
    }
    return ["paired": WCSession.default.isPaired, "installed": WCSession.default.isWatchAppInstalled]
  }

  // MARK: To the watch

  private func publish(_ json: String?) -> Bool {
    guard let json, state["installed"] == true else { return false }
    let data = Data(json.utf8)
    if send(data) { return true }
    // Too big for one transfer: go without the list used for quick workouts.
    guard var plan = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
    plan["library"] = nil
    guard let small = try? JSONSerialization.data(withJSONObject: plan) else { return false }
    return send(small)
  }

  private func send(_ data: Data) -> Bool {
    do {
      let packed = try (data as NSData).compressed(using: .zlib) as Data
      try WCSession.default.updateApplicationContext(["plan": packed])
      return true
    } catch {
      NSLog("Apple Watch plan not sent: \(error.localizedDescription)")
      return false
    }
  }

  // MARK: From the watch

  private func waiting() -> [(url: URL, key: String, text: String)] {
    let files = (try? FileManager.default.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil)) ?? []
    return files.filter { $0.pathExtension == "json" }.compactMap { url in
      guard let data = try? Data(contentsOf: url),
        let workout = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
        let key = workout["d"] as? String,
        let text = String(data: data, encoding: .utf8)
      else { return nil }
      return (url, key, text)
    }
  }

  private func clear(_ keys: Set<String>) {
    for w in waiting() where keys.contains(w.key) { try? FileManager.default.removeItem(at: w.url) }
  }

  func session(_ session: WCSession, didReceiveUserInfo info: [String: Any]) {
    guard let data = info["session"] as? Data, let key = info["key"] as? String else { return }
    let name = String(key.map { $0.isLetter || $0.isNumber ? $0 : "-" })
    do {
      try data.write(to: inbox.appendingPathComponent("\(name).json"), options: .atomic)
    } catch {
      NSLog("Apple Watch workout not saved: \(error.localizedDescription)")
      return
    }
    tell("received")
  }

  private func tell(_ event: String) {
    DispatchQueue.main.async { self.channel?.invokeMethod(event, arguments: nil) }
  }

  func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
    tell("changed")
  }

  func sessionWatchStateDidChange(_ session: WCSession) { tell("changed") }

  func sessionDidBecomeInactive(_ session: WCSession) {}

  /// Another watch was paired: start again with it.
  func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}

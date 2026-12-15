import Combine
import Foundation
import UserNotifications
import WatchKit

/// Everything the watch knows, saved on every change so that a workout
/// survives the app being closed.
@MainActor
final class WorkoutStore: NSObject, ObservableObject {
  static let shared = WorkoutStore()

  @Published private(set) var plan: WatchPlan?
  @Published private(set) var workout: ActiveWorkout?
  @Published private(set) var waiting: [LoggedWorkout] = []
  @Published var summary: Summary?

  struct Summary: Identifiable {
    let id = UUID()
    let title: String
    let sets: Int
    let seconds: Int
    let volume: String
  }

  private static let restId = "rest"
  private var restTimer: Timer?
  private var holdTimer: Timer?
  private var canNotify = false
  private let folder: URL

  override init() {
    folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    super.init()
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    plan = read("plan")
    workout = read("workout")
    waiting = read("waiting") ?? []
    UNUserNotificationCenter.current().delegate = self
    armTimers()
  }

  // MARK: Files

  private func url(_ name: String) -> URL { folder.appendingPathComponent("\(name).json") }

  private func read<T: Decodable>(_ name: String) -> T? {
    guard let data = try? Data(contentsOf: url(name)) else { return nil }
    return try? JSONDecoder().decode(T.self, from: data)
  }

  private func write<T: Encodable>(_ value: T?, _ name: String) {
    guard let value else {
      try? FileManager.default.removeItem(at: url(name))
      return
    }
    try? JSONEncoder().encode(value).write(to: url(name), options: .atomic)
  }

  // MARK: Phone

  func receive(_ data: Data) {
    guard let next = try? JSONDecoder().decode(WatchPlan.self, from: data) else { return }
    if let old = plan, old.at > next.at { return }
    plan = next
    write(next, "plan")
    let got = Set(next.got)
    let left = waiting.filter { !got.contains($0.key) }
    if left.count != waiting.count {
      waiting = left
      write(left, "waiting")
    }
  }

  // MARK: Workout

  var unit: String { plan?.unit ?? "kg" }

  func start(_ routine: PlanRoutine) {
    guard !routine.exercises.isEmpty else { return }
    begin(ActiveWorkout(routine: routine, unit: unit, changeRest: plan?.changeRest ?? 0, start: Date()))
  }

  func startQuick(with exercise: PlanExercise) {
    var w = ActiveWorkout(title: "Quick workout", changeRest: plan?.changeRest ?? 0, start: Date())
    w.exercises = [ActiveExercise(exercise, unit: unit)]
    begin(w)
  }

  private func begin(_ w: ActiveWorkout) {
    askToNotify()
    workout = w
    write(w, "workout")
    WKInterfaceDevice.current().play(.start)
  }

  func add(_ exercise: PlanExercise) {
    update { w in
      w.exercises.append(ActiveExercise(exercise, unit: unit))
      w.current = w.exercises.count - 1
      w.clearRest()
    }
  }

  func update(_ change: (inout ActiveWorkout) -> Void) {
    guard var w = workout else { return }
    change(&w)
    guard w != workout else { return }
    let timersMoved = w.restEnd != workout?.restEnd || w.holdStart != workout?.holdStart
    workout = w
    write(w, "workout")
    if timersMoved { armTimers() }
  }

  func logSet() {
    update { $0.logCurrent(now: Date()) }
    WKInterfaceDevice.current().play(.success)
  }

  func startHold() {
    update {
      $0.clearRest()
      $0.holdStart = Date()
    }
    WKInterfaceDevice.current().play(.start)
  }

  /// Stops a timed set early and logs the seconds that were held.
  func stopHold() {
    guard let began = workout?.holdStart else { return }
    let held = max(1, Int(Date().timeIntervalSince(began).rounded()))
    update { $0.edit { $0.sec = min(held, $0.sec ?? held) } }
    logSet()
  }

  func finish() {
    guard let w = workout else { return }
    let end = Date()
    if let logged = w.logged(end: end) {
      waiting.append(logged)
      write(waiting, "waiting")
      PhoneLink.shared.send(logged)
      summary = Summary(
        title: w.title, sets: w.doneSets, seconds: Int(end.timeIntervalSince(w.start)),
        volume: "\(Units.text(Units.shown(w.volume, unit).rounded())) \(unit)")
      WKInterfaceDevice.current().play(.success)
    }
    clear()
  }

  func discard() { clear() }

  private func clear() {
    workout = nil
    write(Optional<ActiveWorkout>.none, "workout")
    armTimers()
  }

  // MARK: Rest

  private func askToNotify() {
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, _ in
      Task { @MainActor in self.canNotify = ok }
    }
  }

  /// A local notification taps the wrist even when the screen is off. The timers
  /// keep the open app moving.
  private func armTimers() {
    restTimer?.invalidate()
    holdTimer?.invalidate()
    let center = UNUserNotificationCenter.current()
    center.removePendingNotificationRequests(withIdentifiers: [Self.restId])

    if let end = workout?.restEnd {
      let left = end.timeIntervalSinceNow
      if left <= 0 {
        workout?.clearRest()
        write(workout, "workout")
      } else {
        let content = UNMutableNotificationContent()
        content.title = "Rest over"
        if let w = workout, w.exercises.indices.contains(w.current) { content.body = w.exercises[w.current].name }
        content.sound = .default
        content.interruptionLevel = .active
        center.add(
          UNNotificationRequest(
            identifier: Self.restId, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(left, 1), repeats: false)))
        restTimer = timer(after: left) { store in
          if !store.canNotify { WKInterfaceDevice.current().play(.notification) }
          store.workout?.clearRest()
          store.write(store.workout, "workout")
        }
      }
    }

    if let w = workout, let began = w.holdStart, w.exercises.indices.contains(w.current),
      let i = w.exercises[w.current].pending
    {
      let seconds = Double(w.exercises[w.current].sets[i].sec ?? 30)
      holdTimer = timer(after: max(0.1, began.addingTimeInterval(seconds).timeIntervalSinceNow)) { store in
        WKInterfaceDevice.current().play(.notification)
        store.update { $0.logCurrent(now: Date()) }
      }
    }
  }

  private func timer(after seconds: TimeInterval, _ run: @escaping @MainActor (WorkoutStore) -> Void) -> Timer {
    let t = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
      Task { @MainActor in
        if let self { run(self) }
      }
    }
    RunLoop.main.add(t, forMode: .common)
    return t
  }

  func skipRest() { update { $0.clearRest() } }

  /// Called when the app comes back: a rest that ended meanwhile is cleared.
  func wake() {
    UNUserNotificationCenter.current().getNotificationSettings { s in
      let ok = s.authorizationStatus == .authorized
      Task { @MainActor in self.canNotify = ok }
    }
    armTimers()
  }

  #if DEBUG
    func demo(_ plan: WatchPlan, workout: ActiveWorkout?, summary: Summary?) {
      self.plan = plan
      self.workout = workout
      self.summary = summary
    }
  #endif
}

extension WorkoutStore: UNUserNotificationCenterDelegate {
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    // The app is on screen: a tap on the wrist is enough, no banner over the next set.
    await MainActor.run { WKInterfaceDevice.current().play(.notification) }
    return []
  }
}

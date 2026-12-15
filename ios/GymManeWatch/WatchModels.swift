import Foundation

// What the phone sends: see lib/services/apple_watch_plan.dart.

struct WatchPlan: Codable, Equatable {
  var at: Double
  var unit: String
  var changeRest: Int
  var days: [String: [String]]
  var routines: [PlanRoutine]
  var library: [PlanExercise]?
  var got: [String]

  enum CodingKeys: String, CodingKey {
    case at, unit, days, routines, library, got
    case changeRest = "cr"
  }

  func routines(on date: Date) -> [PlanRoutine] {
    (days[DayKey.of(date)] ?? []).compactMap { id in routines.first { $0.id == id } }
  }
}

struct PlanRoutine: Codable, Equatable, Identifiable {
  var id: String
  var name: String
  var deload: Bool?
  var exercises: [PlanExercise]

  enum CodingKeys: String, CodingKey {
    case id
    case name = "n"
    case deload = "dl"
    case exercises = "ex"
  }
}

struct PlanExercise: Codable, Equatable, Identifiable {
  var id: String
  var name: String
  var primary: String
  var mode: String?
  var repsOnly: Bool?
  var sided: Bool?
  var unit: String?
  var distance: String?
  var step: Double?
  var rest: Int?
  var linked: Bool?
  var sets: [PlanSet]?

  enum CodingKeys: String, CodingKey {
    case id, unit, distance, step, rest, linked, sets
    case name = "n"
    case primary = "p"
    case mode = "m"
    case repsOnly = "ro"
    case sided = "sd"
  }
}

struct PlanSet: Codable, Equatable {
  var reps: Int
  var weight: Double
  var kind: Int?
  var sec: Int?
  var km: Double?
  var goal: String?

  enum CodingKeys: String, CodingKey {
    case reps = "r"
    case weight = "w"
    case kind = "k"
    case sec = "t"
    case km
    case goal = "g"
  }
}

// The workout in progress on the watch.

struct ActiveSet: Codable, Equatable {
  var reps: Int
  var weight: Double
  var kind = 0
  var sec: Int?
  var km: Double?
  var goal: String?
  var done = false

  var isWarmup: Bool { kind == 1 }
}

struct ActiveExercise: Codable, Equatable {
  var id: String
  var name: String
  var primary: String
  var mode: String
  var repsOnly: Bool
  var sided: Bool
  var unit: String
  var distance: String
  var step: Double
  var rest: Int
  var linked: Bool
  var sets: [ActiveSet]

  var pending: Int? { sets.firstIndex { !$0.done } }
  var doneCount: Int { sets.filter(\.done).count }

  init(_ p: PlanExercise, unit fallback: String) {
    id = p.id
    name = p.name
    primary = p.primary
    mode = p.mode ?? ""
    repsOnly = p.repsOnly ?? false
    sided = p.sided ?? false
    unit = p.unit ?? fallback
    distance = p.distance ?? (fallback == "lb" ? "mi" : "km")
    step = max(p.step ?? (unit == "lb" ? 5 : 2.5), 0.25)
    rest = p.rest ?? 90
    linked = p.linked ?? false
    sets = (p.sets ?? []).map {
      ActiveSet(reps: $0.reps, weight: $0.weight, kind: $0.kind ?? 0, sec: $0.sec, km: $0.km, goal: $0.goal)
    }
    if sets.isEmpty { sets = Self.blank(mode: mode, repsOnly: repsOnly) }
  }

  static func blank(mode: String, repsOnly: Bool) -> [ActiveSet] {
    switch mode {
    case "cardio": return [ActiveSet(reps: 0, weight: 0, sec: 1200, km: 0)]
    case "time": return Array(repeating: ActiveSet(reps: 0, weight: 0, sec: 30), count: 3)
    default: return Array(repeating: ActiveSet(reps: 10, weight: repsOnly ? 0 : 20), count: 3)
    }
  }
}

struct ActiveWorkout: Codable, Equatable {
  var start: Date
  var routineId: String?
  var title: String
  var deload = false
  var changeRest = 0
  var exercises: [ActiveExercise]
  var current = 0
  var restEnd: Date?
  var restTotal = 0
  var holdStart: Date?

  var doneSets: Int { exercises.reduce(0) { $0 + $1.doneCount } }
  var totalSets: Int { exercises.reduce(0) { $0 + $1.sets.count } }
  var allDone: Bool { !exercises.isEmpty && exercises.allSatisfy { $0.pending == nil } }

  init(routine: PlanRoutine, unit: String, changeRest: Int, start: Date) {
    self.start = start
    routineId = routine.id
    title = routine.name
    deload = routine.deload ?? false
    self.changeRest = changeRest
    exercises = routine.exercises.map { ActiveExercise($0, unit: unit) }
  }

  init(title: String, changeRest: Int, start: Date) {
    self.start = start
    self.title = title
    self.changeRest = changeRest
    exercises = []
  }

  /// Exercises joined as a superset with the one at `i`.
  func chain(at i: Int) -> ClosedRange<Int> {
    var lo = i
    var hi = i
    while lo > 0, exercises[lo - 1].linked { lo -= 1 }
    while hi < exercises.count - 1, exercises[hi].linked { hi += 1 }
    return lo...hi
  }

  func nextPending(after i: Int) -> Int? {
    let n = exercises.count
    guard n > 0 else { return nil }
    return (1...n).map { (i + $0) % n }.first { exercises[$0].pending != nil }
  }

  /// Changes a value of the set being done. A new weight also moves on to the
  /// sets still to do that were planned at the same weight.
  mutating func edit(_ change: (inout ActiveSet) -> Void) {
    guard exercises.indices.contains(current), let i = exercises[current].pending else { return }
    let before = exercises[current].sets[i]
    change(&exercises[current].sets[i])
    let after = exercises[current].sets[i]
    guard after.weight != before.weight else { return }
    for j in exercises[current].sets.indices where j > i {
      let s = exercises[current].sets[j]
      if !s.done, s.kind == before.kind, abs(s.weight - before.weight) < 0.001 {
        exercises[current].sets[j].weight = after.weight
      }
    }
  }

  /// Marks the pending set as done, then picks what comes next and how long to rest.
  mutating func logCurrent(now: Date) {
    holdStart = nil
    guard exercises.indices.contains(current), let i = exercises[current].pending else { return }
    exercises[current].sets[i].done = true
    let from = current
    let rest = exercises[from].rest
    let group = chain(at: from)

    if group.count > 1 {
      if from < group.upperBound,
        let next = ((from + 1)...group.upperBound).first(where: { exercises[$0].pending != nil })
      {
        current = next
        clearRest()
        return
      }
      if let first = group.first(where: { exercises[$0].pending != nil }) {
        current = first
        startRest(rest, now: now)
        return
      }
    } else if exercises[from].pending != nil {
      startRest(rest, now: now)
      return
    }

    guard let next = nextPending(after: from) else {
      clearRest()
      return
    }
    current = next
    startRest(changeRest > 0 ? changeRest : rest, now: now)
  }

  mutating func startRest(_ seconds: Int, now: Date) {
    guard seconds > 0 else { return clearRest() }
    restTotal = seconds
    restEnd = now.addingTimeInterval(Double(seconds))
  }

  mutating func extendRest(_ seconds: Int) {
    guard let end = restEnd else { return }
    restTotal += seconds
    restEnd = end.addingTimeInterval(Double(seconds))
  }

  mutating func clearRest() {
    restEnd = nil
    restTotal = 0
  }

  mutating func addSet(to e: Int) {
    guard exercises.indices.contains(e) else { return }
    var s = exercises[e].sets.last ?? ActiveExercise.blank(mode: exercises[e].mode, repsOnly: exercises[e].repsOnly)[0]
    s.done = false
    s.goal = nil
    if s.isWarmup { s.kind = 0 }
    exercises[e].sets.append(s)
  }

  /// The workout as GymMane stores it (LoggedSession.fromJson), or nil when no set was done.
  func logged(end: Date) -> LoggedWorkout? {
    let ex: [[String: Any]] = exercises.compactMap { e in
      let done = e.sets.filter(\.done)
      guard !done.isEmpty else { return nil }
      return ["id": e.id, "n": e.name, "p": e.primary, "s": done.map { Self.json($0, in: e) }]
    }
    guard !ex.isEmpty else { return nil }
    let key = DayKey.stamp(end)
    var out: [String: Any] = ["d": key, "dur": max(0, Int(end.timeIntervalSince(start))), "ex": ex]
    if let routineId { out["r"] = routineId }
    if deload { out["dl"] = true }
    guard let data = try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys]) else { return nil }
    return LoggedWorkout(key: key, json: data)
  }

  private static func json(_ s: ActiveSet, in e: ActiveExercise) -> [String: Any] {
    var out: [String: Any] = ["r": s.reps, "w": s.weight]
    if e.sided, e.mode.isEmpty {
      out["rl"] = s.reps
      out["rr"] = s.reps
    }
    if s.kind != 0 { out["k"] = s.kind }
    if let sec = s.sec { out["t"] = sec }
    if let km = s.km { out["km"] = km }
    return out
  }

  /// Lifted weight in kg, without warm-ups.
  var volume: Double {
    exercises.reduce(0) { sum, e in
      sum + e.sets.filter { $0.done && !$0.isWarmup }.reduce(0) { $0 + Double($1.reps * (e.sided ? 2 : 1)) * $1.weight }
    }
  }
}

/// A finished workout waiting to reach the phone. The key is its date, the same
/// one GymMane uses to tell workouts apart.
struct LoggedWorkout: Codable, Equatable {
  var key: String
  var json: Data
}

enum DayKey {
  private static func formatter(_ format: String) -> DateFormatter {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.calendar = Calendar(identifier: .gregorian)
    f.dateFormat = format
    return f
  }

  static func of(_ date: Date) -> String { formatter("yyyy-MM-dd").string(from: date) }

  /// Same text as Dart's DateTime.toIso8601String() for a local time.
  static func stamp(_ date: Date) -> String { formatter("yyyy-MM-dd'T'HH:mm:ss.SSS").string(from: date) }
}

enum Units {
  static let lbPerKg = 2.20462
  static let kmPerMile = 1.609344

  static func shown(_ kg: Double, _ unit: String) -> Double { unit == "lb" ? kg * lbPerKg : kg }
  static func kg(_ shown: Double, _ unit: String) -> Double { unit == "lb" ? shown / lbPerKg : shown }

  static func text(_ v: Double) -> String {
    let r = (v * 100).rounded() / 100
    if r == r.rounded() { return String(Int(r)) }
    var s = String(format: "%.2f", r)
    while s.hasSuffix("0") { s.removeLast() }
    return s
  }

  static func weight(_ kg: Double, _ unit: String) -> String { text(shown(kg, unit)) }

  /// One crown click up or down, kept on the unit's own steps.
  static func nudged(_ kg: Double, by clicks: Int, step: Double, unit: String) -> Double {
    let now = (shown(kg, unit) * 100).rounded() / 100
    return Units.kg(max(0, now + Double(clicks) * step), unit)
  }

  static func distance(_ km: Double, _ unit: String) -> String { text(unit == "mi" ? km / kmPerMile : km) }

  static func nudgedKm(_ km: Double, by clicks: Int, unit: String) -> Double {
    let factor = unit == "mi" ? kmPerMile : 1
    let now = (km / factor * 10).rounded() / 10
    return max(0, now + Double(clicks) * 0.1) * factor
  }

  static func clock(_ seconds: Int) -> String {
    let s = max(0, seconds)
    if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) }
    return String(format: "%d:%02d", s / 60, s % 60)
  }
}

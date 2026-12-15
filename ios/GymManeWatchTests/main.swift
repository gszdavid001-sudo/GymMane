// Run with:
//   swiftc ios/GymManeWatch/WatchModels.swift ios/GymManeWatchTests/main.swift -o /tmp/t && /tmp/t test/fixtures/apple_watch_session.json
import Foundation

var failed = 0
func check(_ ok: Bool, _ what: String) {
  print("\(ok ? "ok  " : "FAIL") \(what)")
  if !ok { failed += 1 }
}

func plan(_ exercises: String, cr: Int = 0) -> WatchPlan {
  let json = """
    {"at":1,"unit":"kg","cr":\(cr),"got":[],"days":{"2026-06-12":["r1","gone"]},
     "routines":[{"id":"r1","n":"Push","ex":[\(exercises)]}]}
    """
  return try! JSONDecoder().decode(WatchPlan.self, from: Data(json.utf8))
}

let bench =
  #"{"id":"bench","n":"Barbell Bench Press","p":"chest","step":2.5,"rest":120,"sets":[{"r":10,"w":40,"k":1},{"r":8,"w":80},{"r":8,"w":80}]}"#
let plank = #"{"id":"plank","n":"Plank","p":"abdomen","m":"time","ro":true,"rest":60,"sets":[{"r":0,"w":0,"t":45}]}"#
let start = DateComponents(calendar: Calendar(identifier: .gregorian), year: 2026, month: 6, day: 12, hour: 18).date!
let end = start.addingTimeInterval(1805.123)

do {
  let p = plan("\(bench),\(plank)")
  check(p.routines(on: start).map(\.id) == ["r1"], "today's routines, skipping one that was deleted")

  var w = ActiveWorkout(routine: p.routines[0], unit: "kg", changeRest: 0, start: start)
  check(w.logged(end: end) == nil, "nothing to save without sets")
  w.logCurrent(now: start)
  check(w.restEnd == start.addingTimeInterval(120), "rest starts after a set")
  check(w.exercises[0].pending == 1, "moves to the next set")
  w.edit { $0.weight = 82.5 }
  check(w.exercises[0].sets[2].weight == 82.5, "a new weight reaches the sets left")
  check(w.exercises[0].sets[0].weight == 40, "the warm-up keeps its weight")
  w.logCurrent(now: start)
  w.edit { $0.reps = 7 }
  w.logCurrent(now: start)
  check(w.current == 1, "moves to the next exercise")
  check(!w.allDone, "still one exercise left")
  w.logCurrent(now: start)
  check(w.allDone && w.restEnd == nil, "no rest after the last set")
  check(w.volume == 82.5 * 15, "volume leaves the warm-up out")

  let saved = w.logged(end: end)!
  let expected = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
  let a = try JSONSerialization.jsonObject(with: saved.json) as! NSDictionary
  let b = try JSONSerialization.jsonObject(with: expected) as! NSDictionary
  check(a == b, "saved as the phone expects it")
  if a != b { print(String(data: saved.json, encoding: .utf8)!) }
  check(saved.key == "2026-06-12T18:30:05.123", "key is the date")
}

do {
  let a = #"{"id":"a","n":"A","p":"chest","rest":60,"linked":true,"sets":[{"r":8,"w":10},{"r":8,"w":10}]}"#
  let b = #"{"id":"b","n":"B","p":"back","rest":75,"sets":[{"r":8,"w":10},{"r":8,"w":10}]}"#
  var w = ActiveWorkout(routine: plan("\(a),\(b),\(plank)", cr: 180).routines[0], unit: "kg", changeRest: 180, start: start)
  w.logCurrent(now: start)
  check(w.current == 1 && w.restEnd == nil, "superset: straight to the second exercise")
  w.logCurrent(now: start)
  check(w.current == 0 && w.restEnd == start.addingTimeInterval(75), "superset: rest, then back to the first")
  w.logCurrent(now: start)
  w.logCurrent(now: start)
  check(w.current == 2 && w.restEnd == start.addingTimeInterval(180), "longer rest between exercises")
}

do {
  var w = ActiveWorkout(title: "Quick", changeRest: 0, start: start)
  check(!w.allDone && w.logged(end: end) == nil, "an empty workout is not a finished one")
  w.addSet(to: 0)
  w.logCurrent(now: start)
  check(w.exercises.isEmpty, "nothing to log on an empty workout")
  let e = try JSONDecoder().decode(PlanExercise.self, from: Data(#"{"id":"x","n":"X","p":"chest","sd":true}"#.utf8))
  w.exercises = [ActiveExercise(e, unit: "lb")]
  check(w.exercises[0].sets.count == 3 && w.exercises[0].step == 5, "default sets for a quick exercise")
  w.logCurrent(now: start)
  let s = String(data: w.logged(end: end)!.json, encoding: .utf8)!
  check(s.contains(#""rl":10"#) && s.contains(#""rr":10"#), "reps per side")
}

do {
  let kg = Units.nudged(Units.kg(100, "lb"), by: 1, step: 5, unit: "lb")
  check(Units.weight(kg, "lb") == "105", "pounds move in whole steps")
  check(Units.nudged(1, by: -3, step: 2.5, unit: "kg") == 0, "weight never goes below zero")
  check(Units.weight(82.5, "kg") == "82.5" && Units.weight(80, "kg") == "80", "weights without useless zeros")
  check(Units.clock(45) == "0:45" && Units.clock(3725) == "1:02:05", "clock")
}

print(failed == 0 ? "all good" : "\(failed) failed")
exit(failed == 0 ? 0 : 1)

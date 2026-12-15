#if DEBUG
  import Foundation

  /// Sample data for simulator screenshots: launch with `-demo home|set|rest|hold|list|done`.
  enum Demo {
    static let json = """
      {"at":1765800000000,"unit":"kg","cr":0,"got":[],
       "days":{"DAY":["r1"]},
       "routines":[
        {"id":"r1","n":"Push day","ex":[
          {"id":"bench","n":"Barbell Bench Press","p":"chest","step":2.5,"rest":120,"sets":[
            {"r":10,"w":40,"k":1},{"r":8,"w":80},{"r":8,"w":80},{"r":8,"w":80}]},
          {"id":"ohp","n":"Overhead Press","p":"shoulders","step":2.5,"rest":90,"sets":[
            {"r":10,"w":45,"g":"8-12"},{"r":10,"w":45,"g":"8-12"},{"r":10,"w":45,"g":"8-12"}]},
          {"id":"plank","n":"Plank","p":"abdomen","m":"time","ro":true,"rest":60,"sets":[{"r":0,"w":0,"t":45}]}]},
        {"id":"r2","n":"Pull day","ex":[
          {"id":"row","n":"Barbell Row","p":"back","step":2.5,"rest":90,"sets":[{"r":10,"w":60},{"r":10,"w":60}]}]}],
       "library":[{"id":"curl","n":"Dumbbell Curl","p":"biceps"},{"id":"dip","n":"Dip","p":"triceps","ro":true}]}
      """

    static var showList = false

    @MainActor static func run() -> Bool {
      let args = ProcessInfo.processInfo.arguments
      guard let i = args.firstIndex(of: "-demo"), args.indices.contains(i + 1) else { return false }
      let text = json.replacingOccurrences(of: "DAY", with: DayKey.of(Date()))
      guard let plan = try? JSONDecoder().decode(WatchPlan.self, from: Data(text.utf8)) else { return false }
      var w: ActiveWorkout? = ActiveWorkout(
        routine: plan.routines[0], unit: "kg", changeRest: 0, start: Date().addingTimeInterval(-754))
      w?.logCurrent(now: Date())
      switch args[i + 1] {
      case "rest": break
      case "set": w?.clearRest()
      case "list":
        w?.clearRest()
        showList = true
      case "hold":
        w?.clearRest()
        w?.current = 2
        w?.holdStart = Date()
      case "done":
        WorkoutStore.shared.demo(
          plan, workout: nil,
          summary: .init(title: "Push day", sets: 7, seconds: 2754, volume: "3270 kg"))
        return true
      default: w = nil
      }
      WorkoutStore.shared.demo(plan, workout: w, summary: nil)
      return true
    }
  }
#endif

import SwiftUI

struct HomeView: View {
  @EnvironmentObject private var store: WorkoutStore

  var body: some View {
    NavigationStack {
      List {
        if let plan = store.plan {
          let today = plan.routines(on: Date())
          Section("Today") {
            if today.isEmpty {
              Text("Rest day").foregroundStyle(Look.dim)
            }
            ForEach(today) { RoutineRow(routine: $0, highlight: true) }
          }
          let others = plan.routines.filter { r in !today.contains { $0.id == r.id } }
          if !others.isEmpty {
            Section("Routines") {
              ForEach(others) { RoutineRow(routine: $0) }
            }
          }
          if let library = plan.library, !library.isEmpty {
            Section {
              NavigationLink {
                LibraryView(exercises: library) { store.startQuick(with: $0) }
              } label: {
                Label("Quick workout", systemImage: "plus")
              }
            }
          }
        } else {
          VStack(alignment: .leading, spacing: 6) {
            Text("Open GymMane on your iPhone").font(.headline)
            Text("Your routines come over on their own. After that the watch works without the phone.")
              .font(.footnote)
              .foregroundStyle(Look.dim)
          }
          .padding(.vertical, 6)
          .listRowBackground(Color.clear)
        }
        Section {
          SyncStatus()
        }
        .listRowBackground(Color.clear)
      }
      .navigationTitle("GymMane")
    }
  }
}

private struct SyncStatus: View {
  @EnvironmentObject private var store: WorkoutStore

  var body: some View {
    VStack(spacing: 4) {
      if !store.waiting.isEmpty {
        Text("^[\(store.waiting.count) workout](inflect: true) waiting for the iPhone")
      }
      if let at = store.plan?.at {
        Text("Updated \(Date(timeIntervalSince1970: at / 1000), format: .dateTime.day().month().hour().minute())")
      }
      Text("GymMane by InlitX · GPL-3.0")
    }
    .font(.system(size: 11))
    .foregroundStyle(Look.dim)
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
  }
}

private struct RoutineRow: View {
  let routine: PlanRoutine
  var highlight = false

  var body: some View {
    NavigationLink {
      RoutineView(routine: routine)
    } label: {
      VStack(alignment: .leading, spacing: 2) {
        Text(routine.name).font(.system(size: 16, weight: .semibold)).lineLimit(2)
        Text("^[\(routine.exercises.count) exercise](inflect: true)")
          .font(.system(size: 12))
          .foregroundStyle(highlight ? Look.onAccent.opacity(0.75) : Look.dim)
      }
      .foregroundStyle(highlight ? Look.onAccent : .white)
      .padding(.vertical, 4)
    }
    .listRowBackground(RoundedRectangle(cornerRadius: 14).fill(highlight ? Look.accent : Look.card))
  }
}

struct RoutineView: View {
  @EnvironmentObject private var store: WorkoutStore
  let routine: PlanRoutine

  var body: some View {
    List {
      Button("Start") { store.start(routine) }
        .buttonStyle(BigButton())
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
      ForEach(Array(routine.exercises.enumerated()), id: \.offset) { _, e in
        VStack(alignment: .leading, spacing: 2) {
          Text(e.name).font(.system(size: 15, weight: .medium)).lineLimit(2)
          Text(Describe.plan(e, unit: store.unit)).font(.system(size: 12)).foregroundStyle(Look.dim)
        }
        .padding(.vertical, 2)
      }
    }
    .navigationTitle(routine.name)
  }
}

struct LibraryView: View {
  @Environment(\.dismiss) private var dismiss
  @State private var query = ""
  let exercises: [PlanExercise]
  let pick: (PlanExercise) -> Void

  private var found: [PlanExercise] {
    let words = query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split(separator: " ")
    guard !words.isEmpty else { return exercises }
    return exercises.filter { e in
      let name = e.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
      return words.allSatisfy { name.contains($0) }
    }
  }

  var body: some View {
    List(found) { e in
      Button {
        pick(e)
        dismiss()
      } label: {
        Text(e.name).font(.system(size: 15)).lineLimit(2)
      }
    }
    .searchable(text: $query)
    .navigationTitle("Exercise")
  }
}

struct SummaryView: View {
  @Environment(\.dismiss) private var dismiss
  let summary: WorkoutStore.Summary

  var body: some View {
    ScrollView {
      VStack(spacing: 8) {
        Image(systemName: "checkmark.circle.fill").font(.system(size: 34)).foregroundStyle(Look.accent)
        Text(summary.title).font(.headline).multilineTextAlignment(.center)
        Text("^[\(summary.sets) set](inflect: true) · \(Units.clock(summary.seconds))")
        Text(summary.volume).foregroundStyle(Look.dim)
        Text("Saved. It goes to your iPhone on its own.")
          .font(.footnote)
          .foregroundStyle(Look.dim)
          .multilineTextAlignment(.center)
        Button("Done") { dismiss() }.buttonStyle(BigButton())
      }
    }
  }
}

enum Describe {
  static func plan(_ e: PlanExercise, unit: String) -> String {
    let a = ActiveExercise(e, unit: unit)
    let working = a.sets.filter { !$0.isWarmup }
    guard let first = working.first else { return "" }
    return "\(working.count) × \(set(first, in: a))"
  }

  static func set(_ s: ActiveSet, in e: ActiveExercise) -> String {
    switch e.mode {
    case "cardio":
      let km = s.km ?? 0
      return Units.clock(s.sec ?? 0) + (km > 0 ? " · \(Units.distance(km, e.distance)) \(e.distance)" : "")
    case "time":
      return Units.clock(s.sec ?? 0) + (s.weight > 0 ? " · \(Units.weight(s.weight, e.unit)) \(e.unit)" : "")
    default:
      let reps = s.done ? "\(s.reps)" : (s.goal ?? "\(s.reps)")
      return e.repsOnly && s.weight == 0 ? "\(reps) reps" : "\(reps) × \(Units.weight(s.weight, e.unit)) \(e.unit)"
    }
  }

  static func kind(_ k: Int) -> String? {
    ["Warm-up", "Drop set", "To failure", "Rest-pause", "Cluster"].indices.contains(k - 1)
      ? ["Warm-up", "Drop set", "To failure", "Rest-pause", "Cluster"][k - 1] : nil
  }
}

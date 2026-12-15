import SwiftUI

struct WorkoutView: View {
  @EnvironmentObject private var store: WorkoutStore
  @State private var showList = false

  var body: some View {
    NavigationStack {
      Group {
        if let w = store.workout {
          if w.exercises.isEmpty || w.allDone {
            AllDoneView(showList: $showList)
          } else if let end = w.restEnd, end > Date() {
            RestView(workout: w, end: end)
          } else {
            SetView(workout: w)
          }
        }
      }
      .padding(.horizontal, 8)
      .padding(.bottom, 10)
      .ignoresSafeArea(edges: .bottom)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button { showList = true } label: {
            Image(systemName: "list.bullet").foregroundStyle(.white)
          }
          .tint(Look.dim)
          .accessibilityLabel("Exercises")
        }
      }
      .sheet(isPresented: $showList) { WorkoutListView() }
      #if DEBUG
        .onAppear { showList = Demo.showList }
      #endif
    }
  }
}

/// The set being done. The crown changes whichever value is picked.
private struct SetView: View {
  enum Field { case first, second }

  @EnvironmentObject private var store: WorkoutStore
  @FocusState private var crownHere: Bool
  @State private var field = Field.second
  @State private var crown = 0.0
  @State private var clicks = 0
  let workout: ActiveWorkout

  private var index: Int { min(workout.current, workout.exercises.count - 1) }
  private var exercise: ActiveExercise { workout.exercises[index] }

  var body: some View {
    let e = exercise
    VStack(spacing: 6) {
      VStack(spacing: 1) {
        Text(e.name)
          .font(.system(size: 15, weight: .semibold))
          .lineLimit(2)
          .minimumScaleFactor(0.8)
          .multilineTextAlignment(.center)
        Text(subtitle(e))
          .font(.system(size: 12))
          .foregroundStyle(Look.dim)
          .lineLimit(1)
      }
      if let i = e.pending {
        if let began = workout.holdStart {
          holding(e.sets[i], since: began)
        } else {
          values(e, e.sets[i])
          Button(e.mode == "time" ? "Start" : "Log set") {
            e.mode == "time" ? store.startHold() : store.logSet()
          }
          .buttonStyle(BigButton())
          .doubleTap()
        }
      } else {
        Spacer(minLength: 0)
        Text("Exercise done").foregroundStyle(Look.dim)
        Button("Next") { store.update { w in if let n = w.nextPending(after: w.current) { w.current = n } } }
          .buttonStyle(BigButton())
      }
    }
    .frame(maxHeight: .infinity)
    .contentShape(Rectangle())
    .focusable()
    .focused($crownHere)
    .digitalCrownRotation(
      $crown, from: -100_000, through: 100_000, by: 1, sensitivity: .low, isContinuous: false,
      isHapticFeedbackEnabled: true
    )
    .onChange(of: crown) { _, now in turn(to: Int(now.rounded())) }
    .onAppear {
      crownHere = true
      resetField()
    }
    .onChange(of: workout.current) { resetField() }
    .gesture(
      DragGesture(minimumDistance: 25).onEnded { g in
        guard abs(g.translation.width) > abs(g.translation.height), workout.holdStart == nil else { return }
        move(g.translation.width < 0 ? 1 : -1)
      })
  }

  private func subtitle(_ e: ActiveExercise) -> String {
    guard let i = e.pending else { return "\(e.sets.count)/\(e.sets.count)" }
    var parts = ["Set \(i + 1) of \(e.sets.count)"]
    if let kind = Describe.kind(e.sets[i].kind) { parts.append(kind) }
    if let goal = e.sets[i].goal { parts.append("goal \(goal)") }
    if e.sided { parts.append("each side") }
    return parts.joined(separator: " · ")
  }

  @ViewBuilder
  private func values(_ e: ActiveExercise, _ s: ActiveSet) -> some View {
    HStack(spacing: 6) {
      switch e.mode {
      case "cardio":
        tile(Units.clock(s.sec ?? 0), "time", .first)
        tile(Units.distance(s.km ?? 0, e.distance), e.distance, .second)
      case "time":
        if !e.repsOnly { tile(Units.weight(s.weight, e.unit), e.unit, .first) }
        tile(Units.clock(s.sec ?? 0), "time", .second)
      default:
        if !e.repsOnly { tile(Units.weight(s.weight, e.unit), e.unit, .first) }
        tile("\(s.reps)", "reps", .second)
      }
    }
  }

  private func tile(_ value: String, _ label: String, _ f: Field) -> some View {
    Button {
      field = f
      crownHere = true
    } label: {
      VStack(spacing: 0) {
        Text(value)
          .font(.system(size: 28, weight: .bold, design: .rounded))
          .monospacedDigit()
          .lineLimit(1)
          .minimumScaleFactor(0.5)
        Text(label).font(.system(size: 11)).foregroundStyle(Look.dim)
      }
      .padding(.horizontal, 4)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Look.card, in: RoundedRectangle(cornerRadius: 14))
      .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(field == f ? Look.accent : .clear, lineWidth: 2))
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(label), \(value)")
    .accessibilityAdjustableAction { d in
      field = f
      apply(d == .increment ? 1 : -1)
    }
  }

  private func holding(_ s: ActiveSet, since began: Date) -> some View {
    let end = began.addingTimeInterval(Double(s.sec ?? 30))
    return VStack(spacing: 6) {
      Text(timerInterval: began...end, countsDown: true)
        .font(.system(size: 42, weight: .bold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(Look.accent)
        .frame(maxHeight: .infinity)
      Button("Stop") { store.stopHold() }.buttonStyle(BigButton(filled: false))
    }
  }

  /// Weight changes least, so reps (or time) start picked.
  private func resetField() { field = .second }

  private func turn(to now: Int) {
    let delta = now - clicks
    guard delta != 0 else { return }
    clicks = now
    apply(delta)
  }

  private func apply(_ delta: Int) {
    guard workout.holdStart == nil else { return }
    let e = exercise
    store.update { w in
      w.edit { s in
        switch (e.mode, field) {
        case ("cardio", .first): s.sec = max(0, (s.sec ?? 0) + delta * 30)
        case ("cardio", .second): s.km = Units.nudgedKm(s.km ?? 0, by: delta, unit: e.distance)
        case ("time", .second): s.sec = max(5, (s.sec ?? 0) + delta * 5)
        case (_, .first): s.weight = Units.nudged(s.weight, by: delta, step: e.step, unit: e.unit)
        case (_, .second):
          s.reps = max(0, s.reps + delta)
        }
      }
    }
  }

  private func move(_ by: Int) {
    let to = index + by
    guard workout.exercises.indices.contains(to) else { return }
    store.update { $0.current = to }
  }
}

private struct RestView: View {
  @EnvironmentObject private var store: WorkoutStore
  let workout: ActiveWorkout
  let end: Date

  var body: some View {
    let next = workout.exercises[min(workout.current, workout.exercises.count - 1)]
    VStack(spacing: 6) {
      Text("Rest").font(.system(size: 13)).foregroundStyle(Look.dim)
      Text(timerInterval: min(Date(), end)...end, countsDown: true)
        .font(.system(size: 44, weight: .bold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(Look.accent)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
      VStack(spacing: 1) {
        Text(next.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
        if let i = next.pending {
          Text("Set \(i + 1) · \(Describe.set(next.sets[i], in: next))")
            .font(.system(size: 12))
            .foregroundStyle(Look.dim)
            .lineLimit(1)
        }
      }
      .frame(maxHeight: .infinity)
      HStack(spacing: 6) {
        Button("+15 s") { store.update { $0.extendRest(15) } }.buttonStyle(BigButton(filled: false))
        Button("Skip") { store.skipRest() }.buttonStyle(BigButton()).doubleTap()
      }
    }
  }
}

private struct AllDoneView: View {
  @EnvironmentObject private var store: WorkoutStore
  @Binding var showList: Bool

  var body: some View {
    VStack(spacing: 8) {
      Text("All sets done").font(.headline)
      if let w = store.workout {
        Text("^[\(w.doneSets) set](inflect: true)").foregroundStyle(Look.dim)
      }
      Button("Finish") { store.finish() }.buttonStyle(BigButton())
      Button("More") { showList = true }.buttonStyle(BigButton(filled: false))
    }
  }
}

/// Every exercise of the workout: jump to one, fix a set, add more or finish.
struct WorkoutListView: View {
  @EnvironmentObject private var store: WorkoutStore
  @Environment(\.dismiss) private var dismiss
  @State private var asking = false

  var body: some View {
    NavigationStack {
      List {
        if let w = store.workout {
          Section {
            ForEach(Array(w.exercises.enumerated()), id: \.offset) { i, e in
              NavigationLink {
                ExerciseSetsView(index: i) { dismiss() }
              } label: {
                VStack(alignment: .leading, spacing: 2) {
                  Text(e.name).font(.system(size: 15, weight: .medium)).lineLimit(2)
                  Text("\(e.doneCount)/\(e.sets.count)")
                    .font(.system(size: 12))
                    .foregroundStyle(e.pending == nil ? Look.accent : Look.dim)
                }
              }
            }
            if let library = store.plan?.library, !library.isEmpty {
              NavigationLink {
                LibraryView(exercises: library) {
                  store.add($0)
                  dismiss()
                }
              } label: {
                Label("Add exercise", systemImage: "plus")
              }
            }
          } header: {
            Text(w.start, style: .timer)
          }
          Section {
            if w.doneSets > 0 {
              Button("Finish workout") {
                dismiss()
                store.finish()
              }
              .buttonStyle(BigButton())
            }
            Button("Discard", role: .destructive) { asking = true }
              .buttonStyle(BigButton(filled: false))
          }
          .listRowInsets(EdgeInsets())
          .listRowBackground(Color.clear)
        }
      }
      .navigationTitle(store.workout?.title ?? "")
      .confirmationDialog("Discard this workout?", isPresented: $asking) {
        Button("Discard", role: .destructive) {
          dismiss()
          store.discard()
        }
        Button("Keep going", role: .cancel) {}
      }
    }
  }
}

private struct ExerciseSetsView: View {
  @EnvironmentObject private var store: WorkoutStore
  let index: Int
  let close: () -> Void

  var body: some View {
    List {
      if let w = store.workout, w.exercises.indices.contains(index) {
        let e = w.exercises[index]
        Button("Go to exercise") {
          store.update {
            $0.current = index
            $0.clearRest()
          }
          close()
        }
        Section("Tap a logged set to undo it") {
          ForEach(Array(e.sets.enumerated()), id: \.offset) { i, s in
            Button {
              store.update { $0.exercises[index].sets[i].done = false }
            } label: {
              HStack {
                Text(Describe.set(s, in: e)).font(.system(size: 15))
                Spacer()
                if s.done { Image(systemName: "checkmark").foregroundStyle(Look.accent) }
              }
            }
            .disabled(!s.done)
          }
        }
        Button { store.update { $0.addSet(to: index) } } label: { Label("Add set", systemImage: "plus") }
        if e.sets.count > 1, e.sets.last?.done == false {
          Button(role: .destructive) {
            store.update { _ = $0.exercises[index].sets.popLast() }
          } label: {
            Label("Remove last set", systemImage: "minus")
          }
        }
      }
    }
    .navigationTitle("Sets")
  }
}

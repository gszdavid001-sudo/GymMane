import SwiftUI

@main
struct GymManeWatchApp: App {
  @StateObject private var store = WorkoutStore.shared
  @Environment(\.scenePhase) private var phase

  init() {
    #if DEBUG
      if Demo.run() { return }
    #endif
    PhoneLink.shared.start()
  }

  var body: some Scene {
    WindowGroup {
      RootView()
        .environmentObject(store)
        .tint(Look.accent)
    }
    .onChange(of: phase) { _, now in
      guard now == .active else { return }
      store.wake()
      PhoneLink.shared.resend()
    }
  }
}

struct RootView: View {
  @EnvironmentObject private var store: WorkoutStore

  var body: some View {
    Group {
      if store.workout != nil {
        WorkoutView()
      } else {
        HomeView()
      }
    }
    .sheet(item: $store.summary) { SummaryView(summary: $0) }
  }
}

enum Look {
  static let accent = Color(red: 0xD9 / 255, green: 0xA1 / 255, blue: 0x84 / 255)
  static let card = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1C / 255)
  static let dim = Color(red: 0x9A / 255, green: 0x95 / 255, blue: 0x8E / 255)
  static let onAccent = Color(red: 0x1A / 255, green: 0x12 / 255, blue: 0x0E / 255)
}

struct BigButton: ButtonStyle {
  var filled = true

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(size: 16, weight: .semibold, design: .rounded))
      .lineLimit(1)
      .minimumScaleFactor(0.7)
      .frame(maxWidth: .infinity, minHeight: 40)
      .foregroundStyle(filled ? Look.onAccent : .white)
      .background(filled ? Look.accent : Look.card, in: Capsule())
      .opacity(configuration.isPressed ? 0.7 : 1)
  }
}

extension View {
  /// The double tap gesture presses this button, on the watches that have it.
  @ViewBuilder
  func doubleTap() -> some View {
    if #available(watchOS 11.0, *) {
      handGestureShortcut(.primaryAction)
    } else {
      self
    }
  }
}

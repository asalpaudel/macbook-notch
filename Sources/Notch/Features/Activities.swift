import SwiftUI

enum WingWidget: String, CaseIterable {
  case automatic = "Automatic"
  case battery = "Battery"
  case clock = "Time"
  case tasks = "To-dos"
  case tray = "File count"
  case silent = "Hidden"
}
struct WingContent<Default: View>: View {
  let kind: WingWidget
  let store: Store
  @ViewBuilder let fallback: () -> Default
  var body: some View {
    switch kind {
    case .automatic: fallback()
    case .battery:
      if let level = store.battery {
        line("\(level)%", 12, .semibold, level <= 20 ? .peach : .leaf).monospacedDigit()
      } else {
        glyph("powerplug", 14, .ash)
      }
    case .clock:
      TimelineView(.everyMinute) { ctx in
        line(
          ctx.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)), 12,
          .semibold
        ).monospacedDigit()
      }
    case .tasks:
      HStack(spacing: 4) {
        glyph("checkmark.circle", 12, .sky)
        line(String(store.data.tasks.filter { !$0.done }.count), 12, .semibold)
      }
    case .tray:
      HStack(spacing: 4) {
        glyph("tray.fill", 12, .sky)
        line(String(store.data.currentItems.count), 12, .semibold)
      }
    case .silent: Color.clear
    }
  }
}
struct WidgetPreferences: View {
  @Bindable var session: Session
  var body: some View {
    Group {
      Picker("Left", selection: $session.leftWidget) {
        ForEach(WingWidget.allCases, id: \.self) { Text($0.rawValue) }
      }
      Picker("Right", selection: $session.rightWidget) {
        ForEach(WingWidget.allCases, id: \.self) { Text($0.rawValue) }
      }
      Text(
        "Automatic prioritizes transfers, timers and music. Custom widgets stay visible when playback stops."
      ).font(.caption).foregroundStyle(.secondary)
      Button("Restore automatic widgets") {
        session.leftWidget = .automatic
        session.rightWidget = .automatic
      }
    }
  }
}
struct ActivityList: View {
  let session: Session
  var store: Store { session.store }
  func row(
    _ symbol: String, _ tint: Color, _ title: String, _ detail: String, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 12) {
        glyph(symbol, 16, tint).frame(width: 34, height: 34).background(
          tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
        VStack(alignment: .leading, spacing: 3) {
          line(title, 14, .semibold)
          line(detail, 12, .regular, .ash)
        }
        Spacer()
        glyph("chevron.right", 11, .ash)
      }.padding(.horizontal, 12).frame(height: 56).background(
        Color.tile, in: RoundedRectangle(cornerRadius: 14))
    }
  }
  var body: some View {
    ScrollView {
      VStack(spacing: 7) {
        if let current = store.jobs.current {
          row(
            "arrow.down.circle", .sky, current.title,
            store.jobs.fraction.map { "\(Int($0*100))%" } ?? "In progress"
          ) { session.open(.shelf) }
        }
        if let track = store.player.track {
          row(
            track.playing ? "waveform" : "pause.fill", store.player.tint, track.title, track.artist
          ) { session.open(.music) }
        }
        if let remaining = store.data.remaining(store.focusNow) {
          row("timer", .peach, "Focus", clock(remaining)) {
            session.open(.today)
            session.focus = true
          }
        }
        if !store.timers.isEmpty {
          TimelineView(.periodic(from: .now, by: 1)) { ctx in
            ForEach(store.timers) { timer in
              row("stopwatch", .sun, timer.name, clock(timer.remaining(ctx.date))) {
                session.tools(.timers)
              }
            }
          }
        }
        if let meeting = store.agenda.meeting {
          TimelineView(.periodic(from: .now, by: 1)) { context in
            let seconds = Int(ceil(meeting.start.timeIntervalSince(context.date)))
            let timing = seconds <= 0 ? "Now" : "In " + clock(seconds)
            row(
              "calendar", .sky, meeting.title,
              timing + (meeting.url == nil ? "" : " • Join meeting")
            ) {
              if let url = meeting.url {
                session.close()
                NSWorkspace.shared.open(url)
              } else {
                session.open(.today)
              }
            }
          }
        }
        let remaining = store.data.tasks.filter { !$0.done }.count
        row(
          "checkmark.circle", .leaf, "Today",
          remaining == 0 ? "No unfinished local tasks" : "\(remaining) remaining"
        ) { session.open(.today) }
        row("tray.fill", .sky, store.data.currentShelf, "\(store.data.currentItems.count) files") {
          session.open(.shelf)
        }
      }
    }.frame(width: 412, height: 244).at(230, 164)
  }
}
struct ChargingMark: View {
  let plugged: Bool
  @Environment(\.accessibilityReduceMotion) var reduced
  @State private var lit = false
  var body: some View {
    HStack(spacing: 4) {
      glyph(plugged ? "bolt.fill" : "battery.50percent", 14, plugged ? .leaf : .ash)
        .scaleEffect(lit ? 1 : 0.7)
        .shadow(color: plugged ? .leaf.opacity(0.6) : .clear, radius: lit ? 5 : 0)
      line(plugged ? "Charging" : "Battery", 12, .semibold, plugged ? .leaf : .white)
    }.onAppear {
      withAnimation(reduced ? nil : .spring(duration: 0.44, bounce: 0.35)) { lit = true }
    }
  }
}

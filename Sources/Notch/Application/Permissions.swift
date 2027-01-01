import EventKit
import LocalAuthentication
import SwiftUI

enum PreferencePage: String, CaseIterable {
  case general = "General"
  case appearance = "Appearance"
  case gestures = "Tabs & gestures"
  case music = "Music"
  case alerts = "Notifications"
  case calendar = "Today"
  case storage = "Shelf & clipboard"
  case privacy = "Permissions"
  case advanced = "Advanced"
  case updates = "Updates"
  var icon: String {
    switch self {
    case .general: "gearshape"
    case .appearance: "paintpalette"
    case .gestures: "hand.draw"
    case .music: "music.note"
    case .alerts: "bell"
    case .calendar: "calendar"
    case .storage: "tray"
    case .privacy: "hand.raised"
    case .advanced: "gearshape.2"
    case .updates: "arrow.down.circle"
    }
  }
}

struct PermissionControls: View {
  let session: Session
  @State private var stamp = 0
  func row(_ title: String, _ state: String, _ key: String) -> some View {
    HStack {
      Text(title)
      Spacer()
      Text(state).font(.caption).foregroundStyle(.secondary)
      Button("Manage") {
        if let url = URL(
          string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + key)
        {
          NSWorkspace.shared.open(url)
        }
      }.controlSize(.small)
    }
  }
  var body: some View {
    Section("System access") {
      let _ = stamp
      row("Accessibility", AXIsProcessTrusted() ? "Allowed" : "Not allowed", "Accessibility")
      row(
        "Screen recording", CGPreflightScreenCaptureAccess() ? "Allowed" : "Check access",
        "ScreenCapture")
      row(
        "Calendar",
        EKEventStore.authorizationStatus(for: .event) == .fullAccess ? "Allowed" : "Not connected",
        "Calendars")
      row(
        "Reminders",
        EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
          ? "Allowed" : "Not connected", "Reminders")
      row(
        "Automation", session.store.player.track != nil ? "Playback connected" : "Per application",
        "Automation")
      row(
        "System audio", session.store.player.spectrum.levels != nil ? "Active" : "Inactive",
        "ScreenCapture")
      Button("Refresh access") { stamp += 1 }
    }.onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
    ) { _ in stamp += 1 }
    Section("Privacy while presenting") {
      Text(
        "Before sharing, turn on privacy mode in the menu bar. This hides the notch, stickies and basket and pauses clipboard and screenshot collection. Recordings started here use privacy mode automatically."
      )
      Text(
        "External meeting apps can share a window or display without signaling this app. Use the menu bar switch for those sessions."
      ).font(.caption).foregroundStyle(.secondary)
    }
  }
}

import SwiftUI

struct SettingsView: View {
  let session: Session
  let reposition: () -> Void
  let refreshShortcut: () -> Void
  @AppStorage("shortcut") var shortcut = false
  @AppStorage("hover") var delay = 0.2
  @AppStorage("clickOnly") var clickOnly = false
  @AppStorage("private") var privacy = false
  @AppStorage("alerts") var alerts = true
  @AppStorage("system") var system = true
  @AppStorage("minutes") var minutes = 25
  @AppStorage("cleanup") var cleanup = 0
  @AppStorage("shake") var shake = true
  @AppStorage("swipe") var swipe = true
  @AppStorage("display") var display = ""
  var body: some View {
    @Bindable var history = session.store.history
    Form {
      Section("Island") {
        Picker("Display", selection: $display) {
          Text("Automatic").tag("")
          ForEach(NSScreen.screens, id: \.self) { screen in
            Text(screen.localizedName).tag(screen.localizedName)
          }
        }.onChange(of: display) { _, _ in reposition() }
        Toggle("Quick note with ⌃⌥N", isOn: $shortcut).onChange(of: shortcut) { _, _ in
          refreshShortcut()
        }
        Toggle("Open only on click", isOn: $clickOnly)
        Slider(value: $delay, in: 0...0.6, step: 0.05) {
          Text("Hover delay · \(Int((delay*1000).rounded())) ms")
        }.disabled(clickOnly)
        Toggle("Swipe between tabs", isOn: $swipe)
        Toggle("Shake dragged files for basket", isOn: $shake)
      }
      Section("Activities") {
        Toggle("Battery, audio device and volume indicators", isOn: $system)
        Toggle("Meeting, timer and low battery alerts", isOn: $alerts)
        Toggle("Hide alert details until revealed", isOn: $privacy).onChange(of: privacy) {
          _, value in session.hideMessage = value
        }
        Stepper("Focus time · \(minutes) min", value: $minutes, in: 1...120)
      }
      Section("Mirror visible Mac banners") {
        Text(
          "Optional. Uses Accessibility to read visible notification banners. Matching previews disappear after six seconds. macOS still shows its own banners."
        ).font(.caption).foregroundStyle(.secondary)
        ForEach(Messenger.allCases, id: \.self) { app in
          BannerToggle(app: app)
        }
        if !AXIsProcessTrusted() {
          Button("Open Accessibility settings") {
            NSWorkspace.shared.open(
              URL(
                string:
                  "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
          }
        }
      }
      Section("Local storage") {
        Toggle("Clipboard history in memory", isOn: $history.enabled)
        Picker("Clear unpinned shelf items", selection: $cleanup) {
          Text("Manually").tag(0)
          Text("After 1 hour").tag(1)
          Text("After 1 day").tag(24)
          Text("After 1 week").tag(168)
        }
        Button("Show local files") { NSWorkspace.shared.open(session.store.root) }
      }
    }.formStyle(.grouped).frame(width: 440, height: 600)
  }
}
struct BannerToggle: View {
  let app: Messenger
  @AppStorage var enabled: Bool
  init(app: Messenger) {
    self.app = app
    _enabled = AppStorage(wrappedValue: false, "banner." + app.rawValue)
  }
  var body: some View { Toggle(app.rawValue, isOn: $enabled) }
}

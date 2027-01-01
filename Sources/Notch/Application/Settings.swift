import EventKit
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
  @AppStorage("chargeComplete") var chargeComplete = true
  @AppStorage("system") var system = true
  @AppStorage("minutes") var minutes = 25
  @AppStorage("cleanup") var cleanup = 0
  @AppStorage("shake") var shake = true
  @AppStorage("swipe") var swipe = true
  @AppStorage("calls") var calls = false
  @AppStorage("pods") var pods = false
  @AppStorage("mirrorPrivacy") var mirrorPrivacy = false
  @AppStorage("trackSwipe") var trackSwipe = true
  @AppStorage("screenshots") var screenshots = false

  @State private var page: PreferencePage
  init(
    session: Session, reposition: @escaping () -> Void, refreshShortcut: @escaping () -> Void,
    page: PreferencePage = .general
  ) {
    self.session = session
    self.reposition = reposition
    self.refreshShortcut = refreshShortcut
    _page = State(initialValue: page)
  }
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 5) {
        HStack(spacing: 8) {
          Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(
            width: 31, height: 31)
          Text("MacBook Notch").font(.system(size: 14, weight: .semibold))
        }.padding(.vertical, 16)
        ForEach(PreferencePage.allCases, id: \.self) { choice in
          Button {
            page = choice
          } label: {
            HStack(spacing: 9) {
              Image(systemName: choice.icon).frame(width: 19).foregroundStyle(
                choice == page ? Color.white : Color.accentColor)
              Text(choice.rawValue)
              Spacer()
            }.padding(.horizontal, 10).frame(height: 34).contentShape(Rectangle())
              .foregroundStyle(choice == page ? Color.white : Color.primary)
              .background(
                choice == page ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 8))
          }.buttonStyle(.plain)
        }
        Spacer()
        Text(
          "Version "
            + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
              ?? "Dev")
        ).font(.caption).foregroundStyle(.secondary)
      }.padding(14).frame(width: 198).background(.thinMaterial)
      Divider()
      VStack(alignment: .leading, spacing: 0) {
        Text(page.rawValue).font(.title2.bold()).padding(.horizontal, 22).padding(.vertical, 16)
        if page == .appearance { IslandPreview(session: session).padding(.horizontal, 20) }
        content.id(page)
      }
    }.frame(width: 754, height: 592)
  }
  @ViewBuilder var content: some View {
    @Bindable var history = session.store.history
    Form {
      switch page {
      case .appearance: AppearanceControls(session: session, reposition: reposition)
      case .privacy: PermissionControls(session: session)
      case .updates: UpdateControls()
      case .advanced: SpotifySettings(login: session.store.player.spotifyLogin, advanced: true)
      case .general:
        Section("Startup and shortcuts") {
          LoginControl()
          Toggle("Quick note with ⌃⌥N", isOn: $shortcut).onChange(of: shortcut) { _, _ in
            refreshShortcut()
          }
          Text("Press ⌘K in the notch for Quick actions and the calculator.").font(.caption)
            .foregroundStyle(.secondary)
          Toggle("Hide when displays are mirrored", isOn: $mirrorPrivacy).onChange(
            of: mirrorPrivacy
          ) { _, _ in reposition() }
        }
        ResourceView(session: session)
        LevelPreferences(keys: session.levelKeys)
        Section("Hover") {
          Toggle("Open only on click", isOn: $clickOnly)
          Slider(value: $delay, in: 0...0.6, step: 0.05) {
            Text("Hover delay · \(Int((delay*1000).rounded())) ms")
          }.disabled(clickOnly)
          Toggle("Shake dragged files for basket", isOn: $shake)
        }
      case .gestures:
        Section("Navigation") {
          Toggle("Swipe between tabs", isOn: $swipe)
          Toggle("Two-finger gestures over music", isOn: $trackSwipe)
          ForEach(GestureSlot.allCases, id: \.self) { slot in GesturePicker(slot: slot) }
          Text(
            "Click gestures apply to collapsed playback. Choose Open only on click in General to keep it collapsed until clicked."
          ).font(.caption).foregroundStyle(.secondary)
        }
        Section("Tabs") {
          TabOrderView()
          ForEach(Tab.allCases, id: \.self) { tab in
            Toggle(
              tab.rawValue,
              isOn: Binding(
                get: { session.tabs.contains(tab) },
                set: { show in
                  var excluded = Set(
                    session.hidden.components(separatedBy: ",").filter { !$0.isEmpty })
                  if show {
                    excluded.remove(tab.rawValue)
                  } else if session.tabs.count > 1 {
                    excluded.insert(tab.rawValue)
                  }
                  session.hidden = excluded.sorted().joined(separator: ",")
                })
            ).disabled(session.tabs.count == 1 && session.tabs.contains(tab))
          }
        }
      case .calendar:
        CalendarSettings(agenda: session.store.agenda)
      case .music:
        MusicSettings(player: session.store.player, session: session)
      case .alerts:
        Section("Activities") {
          Toggle("Battery and audio device indicators", isOn: $system)
          Toggle("Notify when charging finishes", isOn: $chargeComplete)
          Toggle("Read AirPods battery levels", isOn: $pods)
          if pods {
            Text(session.store.airPods ?? "Waiting for a connected device with battery data.").font(
              .caption)
          }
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
          Toggle("Incoming call controls", isOn: $calls)
          ForEach(Messenger.allCases, id: \.self) { app in
            BannerToggle(app: app)
          }
          if !AXIsProcessTrusted() {
            Button(
              ControlPermission.broad ? "Open Privacy & Security" : "Open Accessibility settings"
            ) {
              ControlPermission.openSettings()
            }
          }
        }
      case .storage:
        Section("Local storage") {
          Toggle("Collect new screenshots on the Shelf", isOn: $screenshots)
          Toggle("Clipboard history in memory", isOn: $history.enabled)
          Picker("Clear unpinned Tray items", selection: $cleanup) {
            Text("Manually").tag(0)
            Text("After 1 hour").tag(1)
            Text("After 1 day").tag(24)
            Text("After 1 week").tag(168)
          }
          Button("Show local files") { NSWorkspace.shared.open(session.store.root) }
        }
      }
    }.formStyle(.grouped)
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

struct CalendarSettings: View {
  let agenda: Agenda
  @AppStorage("calendarID") var selected = ""
  var body: some View {
    Section("Calendar and Reminders") {
      if agenda.calendars.isEmpty {
        Button("Connect Apple Calendar") { agenda.refreshCalendar(request: true) }
      } else {
        Picker("Calendar", selection: $selected) {
          Text("All calendars").tag("")
          ForEach(agenda.calendars, id: \.calendarIdentifier) { calendar in
            Text(calendar.source.title + " · " + calendar.title).tag(calendar.calendarIdentifier)
          }
        }.onChange(of: selected) { _, _ in agenda.refreshCalendar() }
      }
      Button("Add Google Calendar via Internet Accounts…") {
        NSWorkspace.shared.open(
          URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")!)
      }
      Toggle(
        "Show Apple Reminders in Today",
        isOn: Binding(
          get: { agenda.usesReminders },
          set: { on in
            agenda.usesReminders = on
            UserDefaults.standard.set(on, forKey: "reminders")
            agenda.refreshReminders(request: on)
          }))
      Text(
        "The list button in Today switches between local tasks and Apple Reminders. New reminders go to your default list."
      ).font(.caption).foregroundStyle(.secondary)
    }
  }
}

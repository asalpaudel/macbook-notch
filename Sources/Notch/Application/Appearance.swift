import SwiftUI

enum IslandLayout: String, CaseIterable, Codable {
  case minimal = "Minimal"
  case standard = "Standard"
  case expanded = "Expanded"
  var width: Double {
    switch self {
    case .minimal: 184
    case .standard: 184
    case .expanded: 214
    }
  }
  var height: Double {
    switch self {
    case .minimal: 33
    case .standard: 33
    case .expanded: 40
    }
  }
}
enum WaveStyle: String, CaseIterable, Codable {
  case bars = "Bars"
  case dots = "Dots"
  case line = "Line"
}
enum Accent: String, CaseIterable, Codable {
  case artwork = "Artwork"
  case wallpaper = "Wallpaper"
  case sky = "Sky"
  case mint = "Mint"
  case rose = "Rose"
  case amber = "Amber"
  case violet = "Violet"
  var color: Color {
    switch self {
    case .artwork: .peach
    case .sky, .wallpaper: .sky
    case .mint: .mint
    case .rose: .pink
    case .amber: .sun
    case .violet: Color(0xb19aff)
    }
  }
}
struct Appearance: Codable, Equatable {
  var layout = IslandLayout.standard
  var width = 184.0, height = 33.0
  var playbackWidth: Double { width + (layout == .minimal ? 50 : 72) }
  var speed = 1.0, bounce = 0.09
  var wave = WaveStyle.bars
  var accent = Accent.artwork
  var fullScreen = false
  mutating func preset(_ value: IslandLayout) {
    layout = value
    width = value.width
    height = value.height
  }
  static func load(_ id: String, defaults: UserDefaults = .standard) -> Self {
    if let data = defaults.data(forKey: "look." + id),
      let value = try? JSONDecoder().decode(Self.self, from: data)
    {
      return value
    }
    var value = Self()
    value.fullScreen = defaults.bool(forKey: "fullScreen")
    if defaults.bool(forKey: "compact") { value.preset(.minimal) }
    return value
  }
  func save(_ id: String, defaults: UserDefaults = .standard) {
    defaults.set(try? JSONEncoder().encode(self), forKey: "look." + id)
  }
}
extension NSScreen {
  var displayID: CGDirectDisplayID {
    (deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
  }
  var profileID: String {
    guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else {
      return localizedName
    }
    return CFUUIDCreateString(nil, uuid) as String
  }
}

struct AppearanceControls: View {
  @Bindable var session: Session
  let reposition: () -> Void
  @AppStorage("display") var display = ""
  @AppStorage(OverlayGroup.preference) private var keepVisible = true
  var body: some View {
    LayoutEditor(session: session)
    Section("Display") {
      Picker("Show notch on", selection: $display) {
        Text("Automatic").tag("")
        ForEach(NSScreen.screens, id: \.profileID) { screen in
          Text(screen.localizedName).tag(screen.profileID)
        }
      }.onChange(of: display) { _, _ in reposition() }
      Text("Appearance is saved separately for each display.").font(.caption).foregroundStyle(
        .secondary)
      Toggle("Keep notch visible when switching Spaces", isOn: $keepVisible)
        .onChange(of: keepVisible) { _, _ in reposition() }
        .help(
          "Uses an optional macOS window grouping API. Turn off to use standard window behavior.")
      Toggle("Hide over full-screen windows", isOn: $session.look.fullScreen)
    }
    Section("Appearance") {
      Picker(
        "Layout", selection: Binding(get: { session.look.layout }, set: { session.look.preset($0) })
      ) {
        ForEach(IslandLayout.allCases, id: \.self) { Text($0.rawValue) }
      }.pickerStyle(.segmented)
      Slider(value: $session.look.width, in: 184...288, step: 2) {
        Text("Width · \(Int(session.look.width))")
      }
      Slider(value: $session.look.height, in: 33...50, step: 1) {
        Text("Extra panel height · \(Int(session.look.height)-33)")
      }
      Picker("Waveform", selection: $session.look.wave) {
        ForEach(WaveStyle.allCases, id: \.self) { Text($0.rawValue) }
      }
      Picker("Accent", selection: $session.look.accent) {
        ForEach(Accent.allCases, id: \.self) { c in
          Label(c.rawValue, systemImage: "circle.fill").foregroundStyle(c.color).tag(c)
        }
      }
      .onChange(of: session.look.accent) { _, _ in reposition() }
      Picker(
        "Motion",
        selection: Binding(
          get: {
            MotionPreset.allCases.first {
              $0.values.speed == session.look.speed && $0.values.bounce == session.look.bounce
            }?.rawValue ?? "Custom"
          },
          set: { value in
            guard let preset = MotionPreset(rawValue: value) else { return }
            var copy = session.look
            (copy.speed, copy.bounce) = preset.values
            session.look = copy
          })
      ) {
        ForEach(MotionPreset.allCases, id: \.self) { Text($0.rawValue).tag($0.rawValue) }
        Text("Custom").tag("Custom").disabled(true)
      }
      DisclosureGroup("Fine-tune motion") {
        Slider(value: $session.look.speed, in: 0.6...1.8, step: 0.1) {
          Text("Speed · \(session.look.speed,specifier:"%.1f")×")
        }
        Slider(value: $session.look.bounce, in: 0...0.35, step: 0.01) {
          Text("Bounce · \(Int(session.look.bounce*100))%")
        }
      }
      Button("Reset this display") { session.look = Appearance() }
    }
    AppRuleEditor(session: session)
  }
}

struct IslandPreview: View {
  @Bindable var session: Session
  var look: Appearance { session.look }
  @State private var expanded = false
  @Environment(\.accessibilityReduceMotion) var reduced
  var body: some View {
    let w = expanded ? 376 : look.playbackWidth
    let h = expanded ? 94 + look.height - 33 : 35
    let color = session.store.player.tint
    ZStack(alignment: .top) {
      LinearGradient(
        colors: [Color(0x13192e), Color(0x33436b), color.opacity(0.55)], startPoint: .topLeading,
        endPoint: .bottomTrailing)
      Outline(w: w, h: h).fill(.black)
      HStack {
        PreviewSlot(kind: $session.leftWidget, store: session.store) {
          RoundedRectangle(cornerRadius: 6).fill(color.gradient).frame(width: 22, height: 22)
            .overlay { glyph("music.note", 12, .black) }
        }
        Spacer()
        PreviewSlot(kind: $session.rightWidget, store: session.store) {
          HStack(spacing: 2) {
            ForEach(0..<6) { i in
              Capsule().fill(color).frame(
                width: 3,
                height: look.wave == .dots ? 3 : look.wave == .line ? 6 : [6, 11, 18, 9, 14, 7][i])
            }
          }
        }
      }.frame(width: w - 12, height: 35)
      if expanded {
        HStack {
          VStack(alignment: .leading) {
            line("Amber Skies", 15, .semibold)
            line("June Vale", 12, .regular, .ash)
          }
          Spacer()
          glyph("backward.fill", 16)
          glyph("pause.fill", 20).padding(.horizontal, 8)
          glyph("forward.fill", 16)
        }.frame(width: 330).offset(y: 48)
      }
      Text("Hover to preview").font(.caption).foregroundStyle(.white.opacity(0.85)).offset(y: 119)
    }.frame(height: 146).clipShape(RoundedRectangle(cornerRadius: 14))
      .animation(
        reduced ? nil : .spring(duration: 0.36 / look.speed, bounce: look.bounce), value: expanded
      )
      .onHover { expanded = $0 }
  }
}

enum IslandAction: String, CaseIterable {
  case open = "Open notch"
  case music = "Show music"
  case toggle = "Play or pause"
  case next = "Next track"
  case previous = "Previous track"
  case note = "New note"
  case search = "Command palette"
  case timers = "Timers"
  case left = "Next tab"
  case right = "Previous tab"
  case none = "Do nothing"
}
enum GestureSlot: String, CaseIterable {
  case tap = "Click"
  case double = "Double-click"
  case left = "Swipe left"
  case right = "Swipe right"
  var key: String { "gesture." + rawValue }
  var standard: IslandAction {
    switch self {
    case .tap: .open
    case .double: .toggle
    case .left: .next
    case .right: .previous
    }
  }
  var action: IslandAction {
    IslandAction(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? standard
  }
}
struct GesturePicker: View {
  let slot: GestureSlot
  @AppStorage var choice: String
  init(slot: GestureSlot) {
    self.slot = slot
    _choice = AppStorage(wrappedValue: slot.standard.rawValue, slot.key)
  }
  var body: some View {
    Picker(slot.rawValue, selection: $choice) {
      ForEach(IslandAction.allCases, id: \.self) { Text($0.rawValue).tag($0.rawValue) }
    }
  }
}
extension Session {
  func perform(_ action: IslandAction) {
    switch action {
    case .open: open()
    case .music: open(.music)
    case .toggle: store.player.refresh(.toggle)
    case .next: store.player.refresh(.next)
    case .previous: store.player.refresh(.previous)
    case .note: newNote()
    case .search: tools(.palette)
    case .timers: tools(.timers)
    case .left: adjacent(1)
    case .right: adjacent(-1)
    case .none: break
    }
  }
}

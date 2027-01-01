import SwiftUI

enum MotionPreset: String, CaseIterable {
  case subtle = "Subtle"
  case responsive = "Responsive"
  case springy = "Springy"
  var values: (speed: Double, bounce: Double) {
    switch self {
    case .subtle: (0.85, 0)
    case .responsive: (1.2, 0.07)
    case .springy: (1, 0.27)
    }
  }
}

enum AppRule: String, CaseIterable {
  case normal = "Default"
  case quiet = "Minimal"
  case click = "Click only"
  case hidden = "Hide"
}
struct AppRuleEditor: View {
  let session: Session
  @State private var error = false
  var body: some View {
    Section("Per-app behavior") {
      ForEach(session.rules.keys.sorted(), id: \.self) { id in
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        Picker(
          selection: Binding(get: { session.rule(for: id) }, set: { session.setRule($0, for: id) })
        ) {
          ForEach(AppRule.allCases, id: \.self) { Text($0.rawValue) }
        } label: {
          Text(url?.deletingPathExtension().lastPathComponent ?? id).lineLimit(1)
        }
      }
      Button("Choose application…") {
        let picker = NSOpenPanel()
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        picker.allowedContentTypes = [.application]
        guard picker.runModal() == .OK else { return }
        guard let url = picker.url, let id = Bundle(url: url)?.bundleIdentifier,
          id != Bundle.main.bundleIdentifier
        else {
          error = true
          return
        }
        error = false
        if session.rule(for: id) == .normal { session.setRule(.click, for: id) }
      }
      if error { Text("Choose another application.").foregroundStyle(.secondary) }
      Text(
        "Minimal hides compact widgets. Click only disables hover. Hide keeps the notch out of view. Choose Default to remove a rule."
      ).font(.caption).foregroundStyle(.secondary)
    }
  }
}

extension Session {
  func rule(for id: String) -> AppRule { AppRule(rawValue: rules[id] ?? "") ?? .normal }
  func setRule(_ value: AppRule, for id: String) {
    rules[id] = value == .normal ? nil : value.rawValue
    UserDefaults.standard.set(rules, forKey: "appRules")
    ruleChanged?()
  }
  func updateWallpaper(_ screen: NSScreen) {
    guard look.accent == .wallpaper else {
      wallpaperURL = nil
      return
    }
    let url = NSWorkspace.shared.desktopImageURL(for: screen)
    guard url != wallpaperURL else { return }
    wallpaperURL = url
    store.player.wallpaperTint = .sky
    guard let url, url.isFileURL else { return }
    DispatchQueue.global(qos: .utility).async { [weak self] in
      guard (try? url.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal) == true,
        let source = CGImageSourceCreateWithURL(url as CFURL, nil),
        let image = CGImageSourceCreateThumbnailAtIndex(
          source, 0,
          [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 32,
          ] as CFDictionary)
      else { return }
      DispatchQueue.main.async {
        guard let self, self.wallpaperURL == url, self.look.accent == .wallpaper else { return }
        self.store.player.wallpaperTint = ArtworkColor.tint(NSImage(cgImage: image, size: .zero))
      }
    }
  }
}
struct LayoutEditor: View {
  let session: Session
  @State private var section = 0
  var body: some View {
    Section("Notch editor") {
      Picker("Edit", selection: $section) {
        Text("Widgets").tag(0)
        Text("Gestures").tag(1)
        Text("Shortcuts").tag(2)
      }.labelsHidden().pickerStyle(.segmented)
      switch section {
      case 0:
        HStack(spacing: 5) {
          ForEach(WingWidget.allCases, id: \.self) { kind in
            VStack(spacing: 5) {
              Image(systemName: kind.symbol).font(.title3).foregroundStyle(.tint)
              Text(kind.rawValue).font(.caption).lineLimit(1)
            }.padding(.vertical, 9).frame(maxWidth: .infinity)
              .background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
              .draggable("widget:" + kind.rawValue)
          }
        }
        Text("Drag a widget onto either side of the preview or use the menus below.").font(.caption)
          .foregroundStyle(.secondary)
        WidgetPreferences(session: session)
      case 1:
        ForEach(GestureSlot.allCases, id: \.self) { GesturePicker(slot: $0) }
      default:
        TabOrderView()
        Text("⌘1 through ⌘5 follow the order of visible tabs. ⌘K opens Quick actions.").font(
          .caption
        ).foregroundStyle(.secondary)
      }
    }
  }
}
extension WingWidget {
  var symbol: String {
    switch self {
    case .automatic: "waveform"
    case .battery: "battery.75percent"
    case .clock: "clock"
    case .tasks: "checkmark.circle"
    case .tray: "tray"
    case .silent: "eye.slash"
    }
  }
}
struct PreviewSlot<Content: View>: View {
  @Binding var kind: WingWidget
  let store: Store
  @ViewBuilder let content: () -> Content
  @State private var targeted = false
  var body: some View {
    WingContent(kind: kind, store: store, fallback: content)
      .frame(width: 56, height: 30)
      .background(
        targeted ? Color.accentColor.opacity(0.55) : .clear, in: RoundedRectangle(cornerRadius: 8)
      )
      .contentShape(Rectangle())
      .dropDestination(for: String.self) { values, _ in
        guard let value = values.first,
          let widget = WingWidget.allCases.first(where: { "widget:" + $0.rawValue == value })
        else { return false }
        kind = widget
        return true
      } isTargeted: {
        targeted = $0
      }
  }
}

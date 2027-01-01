import ServiceManagement
import SwiftUI

extension Tab {
  static func ordered(_ raw: String) -> [Tab] {
    var seen = Set<Tab>()
    let saved = raw.split(separator: ",").compactMap { Tab(rawValue: String($0)) }
    return (saved + allCases).filter { seen.insert($0).inserted }
  }
}
struct TabOrderView: View {
  @AppStorage("tabOrder") var value = ""

  var body: some View {
    let tabs = Tab.ordered(value)
    VStack(alignment: .leading) {
      Text("Drag to reorder tabs").font(.caption).foregroundStyle(.secondary)
      HStack(spacing: 4) {
        ForEach(tabs, id: \.self) { tab in
          VStack {
            Image(systemName: tab.icon)
            Text(tab.rawValue).font(.caption)
          }
          .frame(maxWidth: .infinity).padding(.vertical, 7)
          .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
          .draggable(tab.rawValue)
          .dropDestination(for: String.self) { items, _ in
            guard let raw = items.first, let from = Tab(rawValue: raw),
              let i = tabs.firstIndex(of: from), let j = tabs.firstIndex(of: tab), i != j
            else { return false }
            var reordered = tabs
            reordered.remove(at: i)
            reordered.insert(from, at: j)
            value = reordered.map(\.rawValue).joined(separator: ",")
            return true
          }
        }
      }
      Button("Restore default order") { value = "" }.controlSize(.small)
    }
  }
}
enum LoginItem {
  static func change(_ on: Bool) -> String? {
    do {
      if on && SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
      if !on && SMAppService.mainApp.status != .notRegistered {
        try SMAppService.mainApp.unregister()
      }
      if SMAppService.mainApp.status == .requiresApproval {
        return "Allow MacBook Notch in System Settings → Login Items."
      }
      return nil
    } catch { return error.localizedDescription }
  }
}
struct LoginControl: View {
  @State private var active = SMAppService.mainApp.status == .enabled
  @State private var error: String?
  var body: some View {
    Toggle(
      "Launch at login",
      isOn: Binding(
        get: { active },
        set: { enabled in
          error = LoginItem.change(enabled)
          active = SMAppService.mainApp.status == .enabled
        })
    ).onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
    ) { _ in active = SMAppService.mainApp.status == .enabled }
    if let error { Text(error).font(.caption).foregroundStyle(.secondary) }
    if !active { Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() } }
  }
}

enum Fullscreen {
  static func covers(_ window: CGRect, screen: CGRect) -> Bool {
    abs(window.width - screen.width) < 2 && abs(window.height - screen.height) < 2
      && abs(window.minX - screen.minX) < 2 && abs(window.minY - screen.minY) < 2
  }
  static func active(on frame: CGRect) -> Bool {
    guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid(),
      let main = NSScreen.screens.first,
      let windows = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    else { return false }
    let target = CGRect(
      x: frame.minX, y: main.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
    return windows.contains { w in
      guard w[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier,
        w[kCGWindowLayer as String] as? Int == 0,
        let values = w[kCGWindowBounds as String] as? [String: Any],
        let rect = CGRect(dictionaryRepresentation: values as CFDictionary)
      else { return false }
      return covers(rect, screen: target)
    }
  }
}

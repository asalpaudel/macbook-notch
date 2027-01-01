import AppKit
import ApplicationServices

enum Messenger: String, CaseIterable {
  case messages = "Messages"
  case slack = "Slack"
  case whatsapp = "WhatsApp"
  case telegram = "Telegram"
  var identifier: String {
    switch self {
    case .messages: "com.apple.MobileSMS"
    case .slack: "com.tinyspeck.slackmacgap"
    case .whatsapp: "net.whatsapp.WhatsApp"
    case .telegram: "ru.keepcoder.Telegram"
    }
  }
}
struct Banner: Hashable {
  let app: Messenger
  let title: String
  let body: String

  static func parse(_ strings: [String], allowed: Set<Messenger>) -> Banner? {
    let lines = strings.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter {
      !$0.isEmpty
    }
    guard let first = lines.first,
      let app = allowed.first(where: { $0.rawValue.caseInsensitiveCompare(first) == .orderedSame })
    else { return nil }
    let payload = lines.dropFirst().filter {
      $0.caseInsensitiveCompare(first) != .orderedSame && $0.lowercased() != "now"
    }
    guard let title = payload.first else { return nil }
    return Banner(app: app, title: title, body: payload.dropFirst().joined(separator: " "))
  }
}

final class BannerMonitor {
  private let worker = DispatchQueue(label: "Notch.banners", qos: .utility)
  private var busy = false
  private var visible = Set<Banner>()
  func check(_ store: Store) {
    let prefs = UserDefaults.standard
    let allowed = Set(Messenger.allCases.filter { prefs.bool(forKey: "banner." + $0.rawValue) })
    let calls = prefs.bool(forKey: "calls")
    if !calls || !AXIsProcessTrusted() { store.call = nil }
    guard !busy else { return }
    guard !allowed.isEmpty || calls, AXIsProcessTrusted(),
      let process = NSRunningApplication.runningApplications(
        withBundleIdentifier: "com.apple.notificationcenterui"
      ).first
    else {
      store.call = nil
      return
    }
    busy = true
    worker.async {
      let app = AXUIElementCreateApplication(process.processIdentifier)
      AXUIElementSetMessagingTimeout(app, 0.15)
      let windows = Self.read(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
      var call: IncomingCall?
      var results = Set<Banner>()
      var actions = [Banner: () -> Void]()
      for win in windows.prefix(6) {
        guard let attr = Self.read(win, kAXSizeAttribute), CFGetTypeID(attr) == AXValueGetTypeID()
        else { continue }
        var size = CGSize.zero
        guard AXValueGetValue(attr as! AXValue, .cgSize, &size), size.width < 520, size.height < 300
        else { continue }
        if calls, call == nil { call = IncomingCall.find(win) }
        var flat = [String]()
        Self.labels(win, depth: 0, into: &flat)
        if let b = Banner.parse(flat, allowed: allowed) {
          results.insert(b)
          if let button = Self.closeButton(win, depth: 0) {
            actions[b] = {
              self.worker.async {
                var labels = [String]()
                Self.labels(win, depth: 0, into: &labels)
                guard Banner.parse(labels, allowed: allowed) == b,
                  let current = Self.closeButton(win, depth: 0), CFEqual(button, current)
                else { return }
                AXUIElementPerformAction(button, kAXPressAction as CFString)
              }
            }
          }
        }
      }
      let found = results
      let buttons = actions
      let incoming = call
      DispatchQueue.main.async {
        self.busy = false
        if prefs.bool(forKey: "calls") { store.call = incoming }
        defer { self.visible = found }
        guard let next = found.subtracting(self.visible).first,
          prefs.bool(forKey: "banner." + next.app.rawValue)
        else { return }
        store.show(
          .init(
            title: next.title, text: next.body, tab: .today, sender: next.app.rawValue,
            messenger: next.app, closeBanner: buttons[next]))
      }
    }
  }
  private static func closeButton(_ element: AXUIElement, depth: Int) -> AXUIElement? {
    guard depth < 10 else { return nil }
    if read(element, kAXRoleAttribute) as? String == kAXButtonRole {
      for field in [kAXDescriptionAttribute, kAXTitleAttribute] {
        if let text = read(element, field) as? String,
          ["close", "dismiss"].contains(text.lowercased())
        {
          return element
        }
      }
    }
    if let children = read(element, kAXChildrenAttribute) as? [AXUIElement] {
      for child in children.prefix(16) {
        if let match = closeButton(child, depth: depth + 1) { return match }
      }
    }
    return nil
  }
  static func read(_ el: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, key as CFString, &value) == .success else { return nil }
    return value
  }
  private static func labels(_ el: AXUIElement, depth: Int, into lines: inout [String]) {
    guard depth < 10, lines.count < 12 else { return }
    let role = read(el, kAXRoleAttribute) as? String
    if role == kAXStaticTextRole, let text = read(el, kAXValueAttribute) as? String {
      lines.append(text)
    }
    if role == kAXImageRole, let text = read(el, kAXDescriptionAttribute) as? String,
      Messenger.allCases.contains(where: { $0.rawValue == text })
    {
      lines.append(text)
    }
    if let kids = read(el, kAXChildrenAttribute) as? [AXUIElement] {
      for child in kids.prefix(16) { labels(child, depth: depth + 1, into: &lines) }
    }
  }
}

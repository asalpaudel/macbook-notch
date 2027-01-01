import ApplicationServices
import SwiftUI

struct IncomingCall {
  let window: AXUIElement
  let answer: AXUIElement
  let decline: AXUIElement
  static func valid(labels: [String]) -> Bool {
    labels.contains { label in
      let lower = label.lowercased()
      return lower.contains("incoming call") || lower.contains("incoming facetime")
        || lower.contains("facetime audio") || lower.contains("facetime video")
        || lower == "facetime" || lower == "iphone cellular call"
    }
  }
  static func find(_ window: AXUIElement) -> IncomingCall? {
    var labels = [String]()
    var buttons = [String: AXUIElement]()
    var budget = 90
    func walk(_ element: AXUIElement, _ depth: Int) {
      guard budget > 0, depth < 10 else { return }
      budget -= 1
      let role = BannerMonitor.read(element, kAXRoleAttribute) as? String
      if role == kAXButtonRole || role == kAXStaticTextRole || role == kAXImageRole {
        for key in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] {
          guard let label = BannerMonitor.read(element, key) as? String, !label.isEmpty else {
            continue
          }
          if role == kAXButtonRole {
            buttons[label.lowercased()] = element
          } else {
            labels.append(label)
          }
        }
      }
      if let children = BannerMonitor.read(element, kAXChildrenAttribute) as? [AXUIElement] {
        for child in children.prefix(20) { walk(child, depth + 1) }
      }
    }
    walk(window, 0)
    guard valid(labels: labels),
      let answer = buttons["accept"] ?? buttons["answer"] ?? buttons["accept call"],
      let decline = buttons["decline"] ?? buttons["decline call"]
    else { return nil }
    return .init(window: window, answer: answer, decline: decline)
  }
  func respond(_ accept: Bool) {
    DispatchQueue.global(qos: .userInitiated).async {
      guard UserDefaults.standard.bool(forKey: "calls"), let current = Self.find(window),
        CFEqual(current.answer, answer), CFEqual(current.decline, decline)
      else { return }
      AXUIElementPerformAction(accept ? answer : decline, kAXPressAction as CFString)
    }
  }
}
struct CallControls: View {
  let call: IncomingCall
  var body: some View {
    ZStack {
      glyph("phone.fill", 15, .leaf).at(30, 18)
      line("Incoming call", 14, .medium).left(20, 55, 135)
      chip("Decline", 83, .red) { call.respond(false) }.at(202, 55)
      chip("Answer", 83, .leaf) { call.respond(true) }.at(299, 55)
    }
  }
}

import SwiftUI

enum Surface: Hashable {
  case compact
  case tab(Tab)
  case drop, timer, alert
  case hud(HUD)
}
@Observable final class Session {
  let store: Store
  var tab: Tab = .music
  var opened = false
  var dropping = false
  var air = false
  var focus = false
  var dropCount = 1
  var noteID: UUID?
  var selectedFile: UUID?
  var large = false
  var held = false
  var editing = false
  var inDialog = false
  var hideMessage = false
  var scale: CGFloat = 1
  @ObservationIgnored var dismiss: (() -> Void)?
  @ObservationIgnored var takeFocus: (() -> Void)?
  @ObservationIgnored var toggleBasket: (() -> Void)?
  init(_ store: Store) { self.store = store }
  var surface: Surface {
    if dropping { return .drop }
    if opened { return focus && store.activeTimer ? .timer : .tab(tab) }
    if store.notice != nil { return .alert }
    if let h = store.hud { return .hud(h) }
    return .compact
  }
  var banner: Bool { opened && !dropping && store.notice != nil }
  var privateAlert: Bool { hideMessage && !store.revealed }
  var size: CGSize {
    var w: CGFloat = 460
    var h: CGFloat = 253
    switch surface {
    case .compact:
      if store.activeTimer {
        w = 332
        h = 35
      } else if store.player.track?.playing == true {
        w = 256
        h = 35
      } else {
        w = 184
        h = 33
      }
    case .tab(.music): h = store.player.track == nil ? 182 : 231
    case .tab(.shelf): h = 230
    case .tab(.notes): h = large && noteID != nil ? 395 : 253
    case .tab: break
    case .drop: h = 204
    case .timer:
      w = 360
      h = 164
    case .alert:
      w = 400
      h = privateAlert ? 96 : 136
    case .hud(.volume):
      w = 312
      h = 64
    case .hud(.output):
      w = 360
      h = 76
    case .hud(.charge):
      w = 376
      h = 39
    }
    return CGSize(width: w, height: h + (banner ? 45 : 0))
  }
  func open(_ which: Tab? = nil) {
    if let which {
      tab = which
      editing = false
    }
    opened = true
    focus = false
  }
  func close() {
    opened = false
    focus = false
    editing = false
    held = false
    dropping = false
    store.flush()
    dismiss?()
  }
  func newNote(_ text: String = "") {
    let note = Note(body: text)
    store.data.notes.insert(note, at: 0)
    open(.notes)
    noteID = note.id
    editing = true
    takeFocus?()
  }
  func adjacent(_ direction: Int) {
    guard let index = Tab.allCases.firstIndex(of: tab) else { return }
    let all = Tab.allCases
    open(all[(index + direction + all.count) % all.count])
  }
  func action(_ n: Notice) {
    if privateAlert {
      store.show(n)
      store.revealed = true
      return
    }
    store.notice = nil
    if let app = n.messenger ?? (n.isSample ? .messages : nil) {
      if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.identifier) {
        NSWorkspace.shared.open(url)
      }
      close()
    } else {
      open(n.tab)
    }
  }
  func choose(_ handler: @escaping ([URL]) -> Void) {
    let picker = NSOpenPanel()
    picker.allowsMultipleSelection = true
    picker.canChooseDirectories = true
    inDialog = true
    NSApp.activate(ignoringOtherApps: true)
    picker.begin { result in
      self.inDialog = false
      if result == .OK { handler(picker.urls) }
      self.takeFocus?()
    }
  }
}

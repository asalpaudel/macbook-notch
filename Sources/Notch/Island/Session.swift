import SwiftUI

enum Surface: Hashable {
  case compact, call
  case tools(ToolPage)
  case tab(Tab)
  case drop, timer, alert
  case hud(HUD)
}
@Observable final class Session {
  let store: Store
  let levelKeys = LevelKeys()
  var tab: Tab = .music
  var opened = false { didSet { if opened && !oldValue { wake?() } } }
  @ObservationIgnored var wake: (() -> Void)?
  var idling = false
  var liveLyrics = UserDefaults.standard.bool(forKey: "compactLyrics") {
    didSet { UserDefaults.standard.set(liveLyrics, forKey: "compactLyrics") }
  }
  var canShowLine: Bool {
    liveLyrics && !suspended && !quiet && surface == .compact && levelKeys.reading == nil
      && store.jobs.current == nil && !store.activeTimer && store.timers.isEmpty
      && store.developer.active == nil && store.player.track?.playing == true
  }
  var showLine: Bool { canShowLine && !store.player.lyrics.isEmpty }
  var quiet = false
  var suspended = false
  var rules = UserDefaults.standard.dictionary(forKey: "appRules") as? [String: String] ?? [:]
  @ObservationIgnored var ruleChanged: (() -> Void)?
  @ObservationIgnored var wallpaperURL: URL?
  var profileID = ""
  var look = Appearance() {
    didSet {
      if !profileID.isEmpty { look.save(profileID) }
      store.player.accent = look.accent
      store.player.wave = look.wave
    }
  }
  var compact: Bool {
    get { look.layout == .minimal }
    set { look.preset(newValue ? .minimal : .standard) }
  }
  var hidden = UserDefaults.standard.string(forKey: "hiddenTabs") ?? "" {
    didSet {
      UserDefaults.standard.set(hidden, forKey: "hiddenTabs")
      if !tabs.contains(tab) {
        open(tabs.first)
        close()
      }
    }
  }
  var tabs: [Tab] { visibleTabs(UserDefaults.standard.string(forKey: "tabOrder") ?? "") }
  func visibleTabs(_ order: String) -> [Tab] {
    let excluded = Set(hidden.components(separatedBy: ","))
    let result = Tab.ordered(order).filter { !excluded.contains($0.rawValue) }
    return result.isEmpty ? [.music] : result
  }
  var script: String?
  var leftWidget =
    WingWidget(rawValue: UserDefaults.standard.string(forKey: "leftWing") ?? "") ?? .automatic
  { didSet { UserDefaults.standard.set(leftWidget.rawValue, forKey: "leftWing") } }
  var rightWidget =
    WingWidget(rawValue: UserDefaults.standard.string(forKey: "rightWing") ?? "") ?? .automatic
  { didSet { UserDefaults.standard.set(rightWidget.rawValue, forKey: "rightWing") } }
  var toolPage: ToolPage? {
    didSet {
      if toolPage != .prompt { script = nil }
      if toolPage != .files { dropItems = [] }
    }
  }
  func tools(_ page: ToolPage) {
    open()
    vault.clear()
    toolPage = page
    held = true
    editing = page == .palette
    takeFocus?()
  }
  var musicExtra: MusicExtra?
  var visibleMusicExtra: MusicExtra? {
    if musicExtra == .queue && store.player.queueSource == nil { return nil }
    return musicExtra
  }
  var dropping = false
  var target = DropTarget.shelf
  var dropItems: [URL] = []
  var focus = false
  var dropCount = 1
  let stickies = Stickies()
  let vault = NoteVault()
  var noteID: UUID? { didSet { if oldValue != noteID { vault.clear() } } }
  var selectedFile: UUID?
  var large = false
  var held = false
  var editing = false
  var inDialog = false
  var hideMessage = false
  var barHeight: CGFloat?
  var scale: CGFloat = 1
  var showsWave: Bool {
    if surface == .tab(.music) { return true }
    return !quiet && rightWidget == .automatic && surface == .compact && store.jobs.current == nil
      && store.developer.active == nil && !store.activeTimer && store.timers.isEmpty
  }
  var inMenuBar: Bool {
    switch surface {
    case .compact, .hud(.charge): return !showLine
    default: return false
    }
  }
  var compactHeight: CGFloat? { barHeight.map { $0 / scale } }
  @ObservationIgnored var dismiss: (() -> Void)?
  @ObservationIgnored var takeFocus: (() -> Void)?
  @ObservationIgnored var toggleBasket: (() -> Void)?
  init(_ store: Store) {
    self.store = store
    if !tabs.contains(tab) { tab = tabs[0] }
  }
  var surface: Surface {
    if dropping { return .drop }
    if store.expandedNotice, store.notice != nil { return .alert }
    if opened, let toolPage { return .tools(toolPage) }
    if opened { return focus && store.activeTimer ? .timer : .tab(tab) }
    if levelKeys.reading != nil { return .compact }
    if store.call != nil { return .call }
    if store.notice != nil { return .alert }
    if let h = store.hud { return .hud(h) }
    return .compact
  }
  var banner: Bool { opened && !dropping && !store.expandedNotice && store.notice != nil }
  var privateAlert: Bool { hideMessage && !store.revealed }
  var size: CGSize {
    var w: CGFloat = 460
    var h: CGFloat = 253
    switch surface {
    case .tools: h = 311
    case .call:
      w = 365
      h = 89
    case .compact:
      if store.jobs.current != nil || store.developer.active != nil {
        w = 310
        h = 36
      } else if store.activeTimer || !store.timers.isEmpty {
        w = 332
        h = 35
      } else if store.player.track?.playing == true {
        w = look.playbackWidth
        h = 35
      } else {
        w = 184
        h = 33
      }
      if ![WingWidget.automatic, .silent].contains(leftWidget)
        || ![WingWidget.automatic, .silent].contains(rightWidget)
      {
        w = max(w, 310)
      }
      if quiet { w = 184 }
      if levelKeys.reading != nil { w = max(w, 372) }
      w = max(w, look.width)
      h = max(h, look.height)
    case .tab(.music):
      if store.player.track == nil {
        h = 182
      } else {
        switch visibleMusicExtra {
        case .queue:
          h = store.player.source == .spotify && !store.player.spotifyLogin.connected ? 342 : 398
        case .lyrics: h = 342
        case nil: h = 231
        }
      }
    case .tab(.shelf): h = 230
    case .tab(.notes): h = large && noteID != nil ? 395 : 253
    case .tab: break
    case .drop: h = 204
    case .timer:
      w = 360
      h = 164
    case .alert:
      w = 400
      h = privateAlert ? 96 : (store.expandedNotice ? 226 : 136)
    case .hud(.output):
      w = 360
      h = 76
    case .hud(.charge):
      w = 376
      h = 39
    }
    if let compactHeight {
      switch surface {
      case .compact, .hud(.charge): h = compactHeight
      case .tab, .tools: h += max(0, look.height - 33)
      default: break
      }
    }
    if showLine {
      w = max(356, w)
      h += 28
    }
    return CGSize(width: w, height: h + (banner ? 45 : 0))
  }
  func open(_ which: Tab? = nil) {
    toolPage = nil
    if let which {
      if which != .notes { vault.clear() }
      tab = which
      editing = false
    }
    opened = true
    focus = false
  }
  func close() {
    vault.clear()
    if store.expandedNotice { store.notice = nil }
    toolPage = nil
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
    guard let index = tabs.firstIndex(of: tab) else {
      open(tabs.first)
      return
    }
    let all = tabs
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

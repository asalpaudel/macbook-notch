import Foundation
import Observation

@Observable final class Store {
  let root: URL
  var data = Library() { didSet { saveSoon() } }
  var saveError = false
  var dirty = false
  let mixer = AudioMixer()
  let recording = Recording()
  let developer = DeveloperActivity()
  var battery: Int?
  var airPods: String?
  var call: IncomingCall?
  let jobs = Transfers()
  let player = Player()
  let history: ClipboardHistory
  let agenda = Agenda()
  var expandedNotice = false
  var notice: Notice? { didSet { if notice?.id != oldValue?.id { expandedNotice = false } } }
  func expandNotice() {
    hide?.cancel()
    expandedNotice = true
  }
  func dismissNotice() {
    notice?.closeBanner?()
    notice = nil
  }
  var hud: HUD?
  var revealed = false
  var focusNow = Date()
  var activeTimer: Bool { data.end != nil || data.paused != nil }
  @ObservationIgnored private var pending: DispatchWorkItem?
  @ObservationIgnored private var hide: DispatchWorkItem?
  @ObservationIgnored private var hideHUD: DispatchWorkItem?
  @ObservationIgnored var onTimerEnd: (() -> Void)?
  @ObservationIgnored private var damaged = false
  init(folder: URL? = nil) {
    history = ClipboardHistory(start: folder == nil)
    root = folder ?? URL.applicationSupportDirectory.appending(path: "MacBook Notch")
    do {
      try FileManager.default.createDirectory(
        at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      let file = root.appending(path: "library.json")
      if FileManager.default.fileExists(atPath: file.path) {
        data = try JSONDecoder().decode(Library.self, from: Data(contentsOf: file))
      }
    } catch {
      saveError = true
      damaged = true
    }

  }
  func saveSoon() {
    dirty = true
    pending?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.flush() }
    pending = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
  }
  func flush() {
    guard dirty, !damaged else { return }
    do {
      try JSONEncoder().encode(data).write(
        to: root.appending(path: "library.json"), options: .atomic)
      saveError = false
      dirty = false
    } catch { saveError = true }
  }
  func show(_ n: Notice) {
    guard
      n.isSample || n.messenger != nil
        || UserDefaults.standard.object(forKey: "alerts") as? Bool != false
    else {
      return
    }
    notice = n
    revealed = false
    hide?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.notice = nil }
    hide = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
  }
  func flash(_ h: HUD) {
    guard UserDefaults.standard.object(forKey: "system") as? Bool != false else { return }
    hud = h
    hideHUD?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.hud = nil }
    hideHUD = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
  }
  func toggleTimer(minutes: Int) {
    let now = Date()
    focusNow = now
    if let end = data.end {
      data.paused = max(0, end.timeIntervalSince(now))
      data.end = nil
    } else {
      if data.paused == nil { data.duration = minutes * 60 }
      data.end = now.addingTimeInterval(data.paused ?? Double(data.duration))
      data.paused = nil
    }
  }
  func stop() {
    data.end = nil
    data.paused = nil
  }
  func tick(_ now: Date = Date()) {
    if !timers.isEmpty { expire(now) }
    if activeTimer { focusNow = now }
    if let end = data.end, now >= end {
      stop()
      onTimerEnd?()
      show(Notice(title: "Focus complete", text: "Time for a break.", tab: .today))
    }
    if history.enabled { history.readPasteboard() }
  }
}

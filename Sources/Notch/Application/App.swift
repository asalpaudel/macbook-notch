import EventKit
import ServiceManagement
import SwiftUI

@main struct Launch {
  static func main() {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
  }
}
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
  var panel: PanelController!
  var status: NSStatusItem!
  var events: SystemEvents!
  var developer: NSWindow?
  var settings: NSWindow?
  var shortcut: QuickNoteShortcut!
  var screenshots: Screenshots!
  let banners = BannerMonitor()
  var screenshotsActive = false
  var count = 0
  var lastMeeting: Date?
  let prefs = UserDefaults.standard
  var store: Store { panel.session.store }
  func applicationDidFinishLaunching(_ notification: Notification) {
    prefs.register(defaults: [
      "hover": 0.2, "minutes": 25, "alerts": true, "system": true, "trackSwipe": true,
      "swipe": true, "shake": true,
    ])
    guard let screen = screen() else {
      NSApp.terminate(nil)
      return
    }
    panel = PanelController(screen, store: Store())
    events = SystemEvents(store)
    screenshots = Screenshots(store)
    screenshotsActive = prefs.bool(forKey: "screenshots")
    screenshots.enable(screenshotsActive)
    if CommandLine.arguments.contains("--enable-login") {
      let error = LoginItem.change(true)
      print(error ?? "Launch at login enabled: \(SMAppService.mainApp.status == .enabled)")
      fflush(stdout)
    }
    shortcut = QuickNoteShortcut { [weak self] in self?.note() }
    panel.session.hideMessage = prefs.bool(forKey: "private")
    store.onTimerEnd = { [weak self] in self?.panel.session.focus = false }
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    status.button?.image = NSImage(
      systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "MacBook Notch"
    )
    status.button?.toolTip = "MacBook Notch"
    let menu = NSMenu()
    menu.delegate = self
    status.menu = menu
    store.player.refresh()
    store.agenda.refreshCalendar()
    store.agenda.refreshReminders()
    NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main)
    { [weak self] _ in
      self?.store.agenda.refreshCalendar()
      self?.store.agenda.refreshReminders()
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(reposition),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(lock), name: .init("com.apple.screenIsLocked"), object: nil)
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(unlock), name: .init("com.apple.screenIsUnlocked"), object: nil)
    let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
    RunLoop.main.add(timer, forMode: .common)
  }
  func tick() {
    guard !panel.locked else { return }
    count += 1
    store.tick()
    events.sample()
    store.player.spectrum.update(
      prefs.bool(forKey: "spectrum") && store.player.track?.playing == true && panel.active
        && !panel.suppressed)
    if count % 2 == 1 {
      panel.checkFullscreen()
      store.developer.check(store)
    }
    if screenshotsActive != prefs.bool(forKey: "screenshots") {
      screenshotsActive = prefs.bool(forKey: "screenshots")
      screenshots.enable(screenshotsActive)
    }
    if panel.active { banners.check(store) }
    if count % 7 == 1 { store.player.refresh() }
    if count % 60 == 1 {
      store.agenda.refreshCalendar()
      store.agenda.refreshReminders()
      let hours = prefs.integer(forKey: "cleanup")
      if hours > 0 && !store.data.shelf.isEmpty { store.data.prune(Date(), hours: hours) }
      if let m = store.agenda.meeting, lastMeeting != m.start,
        (0...300).contains(m.start.timeIntervalSinceNow)
      {
        lastMeeting = m.start
        store.show(
          .init(
            title: m.title,
            text: "Starts at " + m.start.formatted(date: .omitted, time: .shortened), tab: .today))
      }
    }
  }
  func screen() -> NSScreen? {
    let screens = NSScreen.screens
    if let id = prefs.string(forKey: "display"),
      let saved = screens.first(where: { $0.localizedName == id })
    {
      return saved
    }
    return screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? screens.first
  }
  @objc func reposition() { if let screen = screen() { panel.position(screen) } }
  @objc func lock() {
    store.player.spectrum.update(false)
    panel.locked = true
    store.call = nil
    store.notice = nil
    panel.session.close()
    panel.panel.orderOut(nil)
    panel.basket.orderOut(nil)
  }
  @objc func unlock() {
    panel.locked = false
    reposition()
  }
  func applicationWillTerminate(_ notification: Notification) {
    panel?.session.store.player.spectrum.update(false)
    panel?.session.store.flush()
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    func add(_ title: String, _ action: Selector, _ key: String = "") {
      let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
      item.target = self
    }
    add("Open MacBook Notch", #selector(open))
    add("Quick note", #selector(note), "n")
    add("Floating basket", #selector(basket))
    add("Developer activity…", #selector(showDeveloper))
    add("Preview notification", #selector(preview))
    menu.addItem(.separator())
    add(panel.active ? "Hide notch" : "Show notch", #selector(toggle))
    add("Settings…", #selector(configure), ",")
    menu.addItem(.separator())
    add("Quit MacBook Notch", #selector(quit), "q")
  }
  @objc func toggle() {
    panel.active.toggle()
    if panel.active {
      reposition()
    } else {
      panel.session.close()
      panel.panel.orderOut(nil)
      panel.basket.orderOut(nil)
    }
  }
  @objc func open() {
    if !panel.active { toggle() }
    panel.session.open()
    panel.session.held = true
    panel.panel.makeKeyAndOrderFront(nil)
  }
  @objc func note() {
    open()
    panel.session.newNote()
  }
  @objc func basket() { panel.toggleBasket() }
  @objc func quit() { NSApp.terminate(nil) }
  @objc func preview() {
    if !panel.active { toggle() }
    store.show(
      .init(
        title: "Mia Lee", text: "Can you send the slides before 10?", tab: .notes,
        sender: "Messages", isSample: true))
  }
  @objc func showDeveloper() {
    if developer == nil {
      let window = NSWindow(
        contentViewController: NSHostingController(
          rootView: DeveloperView(activity: store.developer)))
      window.title = "Developer activity"
      window.isReleasedWhenClosed = false
      window.styleMask.remove(.resizable)
      window.center()
      developer = window
    }
    NSApp.activate(ignoringOtherApps: true)
    developer?.makeKeyAndOrderFront(nil)
  }
  @objc func configure() {
    if settings == nil {
      let w = NSWindow(
        contentViewController: NSHostingController(
          rootView: SettingsView(
            session: panel.session, reposition: reposition, refreshShortcut: shortcut.register)))
      w.title = "MacBook Notch"
      w.isReleasedWhenClosed = false
      w.styleMask.remove(.resizable)
      w.center()
      settings = w
    }
    NSApp.activate(ignoringOtherApps: true)
    settings?.makeKeyAndOrderFront(nil)
  }
}

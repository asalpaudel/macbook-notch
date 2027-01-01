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
  var manualPrivacy = UserDefaults.standard.bool(forKey: "manualPrivacy")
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
    if let id = prefs.string(forKey: "spotifyClient") {
      Task { @MainActor [login = store.player.spotifyLogin] in await login.restore(id) }
    }
    let enableKeys = CommandLine.arguments.contains("--enable-level-keys")
    if enableKeys { prefs.set(true, forKey: "notchLevelKeys") }
    panel.session.levelKeys.attach(panel)
    if enableKeys {
      panel.session.levelKeys.requestAccess()
      reportLevelStatus()
    }
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(settingsLeft(_:)),
      name: NSWorkspace.didDeactivateApplicationNotification,
      object: nil)
    events = SystemEvents(store)
    screenshots = Screenshots(store)
    screenshotsActive = prefs.bool(forKey: "screenshots")
    screenshots.enable(screenshotsActive)
    if CommandLine.arguments.contains("--enable-login") {
      let moving =
        CommandLine.arguments.contains("--migrate-login") && SMAppService.mainApp.status == .enabled
      let error = (moving ? LoginItem.change(false) : nil) ?? LoginItem.change(true)
      print(error ?? "Launch at login enabled: \(SMAppService.mainApp.status == .enabled)")
      fflush(stdout)
    }
    shortcut = QuickNoteShortcut { [weak self] in self?.note() }
    panel.session.hideMessage = prefs.bool(forKey: "private")
    store.onTimerEnd = { [weak self] in self?.panel.session.focus = false }
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    status.button?.image = StatusMark.image
    status.button?.toolTip = "MacBook Notch"
    let menu = NSMenu()
    menu.delegate = self
    status.menu = menu
    applyPrivacy()
    if !prefs.bool(forKey: "didIntroduce") && !panel.shielded {
      prefs.set(true, forKey: "didIntroduce")
      if !FileManager.default.fileExists(atPath: store.root.appending(path: "library.json").path) {
        store.show(
          Notice(
            title: "MacBook Notch", text: "Hover here to open. Click the waveform for settings.",
            tab: .music))
      }
    }
    if !panel.shielded { store.player.refresh() }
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
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(reposition), name: NSWorkspace.activeSpaceDidChangeNotification,
      object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(reposition), name: NSWorkspace.didWakeNotification, object: nil)
    for name in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] {
      DistributedNotificationCenter.default().addObserver(
        self, selector: #selector(playbackChanged), name: .init(name), object: nil)
    }
    for name in [
      NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
    ] {
      NSWorkspace.shared.notificationCenter.addObserver(
        self, selector: #selector(playerChanged(_:)), name: name, object: nil)
    }
    let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    ReleaseManager.shared.checkIfDue()
    timer.tolerance = 0.1
    RunLoop.main.add(timer, forMode: .common)
  }
  @objc func settingsLeft(_ notification: Notification) {
    guard
      let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
      app.bundleIdentifier == "com.apple.systempreferences"
    else { return }
    refreshLevelKeys()
  }
  func applicationDidBecomeActive(_ notification: Notification) { refreshLevelKeys() }
  private func refreshLevelKeys() {
    guard let keys = panel?.session.levelKeys, prefs.bool(forKey: "notchLevelKeys"),
      keys.status != .active || !AXIsProcessTrusted()
    else { return }
    keys.configure(true)
    if CommandLine.arguments.contains("--enable-level-keys") { reportLevelStatus() }
  }
  private func reportLevelStatus() {
    print("Keyboard indicators: " + panel.session.levelKeys.status.rawValue)
    fflush(stdout)
  }
  @objc func playerChanged(_ note: Notification) {
    guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
      Source.allCases.contains(where: { $0.id == app.bundleIdentifier })
    else { return }
    playbackChanged()
  }
  private var pendingRefresh: DispatchWorkItem?
  @objc func playbackChanged() {
    pendingRefresh?.cancel()
    let update = DispatchWorkItem { [weak self] in
      guard let self, !self.panel.locked, !self.panel.shielded, self.panel.active else { return }
      self.store.player.refresh()
    }
    pendingRefresh = update
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: update)
  }
  func tick() {
    guard !panel.locked else { return }
    count += 1
    if panel.shielded {
      store.expire(Date())
      if let end = store.data.end, end <= Date() { store.stop() }
      return
    }
    store.tick()
    if !store.mixer.levels.isEmpty || panel.session.toolPage == .mixer { store.mixer.refresh() }
    events.sample()
    panel.sample()
    let low = ProcessInfo.processInfo.isLowPowerModeEnabled
    if store.player.lowPower != low { store.player.lowPower = low }
    store.player.spectrum.update(
      prefs.bool(forKey: "spectrum") && store.player.track?.playing == true && panel.active
        && !panel.suppressed && panel.session.showsWave
        && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    if count % 2 == 1 {
      panel.checkFullscreen()
      store.developer.check(store)
    }
    if screenshotsActive != prefs.bool(forKey: "screenshots") {
      screenshotsActive = prefs.bool(forKey: "screenshots")
      screenshots.enable(screenshotsActive)
    }
    if panel.active { banners.check(store) }
    let browser =
      store.player.source?.browser == true
      || (store.player.automatic && prefs.bool(forKey: "browserDetection"))
    let mediaInterval =
      panel.session.opened && panel.session.tab == .music ? 5 : (browser ? 10 : 30)
    if count % mediaInterval == 1 && panel.active { store.player.refresh() }
    if count % 3600 == 0 { ReleaseManager.shared.checkIfDue() }
    if count % 30 == 1 {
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
      let saved = screens.first(where: { $0.profileID == id || $0.localizedName == id })
    {
      return saved
    }
    return screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? screens.first
  }
  @objc func reposition() {
    if let screen = screen() { panel.position(screen) }
    applyPrivacy()
  }
  @objc func togglePrivacy() {
    manualPrivacy.toggle()
    prefs.set(manualPrivacy, forKey: "manualPrivacy")
    applyPrivacy()
  }
  func applyPrivacy() {
    let mirrored =
      prefs.bool(forKey: "mirrorPrivacy")
      && NSScreen.screens.contains { CGDisplayIsInMirrorSet($0.displayID) != 0 }
    let hide = manualPrivacy || mirrored || store.recording.active
    if store.recording.active {
      let image = NSImage(
        systemSymbolName: "stop.circle.fill", accessibilityDescription: "Stop recording")
      image?.isTemplate = true
      status.button?.image = image
      status.button?.contentTintColor = .systemRed
    } else {
      status.button?.contentTintColor = nil
      status.button?.image =
        hide
        ? NSImage(systemSymbolName: "eye.slash", accessibilityDescription: "Privacy mode")
        : StatusMark.image
    }
    guard panel.shielded != hide else { return }
    panel.shielded = hide
    panel.session.stickies.hide(hide)
    if hide {
      panel.session.levelKeys.clear()
      store.mixer.reset()
      store.player.spectrum.update(false)
      store.notice = nil
      store.call = nil
      panel.session.close()
      panel.panel.orderOut(nil)
      panel.basket.orderOut(nil)
      developer?.orderOut(nil)
      settings?.orderOut(nil)
      screenshots.enable(false)
      screenshotsActive = false
    } else {
      store.notice = nil
      store.call = nil
      store.history.skipCurrent()
      if let screen = screen() { panel.position(screen) }
    }
  }
  @objc func palette() {
    guard !panel.shielded else { return }
    open()
    panel.session.tools(.palette)
  }
  @objc func activities() {
    guard !panel.shielded else { return }
    open()
    panel.session.tools(.activities)
  }
  @objc func timers() {
    guard !panel.shielded else { return }
    open()
    panel.session.tools(.timers)
  }
  @objc func record() {
    if store.recording.active { store.recording.stop() } else { store.recording.start(store) }
  }
  @objc func lock() {
    store.mixer.reset()
    store.player.spectrum.update(false)
    store.recording.stop()
    panel.locked = true
    panel.session.levelKeys.clear()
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
    panel?.session.levelKeys.stop()
    panel?.session.store.recording.stop()
    panel?.session.store.mixer.reset()
    panel?.session.store.player.spectrum.update(false)
    panel?.session.store.flush()
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    func add(_ title: String, _ action: Selector, _ key: String = "") {
      let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
      item.target = self
    }
    if store.recording.active {
      add("Stop recording", #selector(record))
      return
    }
    add(manualPrivacy ? "Turn off privacy mode" : "Turn on privacy mode", #selector(togglePrivacy))
    if panel.shielded {
      add("Settings…", #selector(configure))
      add("Quit MacBook Notch", #selector(quit))
      return
    }
    menu.addItem(.separator())
    add("Quick actions and calculator", #selector(palette), "k")
    add("Live activities", #selector(activities))
    add("Timers", #selector(timers))
    add("Record main display…", #selector(record))
    menu.addItem(.separator())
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
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if panel.shielded { configure() } else { open() }
    return true
  }
  @objc func toggle() {
    panel.active.toggle()
    panel.session.levelKeys.clear()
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
    guard !panel.shielded else { return }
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

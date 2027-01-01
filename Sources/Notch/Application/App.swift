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
  private var recordingPanel: Panel?
  var events: SystemEvents!
  var developer: NSWindow?
  var settings: NSWindow?
  var shortcut: QuickNoteShortcut!
  var screenshots: Screenshots!
  var manualPrivacy = UserDefaults.standard.bool(forKey: "manualPrivacy")
  let banners = BannerMonitor()
  var screenshotsActive = false
  private var heartbeat: Timer?
  private var monitoring = Cadence(), media = Cadence(), calendar = Cadence(), updates = Cadence()
  private func scheduleTick(idle: Bool) {
    guard heartbeat == nil || panel.session.idling != idle else { return }
    panel.session.idling = idle
    heartbeat?.invalidate()
    let timer = Timer(timeInterval: idle ? 5 : 1, repeats: true) { [weak self] _ in self?.tick() }
    timer.tolerance = idle ? 0.75 : 0.1
    heartbeat = timer
    RunLoop.main.add(timer, forMode: .common)
  }
  private var needsFastTick: Bool {
    if store.data.end != nil || !store.timers.isEmpty { return true }
    if panel.locked || panel.shielded { return false }
    return panel.session.opened || panel.session.dropping || store.history.enabled
      || store.jobs.current != nil || !store.mixer.levels.isEmpty || store.developer.active != nil
      || (panel.active
        && (panel.session.look.fullScreen || prefs.bool(forKey: "calls")
          || Messenger.allCases.contains { prefs.bool(forKey: "banner." + $0.rawValue) }
          || (prefs.bool(forKey: "spectrum") && store.player.track?.playing == true)))
  }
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
    panel.start(on: screen)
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
    panel.suppressionChanged = { [weak self] in
      guard let self else { return }
      if self.store.recording.active { self.applyPrivacy() }
      if !self.panel.session.suspended { self.playbackChanged() }
    }
    panel.session.ruleChanged = { [weak self] in self?.frontChanged() }
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(frontChanged), name: NSWorkspace.didActivateApplicationNotification,
      object: nil)
    frontChanged()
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
    if !panel.session.suspended { store.player.refresh() }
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
      self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification,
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
    panel.session.wake = { [weak self] in self?.scheduleTick(idle: false) }
    scheduleTick(idle: false)
    ReleaseManager.shared.checkIfDue()
  }
  @objc func frontChanged() {
    guard let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
      id != Bundle.main.bundleIdentifier
    else { return }
    panel.applyRule(panel.session.rule(for: id))
  }
  @objc private func spaceChanged() {
    guard !panel.locked else { return }
    if let screen = screen() { panel.position(screen) }
    frontChanged()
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
    guard !panel.locked else { return }
    scheduleTick(idle: false)
    pendingRefresh?.cancel()
    let update = DispatchWorkItem { [weak self] in
      guard let self, !self.panel.session.suspended else { return }
      self.store.player.refresh()
    }
    pendingRefresh = update
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: update)
  }
  var canAutoInstall: Bool {
    guard prefs.bool(forKey: "checkUpdates"), prefs.bool(forKey: "autoInstall"),
      !panel.locked, !panel.shielded, !panel.session.opened, !panel.session.dropping,
      !panel.session.inDialog, !panel.trackingMenu, !panel.basket.isVisible,
      !panel.session.stickies.hasPanels, !NSApp.isActive, NSApp.modalWindow == nil,
      settings?.isVisible != true, developer?.isVisible != true,
      !store.recording.active, !store.activeTimer, store.timers.isEmpty, store.jobs.current == nil,
      store.mixer.levels.isEmpty, store.player.sleep.end == nil,
      store.player.track?.playing != true,
      store.history.clips.isEmpty, !store.dirty, !store.saveError,
      !ProcessInfo.processInfo.isLowPowerModeEnabled
    else { return false }
    guard let anyInput = CGEventType(rawValue: UInt32.max) else { return false }
    return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
      >= 300
  }
  func tick() {
    guard !panel.locked else { return }
    defer { scheduleTick(idle: !needsFastTick) }
    let now = ProcessInfo.processInfo.systemUptime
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
    if monitoring.due(2, at: now) {
      panel.checkFullscreen()
      store.developer.check(store)
    }
    if screenshotsActive != prefs.bool(forKey: "screenshots") {
      screenshotsActive = prefs.bool(forKey: "screenshots")
      screenshots.enable(screenshotsActive)
    }
    if panel.active && !panel.suppressed { banners.check(store) }
    let browser =
      store.player.source?.browser == true
      || (store.player.automatic && prefs.bool(forKey: "browserDetection"))
    let mediaInterval =
      panel.session.opened && panel.session.tab == .music ? 5 : (browser ? 10 : 30)
    if panel.active && !panel.suppressed && media.due(Double(mediaInterval), at: now) {
      store.player.refresh()
    }
    if updates.due(3600, at: now) { ReleaseManager.shared.checkIfDue() }
    if calendar.due(30, at: now) {
      ReleaseManager.shared.installIfIdle(self)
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
    if store.recording.active && !manualPrivacy && !mirrored && !panel.locked && panel.active
      && !panel.suppressed
    {
      let strip = recordingPanel ?? Panel()
      let scale = panel.geom.scale
      let height = panel.session.compactHeight ?? 33
      let frame = panel.geom.rect(CGSize(width: 378, height: height))
      if strip.frame != frame || strip.contentView == nil {
        strip.contentView = NSHostingView(
          rootView: RecordingStrip(recording: store.recording, height: height)
            .scaleEffect(scale, anchor: .top).frame(
              width: frame.width, height: frame.height, alignment: .top))
        strip.setFrame(frame, display: true)
      }
      strip.present()
      recordingPanel = strip
    } else {
      recordingPanel?.orderOut(nil)
      recordingPanel = nil
    }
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
      settings?.close()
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
  @objc func pauseRecording() { store.recording.togglePause() }
  @objc func record() {
    if store.recording.active { store.recording.stop() } else { store.recording.start(store) }
  }
  @objc func lock() {
    store.mixer.reset()
    store.player.spectrum.update(false)
    store.recording.stop()
    heartbeat?.invalidate()
    heartbeat = nil
    panel.locked = true
    recordingPanel?.orderOut(nil)
    panel.session.levelKeys.clear()
    store.call = nil
    store.notice = nil
    panel.session.close()
    panel.panel.orderOut(nil)
    panel.basket.orderOut(nil)
  }
  @objc func unlock() {
    panel.locked = false
    scheduleTick(idle: false)
    reposition()
    tick()
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard panel?.session.store.recording.active == true else { return .terminateNow }
    store.recording.onFinished = { sender.reply(toApplicationShouldTerminate: true) }
    store.recording.stop()
    return .terminateLater
  }
  func applicationWillTerminate(_ notification: Notification) {
    recordingPanel?.orderOut(nil)
    panel?.panel.orderOut(nil)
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
      if !store.recording.changing {
        add(
          store.recording.paused ? "Resume recording" : "Pause recording", #selector(pauseRecording)
        )
      }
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
    panel.checkFullscreen()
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
  @objc private func settingsClosed() {
    NotificationCenter.default.removeObserver(
      self, name: NSWindow.willCloseNotification, object: settings)
    settings = nil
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
      NotificationCenter.default.addObserver(
        self, selector: #selector(settingsClosed), name: NSWindow.willCloseNotification, object: w)
    }
    NSApp.activate(ignoringOtherApps: true)
    settings?.makeKeyAndOrderFront(nil)
  }
}

import SwiftUI

final class Panel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
  enum Role { case notch, basket }
  static let interactiveLevel = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
  private let role: Role
  private(set) var overlayGroup: OverlayGroup?

  func present(keepVisible: Bool = OverlayGroup.enabled) {
    if !isVisible { orderFrontRegardless() }
    guard role == .notch, keepVisible else {
      overlayGroup = nil
      return
    }
    if overlayGroup == nil { overlayGroup = OverlayGroup(panel: self) }
  }
  override func orderOut(_ sender: Any?) {
    overlayGroup = nil
    super.orderOut(sender)
  }

  init(role: Role = .notch) {
    self.role = role
    super.init(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    backgroundColor = .clear
    isOpaque = false
    hasShadow = false
    hidesOnDeactivate = false
    isFloatingPanel = role == .notch
    level = Self.interactiveLevel
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
    if role == .notch {
      collectionBehavior.formUnion([.canJoinAllApplications, .fullScreenDisallowsTiling])
    }
    isReleasedWhenClosed = false
    acceptsMouseMovedEvents = true
    animationBehavior = .none
    appearance = NSAppearance(named: .darkAqua)
  }
}
final class DropContainer: NSView {
  let session: Session
  let basket: Bool
  init(_ session: Session, basket: Bool = false) {
    self.session = session
    self.basket = basket
    super.init(frame: .zero)
    let root = basket ? AnyView(Basket(session: session)) : AnyView(Island(session: session))
    let host = NSHostingView(rootView: root)
    host.sizingOptions = []
    host.autoresizingMask = [.width, .height]
    addSubview(host)
    registerForDraggedTypes([.fileURL, .URL, .string, .png, .tiff])
  }
  required init?(coder: NSCoder) { nil }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    draggingUpdated(sender)
  }
  override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    if sender.draggingSource as? NSView != nil && session.opened && session.tab == .shelf && !basket
    {
      return []
    }
    if !basket {
      let p = convert(sender.draggingLocation, from: nil)
      let x = (p.x - bounds.midX) / session.scale
      guard abs(x) <= 230, (bounds.height - p.y) / session.scale <= 204 else {
        session.dropping = false
        return []
      }
      session.dropCount = max(1, sender.draggingPasteboard.pasteboardItems?.count ?? 1)
      session.dropping = true
      session.target = DropTarget(x: x)
    }
    return .copy
  }
  override func draggingExited(_ sender: NSDraggingInfo?) {
    if !basket { session.dropping = false }
  }
  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    defer { session.dropping = false }
    let items = session.store.capture(sender.draggingPasteboard)
    guard !items.isEmpty else { return false }
    switch basket ? .shelf : session.target {
    case .share: session.store.share(items)
    case .actions:
      session.tools(.files)
      session.dropItems = items
    case .shelf:
      session.store.data.add(items)
      if !basket { session.open(.shelf) }
    }
    return true
  }
}
final class PanelController {
  let session: Session
  let panel = Panel()
  let basket = Panel(role: .basket)
  var geom: Geometry
  var hover = HoverState()
  var active = true { didSet { syncVisibility() } }
  var locked = false { didSet { syncVisibility() } }
  var lastX: CGFloat = 0, lastMove: TimeInterval = 0, direction: CGFloat = 0
  var flips = 0
  var monitors: [Any] = []
  var swipe = SwipeGesture()
  var suppressed = false { didSet { syncVisibility() } }
  var shielded = false { didSet { syncVisibility() } }
  var rule: AppRule = .normal
  private func syncVisibility() {
    session.suspended = !active || locked || suppressed || shielded
    if session.suspended { session.store.player.spectrum.update(false) }
  }
  func applyRule(_ next: AppRule) {
    rule = next
    session.quiet = rule == .quiet
    if rule == .hidden && session.opened && !session.inDialog { session.close() }
    checkFullscreen()
  }
  var suppressionChanged: (() -> Void)?
  private let fullscreen: (CGRect) -> Bool
  private var confirmation: DispatchWorkItem?

  func checkFullscreen() {
    guard !session.opened, rule != .hidden, session.look.fullScreen else {
      confirmation?.cancel()
      confirmation = nil
      setSuppressed(!session.opened && rule == .hidden)
      return
    }
    let target = fullscreen(geom.screen)
    guard target != suppressed else {
      confirmation?.cancel()
      confirmation = nil
      return
    }
    guard confirmation == nil else { return }
    // WindowServer can report temporary full-display frames while a Space slides.
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.confirmation = nil
      guard !self.session.opened, self.rule != .hidden, self.session.look.fullScreen,
        self.fullscreen(self.geom.screen) == target
      else { return }
      self.setSuppressed(target)
    }
    confirmation = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
  }
  private func setSuppressed(_ hide: Bool) {
    guard hide != suppressed else { return }
    suppressed = hide
    if hide {
      session.levelKeys.clear()
      panel.orderOut(nil)
    } else if !session.suspended {
      panel.present()
    }
    suppressionChanged?()
  }
  private var waitForClick: TimeInterval = 0
  var trackingMenu = false
  private var hoverTimer: Timer?
  init(
    _ screen: NSScreen, store: Store,
    fullscreen: @escaping (CGRect) -> Bool = Fullscreen.active(on:)
  ) {
    self.fullscreen = fullscreen
    geom = Geometry(screen.frame, cameraWidth: 0, top: 0)
    session = Session(store)
    panel.contentView = DropContainer(session)
    basket.contentView = DropContainer(session, basket: true)
    basket.isMovableByWindowBackground = true
    session.dismiss = { [weak self] in
      self?.hover.requireExit = true
      self?.panel.resignKey()
      self?.checkFullscreen()
    }
    session.takeFocus = { [weak self] in self?.panel.makeKey() }
    session.toggleBasket = { [weak self] in self?.toggleBasket() }
  }
  func start(on screen: NSScreen) {
    NotificationCenter.default.addObserver(
      self, selector: #selector(menuChanged(_:)), name: NSMenu.didBeginTrackingNotification,
      object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(menuChanged(_:)), name: NSMenu.didEndTrackingNotification,
      object: nil)
    position(screen)
    let mask: NSEvent.EventTypeMask = [
      .mouseMoved, .leftMouseDown, .rightMouseDown, .leftMouseDragged, .leftMouseUp,
    ]
    if let m = NSEvent.addGlobalMonitorForEvents(
      matching: mask, handler: { [weak self] event in self?.handle(event) })
    {
      monitors.append(m)
    }
    if let m = NSEvent.addLocalMonitorForEvents(
      matching: mask.union([.keyDown, .scrollWheel]),
      handler: { [weak self] event in
        guard let self else { return event }
        if event.window == self.panel {
          if event.type == .keyDown && self.key(event) { return nil }
          if event.type == .scrollWheel && self.scroll(event) { return nil }
          if event.type == .leftMouseDown && self.session.opened { self.panel.makeKey() }
        }
        self.handle(event)
        return event
      })
    {
      monitors.append(m)
    }
    sample()
  }
  @objc func menuChanged(_ notification: Notification) {
    trackingMenu = notification.name == NSMenu.didBeginTrackingNotification
    if !trackingMenu { sample() }
  }
  func position(_ screen: NSScreen) {
    let left = screen.auxiliaryTopLeftArea?.maxX ?? screen.frame.midX
    let right = screen.auxiliaryTopRightArea?.minX ?? screen.frame.midX
    geom = Geometry(
      screen.frame, cameraWidth: 2 * max(screen.frame.midX - left, right - screen.frame.midX),
      top: screen.safeAreaInsets.top)
    if session.profileID != screen.profileID {
      session.profileID = screen.profileID
      session.look = Appearance.load(screen.profileID)
    }
    session.updateWallpaper(screen)
    if session.scale != geom.scale { session.scale = geom.scale }
    let height = Geometry.barHeight(
      inset: screen.safeAreaInsets.top, visibleTop: screen.frame.maxY - screen.visibleFrame.maxY,
      pixelScale: screen.backingScaleFactor)
    if session.barHeight != height { session.barHeight = height }
    let frame = geom.rect(CGSize(width: 510, height: 480)).integral
    if panel.frame != frame {
      panel.setFrame(frame, display: true)
      panel.ignoresMouseEvents = true
    }
    if !session.suspended { panel.present() }
  }
  func toggleBasket() {
    if basket.isVisible {
      basket.orderOut(nil)
      return
    }
    let p = NSEvent.mouseLocation
    let f = NSScreen.screens.first { $0.frame.contains(p) }?.visibleFrame ?? geom.screen
    let x = max(f.minX, min(f.maxX - 266, p.x - 133))
    let y = max(f.minY, min(f.maxY - 131, p.y - 65))
    basket.setFrame(CGRect(x: x, y: y, width: 266, height: 131), display: true)
    basket.orderFrontRegardless()
  }
  func handle(_ event: NSEvent) {
    if event.window === panel && event.type == .leftMouseDown && session.surface == .compact {
      waitForClick = ProcessInfo.processInfo.systemUptime + NSEvent.doubleClickInterval
    }
    if event.type == .leftMouseDown || event.type == .rightMouseDown {
      if session.toolPage != .prompt && event.window !== panel && !trackingMenu && !session.inDialog
        && session.opened
        && !geom.rect(session.size).contains(NSEvent.mouseLocation)
      {
        session.close()
      }
    }
    if active && !locked && !shielded && !suppressed && event.type == .leftMouseDragged
      && !basket.isVisible
      && UserDefaults.standard.bool(forKey: "shake")
    {
      let now = event.timestamp
      let x = NSEvent.mouseLocation.x
      if now - lastMove > 0.32 {
        flips = 0
        direction = 0
        lastX = x
      }
      let dx = x - lastX
      if abs(dx) > 24 {
        if dx * direction < 0 { flips += 1 }
        direction = dx
        lastX = x
        lastMove = now
        if flips >= 3, NSPasteboard(name: .drag).types?.contains(.fileURL) == true {
          flips = 0
          toggleBasket()
        }
      }
      if direction == 0 { lastMove = now }
    }
    if event.type == .mouseMoved || event.type == .leftMouseDragged || event.type == .leftMouseUp {
      sample()
    }
  }
  func scheduleHover(_ delay: Double) {
    let deadline = Date().addingTimeInterval(max(0.01, delay))
    if let hoverTimer, hoverTimer.isValid, hoverTimer.fireDate <= deadline { return }
    hoverTimer?.invalidate()
    let timer = Timer(fire: deadline, interval: 0, repeats: false) { [weak self] _ in
      self?.hoverTimer = nil
      self?.sample()
    }
    hoverTimer = timer
    RunLoop.main.add(timer, forMode: .common)
  }
  func sample() {
    guard active, !locked, !suppressed, !shielded else { return }
    let point = NSEvent.mouseLocation
    if !session.opened && !session.dropping && panel.ignoresMouseEvents && !hover.requireExit
      && hover.since == nil && point.y < geom.screen.maxY - 170 * session.scale
    {
      return
    }
    let bounds = geom.rect(session.size)
    let inside =
      bounds.insetBy(dx: session.opened ? -5 : 0, dy: -2).contains(point)
      && point.y <= geom.screen.maxY
    let pressed = NSEvent.pressedMouseButtons & 1 != 0
    let near =
      abs(geom.screen.midX - point.x) < 150 * session.scale
      && point.y > geom.screen.maxY - 60 * session.scale && geom.screen.contains(point)
    let ignore = !inside && !(pressed && near) && !session.dropping
    if panel.ignoresMouseEvents != ignore { panel.ignoresMouseEvents = ignore }
    if !pressed && session.dropping { session.dropping = false }
    if session.dropping || session.inDialog || pressed || trackingMenu { return }
    if !session.opened
      && (session.store.call != nil || session.store.notice != nil || session.store.hud != nil
        || session.levelKeys.reading != nil
        || rule == .click || UserDefaults.standard.bool(forKey: "clickOnly"))
    {
      hover.since = nil
      return
    }
    let now = ProcessInfo.processInfo.systemUptime
    if !session.opened && now < waitForClick {
      scheduleHover(waitForClick - now)
      hover.since = nil
      return
    }
    switch hover.sample(
      time: now, inside: inside, opened: session.opened,
      delay: UserDefaults.standard.double(forKey: "hover"),
      keep: session.editing || session.held || NSApp.modalWindow != nil)
    {
    case .open:
      if !session.store.timers.isEmpty && !session.store.activeTimer
        && session.store.jobs.current == nil
      {
        session.tools(.timers)
        session.held = false
      } else if session.store.jobs.current != nil {
        session.open(.shelf)
      } else if session.store.activeTimer {
        session.open(.today)
        session.focus = true
      } else {
        session.open()
      }
    case .close: session.close()
    case .none:
      if let start = hover.since {
        scheduleHover(start + UserDefaults.standard.double(forKey: "hover") - now)
      }
      if let start = hover.leaving { scheduleHover(start + 0.4 - now) }
    }
  }
  func key(_ e: NSEvent) -> Bool {
    if e.keyCode == 53 {
      session.close()
      return true
    }
    if e.modifierFlags.contains(.command), let ch = e.charactersIgnoringModifiers {
      if ch == "n" {
        session.newNote()
        return true
      }
      if ch == "k" {
        session.tools(.palette)
        return true
      }
      if let i = Int(ch), (1...session.tabs.count).contains(i) {
        session.open(session.tabs[i - 1])
        return true
      }
      let actions = [
        "a": "selectAll:", "c": "copy:", "x": "cut:", "v": "paste:",
        "z": e.modifierFlags.contains(.shift) ? "redo:" : "undo:",
      ]
      if let action = actions[ch] {
        return NSApp.sendAction(NSSelectorFromString(action), to: nil, from: nil)
      }
    }
    if e.keyCode == 49, session.tab == .shelf,
      let item = session.store.data.currentItems.first(where: { $0.id == session.selectedFile })
    {
      session.store.preview(item.url)
      return true
    }
    return false
  }
  func scroll(_ e: NSEvent) -> Bool {
    guard e.hasPreciseScrollingDeltas, e.momentumPhase.isEmpty, !session.editing, !e.phase.isEmpty
    else { return false }
    if session.toolPage != nil || session.store.expandedNotice { return false }
    if e.phase.contains(.began) { swipe = SwipeGesture() }
    let y = (panel.frame.height - e.locationInWindow.y) / session.scale
    let bar = session.opened && y >= session.size.height - (session.banner ? 90 : 45)
    let music = session.surface == .tab(.music) || session.surface == .compact
    let tracks =
      music && !bar && session.store.player.track != nil
      && UserDefaults.standard.bool(forKey: "trackSwipe")
    guard abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY),
      tracks
        || (UserDefaults.standard.bool(forKey: "swipe")
          && (session.tab != .shelf || bar || !session.opened))
    else { return false }
    if let forward = swipe.consume(e.scrollingDeltaX, natural: e.isDirectionInvertedFromDevice) {
      if tracks {
        session.perform((forward ? GestureSlot.left : .right).action)
      } else {
        session.adjacent(forward ? 1 : -1)
      }

    }
    return true
  }
}

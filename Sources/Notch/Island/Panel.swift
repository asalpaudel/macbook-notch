import SwiftUI

final class Panel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
  init() {
    super.init(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    backgroundColor = .clear
    isOpaque = false
    hasShadow = false
    hidesOnDeactivate = false
    level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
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
      session.air = x > 51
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
    if !basket && session.air {
      session.store.share(items)
    } else {
      session.store.data.add(items)
      if !basket { session.open(.shelf) }
    }
    return true
  }
}
final class PanelController {
  let session: Session
  let panel = Panel()
  let basket = Panel()
  var geom: Geometry
  var hover = HoverState()
  var active = true
  var locked = false
  var lastX: CGFloat = 0, lastMove: TimeInterval = 0, direction: CGFloat = 0
  var flips = 0
  var monitors: [Any] = []
  var swipe = SwipeGesture()
  var suppressed = false
  func checkFullscreen() {
    let hide =
      UserDefaults.standard.bool(forKey: "fullScreen") && !session.opened
      && Fullscreen.active(on: geom.screen)
    guard hide != suppressed else { return }
    suppressed = hide
    if hide { panel.orderOut(nil) } else if active && !locked { panel.orderFrontRegardless() }
  }
  var trackingMenu = false
  init(_ screen: NSScreen, store: Store) {
    geom = Geometry(screen.frame, cameraWidth: 0, top: 0)
    session = Session(store)
    panel.contentView = DropContainer(session)
    basket.contentView = DropContainer(session, basket: true)
    basket.isMovableByWindowBackground = true
    session.dismiss = { [weak self] in
      self?.hover.requireExit = true
      self?.panel.resignKey()
    }
    session.takeFocus = { [weak self] in self?.panel.makeKey() }
    session.toggleBasket = { [weak self] in self?.toggleBasket() }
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
    let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.sample() }
    RunLoop.main.add(t, forMode: .common)
  }
  @objc func menuChanged(_ notification: Notification) {
    trackingMenu = notification.name == NSMenu.didBeginTrackingNotification
  }
  func position(_ screen: NSScreen) {
    let left = screen.auxiliaryTopLeftArea?.maxX ?? 0
    let right = screen.auxiliaryTopRightArea?.minX ?? 0
    geom = Geometry(screen.frame, cameraWidth: right - left, top: screen.safeAreaInsets.top)
    session.scale = geom.scale
    panel.setFrame(geom.rect(CGSize(width: 510, height: 480)), display: true)
    panel.ignoresMouseEvents = true
    if active && !locked && !suppressed { panel.orderFrontRegardless() }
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
    if event.type == .leftMouseDown || event.type == .rightMouseDown {
      if event.window !== panel && !trackingMenu && !session.inDialog && session.opened
        && !geom.rect(session.size).contains(NSEvent.mouseLocation)
      {
        session.close()
      }
    }
    if active && !locked && event.type == .leftMouseDragged && !basket.isVisible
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
    if event.type == .mouseMoved || event.type == .leftMouseDragged { sample() }
  }
  func sample() {
    guard active, !locked, !suppressed else { return }
    let point = NSEvent.mouseLocation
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
        || UserDefaults.standard.bool(forKey: "clickOnly"))
    {
      hover.since = nil
      return
    }
    let now = ProcessInfo.processInfo.systemUptime
    switch hover.sample(
      time: now, inside: inside, opened: session.opened,
      delay: UserDefaults.standard.double(forKey: "hover"),
      keep: session.editing || session.held || NSApp.modalWindow != nil)
    {
    case .open:
      if session.store.jobs.current != nil {
        session.open(.shelf)
      } else if session.store.activeTimer {
        session.open(.today)
        session.focus = true
      } else {
        session.open()
      }
    case .close: session.close()
    case .none: break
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
      if let i = Int(ch), (1...5).contains(i) {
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
      let item = session.store.data.shelf.first(where: { $0.id == session.selectedFile })
    {
      session.store.preview(item.url)
      return true
    }
    return false
  }
  func scroll(_ e: NSEvent) -> Bool {
    guard e.hasPreciseScrollingDeltas, e.momentumPhase.isEmpty, !session.editing, !e.phase.isEmpty
    else { return false }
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
        session.store.player.refresh(forward ? .next : .previous)
      } else {
        session.adjacent(forward ? 1 : -1)
      }

    }
    return true
  }
}

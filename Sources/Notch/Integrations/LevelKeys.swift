import SwiftUI

struct LevelPress {
  let key: LevelKey
  let down: Bool
  let repeated: Bool
  let fine: Bool
  let shortcut: Bool

  init?(subtype: Int, data: Int, modifiers: NSEvent.ModifierFlags) {
    guard subtype == 8, let key = LevelKey(rawValue: (data >> 16) & 0xffff) else { return nil }
    let phase = (data >> 8) & 0xff
    guard phase == 0x0a || phase == 0x0b else { return nil }
    self.key = key
    down = phase == 0x0a
    repeated = data & 1 != 0
    let flags = modifiers.intersection([.command, .option, .control, .shift])
    fine = flags == [.option, .shift] && key != .mute
    shortcut = !flags.isEmpty && !fine
  }
}

struct LevelRouter {
  enum Route: Equatable {
    case system, consume
    case show(LevelReading)
  }
  private var owned = Set<LevelKey>()
  private var nativeUntil: TimeInterval = 0

  mutating func route(
    _ press: LevelPress, now: TimeInterval,
    adjust: () -> LevelReading?
  ) -> Route {
    let key = press.key
    if !press.down {
      return owned.remove(key) == nil ? .system : .consume
    }
    if press.repeated && owned.contains(key) && key == .mute { return .consume }
    if !press.shortcut && now >= nativeUntil && (!press.repeated || owned.contains(key)),
      let level = adjust()
    {
      owned.insert(key)
      return .show(level)
    }
    owned.remove(key)
    // Let any native indicator disappear before rendering the next custom one.
    nativeUntil = now + 1.8
    return .system
  }
}

@Observable final class LevelKeys {
  enum Status: String {
    case off = "Off"
    case active = "Active"
    case permission = "Accessibility needed"
    case unavailable = "Using macOS"
  }
  private(set) var status = Status.off
  private(set) var reading: LevelReading?
  @ObservationIgnored private weak var panel: PanelController?
  @ObservationIgnored private var tap: CFMachPort?
  @ObservationIgnored private var source: CFRunLoopSource?
  @ObservationIgnored private var router = LevelRouter()
  @ObservationIgnored private var dismissal: DispatchWorkItem?

  func attach(_ panel: PanelController) {
    self.panel = panel
    configure(UserDefaults.standard.bool(forKey: "notchLevelKeys"))
  }

  func requestAccess() {
    guard status == .permission, !ControlPermission.broad else { return }
    let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    if AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary) { configure(true) }
  }

  func configure(_ enabled: Bool) {
    stop()
    guard enabled else { return }
    guard AXIsProcessTrusted() else {
      status = .permission
      return
    }
    let mask = CGEventMask(1) << NSEvent.EventType.systemDefined.rawValue
    guard
      let port = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap,
        options: .defaultTap, eventsOfInterest: mask,
        callback: { _, type, event, pointer in
          guard let pointer else { return Unmanaged.passUnretained(event) }
          let keys = Unmanaged<LevelKeys>.fromOpaque(pointer).takeUnretainedValue()
          return keys.handle(type, event) ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
    else {
      status = .unavailable
      return
    }
    guard let loopSource = CFMachPortCreateRunLoopSource(nil, port, 0) else {
      CFMachPortInvalidate(port)
      status = .unavailable
      return
    }
    tap = port
    source = loopSource
    CFRunLoopAddSource(CFRunLoopGetMain(), loopSource, .commonModes)
    CGEvent.tapEnable(tap: port, enable: true)
    status = CGEvent.tapIsEnabled(tap: port) ? .active : .unavailable
  }

  func stop() {
    if let source { CFRunLoopSourceInvalidate(source) }
    if let tap { CFMachPortInvalidate(tap) }
    source = nil
    tap = nil
    router = LevelRouter()
    clear()
    status = .off
  }

  func clear() {
    dismissal?.cancel()
    dismissal = nil
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction) { reading = nil }
  }

  func show(_ level: LevelReading) {
    dismissal?.cancel()
    reading = level
    let work = DispatchWorkItem { [weak self] in self?.reading = nil }
    dismissal = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.25, execute: work)
  }

  private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      clear()
      router = LevelRouter()
      if type == .tapDisabledByTimeout, let tap {
        CGEvent.tapEnable(tap: tap, enable: true)
        if !CGEvent.tapIsEnabled(tap: tap) { status = .unavailable }
      } else {
        status = .unavailable
      }
      return false
    }
    guard type.rawValue == NSEvent.EventType.systemDefined.rawValue,
      let input = NSEvent(cgEvent: event),
      let press = LevelPress(
        subtype: Int(input.subtype.rawValue), data: input.data1, modifiers: input.modifierFlags)
    else { return false }
    let route = router.route(press, now: ProcessInfo.processInfo.systemUptime) { [weak panel] in
      guard let panel, panel.active, !panel.locked, !panel.shielded, !panel.suppressed,
        panel.panel.isVisible
      else { return nil }
      if press.key.brightness {
        guard let display = panel.panel.screen?.displayID else { return nil }
        return BuiltInBrightness.shared?.adjust(press.key, display: display, fine: press.fine)
      }
      return OutputLevels()?.adjust(press.key, fine: press.fine)
    }
    switch route {
    case .system:
      if press.down { clear() }
      return false
    case .consume: return true
    case .show(let level):
      show(level)
      return true
    }
  }
}

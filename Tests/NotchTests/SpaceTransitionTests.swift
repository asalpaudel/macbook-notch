import AppKit
import Testing

@testable import Notch

@MainActor struct SpaceTransitionTests {
  @Test func notchJoinsOtherAppsWithoutMovingSpaces() {
    _ = NSApplication.shared
    let panel = Panel()
    let behavior = panel.collectionBehavior
    #expect(
      behavior.contains([
        .canJoinAllSpaces, .canJoinAllApplications, .stationary, .fullScreenAuxiliary,
      ]))
    #expect(behavior.intersection([.moveToActiveSpace, .transient, .managed]).isEmpty)
    #expect(!panel.hidesOnDeactivate && panel.isFloatingPanel)
    #expect(panel.level == Panel.interactiveLevel)
    #expect(Panel(role: .basket).level == Panel.interactiveLevel)
  }

  @Test func groupRespectsOptOutAndHiding() {
    _ = NSApplication.shared
    let panel = Panel()
    panel.setFrame(NSRect(x: 0, y: 0, width: 2, height: 2), display: false)
    panel.alphaValue = 0.01
    panel.ignoresMouseEvents = true
    defer { panel.orderOut(nil) }
    panel.present(keepVisible: false)
    #expect(panel.isVisible && panel.overlayGroup == nil)
    panel.present(keepVisible: true)
    let identity = panel.overlayGroup.map(ObjectIdentifier.init)
    panel.present(keepVisible: true)
    #expect(panel.overlayGroup.map(ObjectIdentifier.init) == identity)
    panel.orderOut(nil)
    #expect(!panel.isVisible && panel.overlayGroup == nil)
  }

  @Test func repeatedScreenNotificationsPreserveInput() throws {
    _ = NSApplication.shared
    let screen = try #require(NSScreen.screens.first)
    let path = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: path) }
    let controller = PanelController(screen, store: Store(folder: path))
    controller.shielded = true
    controller.position(screen)
    let frame = controller.panel.frame
    controller.panel.ignoresMouseEvents = false
    for _ in 0..<5 { controller.position(screen) }
    #expect(controller.panel.frame == frame)
    #expect(!controller.panel.ignoresMouseEvents)
    #expect(!controller.panel.isVisible && controller.session.suspended)
  }

  @Test func fullscreenRequiresConfirmationAndExplicitRulesWin() async throws {
    _ = NSApplication.shared
    let screen = try #require(NSScreen.screens.first)
    let path = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: path) }
    var covers = true
    let controller = PanelController(screen, store: Store(folder: path)) { _ in covers }
    controller.locked = true
    controller.session.look.fullScreen = true
    controller.checkFullscreen()
    #expect(!controller.suppressed)
    covers = false
    try await Task.sleep(for: .milliseconds(320))
    #expect(!controller.suppressed)
    covers = true
    controller.checkFullscreen()
    try await Task.sleep(for: .milliseconds(320))
    #expect(controller.suppressed)
    covers = false
    controller.checkFullscreen()
    controller.applyRule(.hidden)
    try await Task.sleep(for: .milliseconds(320))
    #expect(controller.suppressed)
    controller.session.look.fullScreen = false
    controller.applyRule(.normal)
    #expect(!controller.suppressed && !controller.panel.isVisible)
  }
}

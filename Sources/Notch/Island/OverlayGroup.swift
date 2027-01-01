import AppKit

// A process-owned overlay stays outside the sliding desktop snapshots. All symbols are optional.
final class OverlayGroup {
  static let preference = "keepVisibleAcrossSpaces"
  static var enabled: Bool { UserDefaults.standard.object(forKey: preference) as? Bool ?? true }

  private typealias Connect = @convention(c) () -> UInt32
  private typealias Create = @convention(c) (UInt32, Int, CFDictionary?) -> UInt64
  private typealias Level = @convention(c) (UInt32, UInt64, Int) -> Void
  private typealias Dispose = @convention(c) (UInt32, UInt64) -> Void
  private typealias Visibility = @convention(c) (UInt32, CFArray) -> Void
  private typealias Membership = @convention(c) (UInt32, CFArray, CFArray) -> Void

  private let connection: UInt32
  private let id: UInt64
  private let windows: CFArray
  private let groups: CFArray
  private let remove: Membership
  private let hide: Visibility
  private let dispose: Dispose

  init?(panel: NSPanel) {
    func locate<T>(_ key: String) -> T? {
      guard let pointer = dlsym(UnsafeMutableRawPointer(bitPattern: -2), key) else { return nil }
      return unsafeBitCast(pointer, to: T.self)
    }
    guard panel.windowNumber > 0,
      let connect: Connect = locate("CGSMainConnectionID"),
      let make: Create = locate("CGSSpaceCreate"),
      let position: Level = locate("CGSSpaceSetAbsoluteLevel"),
      let show: Visibility = locate("CGSShowSpaces"),
      let hide: Visibility = locate("CGSHideSpaces"),
      let insert: Membership = locate("CGSAddWindowsToSpaces"),
      let remove: Membership = locate("CGSRemoveWindowsFromSpaces"),
      let dispose: Dispose = locate("CGSSpaceDestroy")
    else { return nil }
    connection = connect()
    guard connection != 0 else { return nil }
    id = make(connection, 1, nil)
    guard id != 0, id != UInt64.max else { return nil }
    self.remove = remove
    self.hide = hide
    self.dispose = dispose
    windows = [NSNumber(value: panel.windowNumber)] as CFArray
    groups = [NSNumber(value: id)] as CFArray
    position(connection, id, panel.level.rawValue)
    show(connection, groups)
    insert(connection, windows, groups)
  }

  deinit {
    remove(connection, windows, groups)
    hide(connection, groups)
    dispose(connection, id)
  }
}

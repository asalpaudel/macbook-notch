import AppKit
import AudioToolbox

enum LevelKey: Int, CaseIterable {
  case volumeUp = 0
  case volumeDown = 1
  case brightnessUp = 2
  case brightnessDown = 3
  case mute = 7

  var brightness: Bool { self == .brightnessUp || self == .brightnessDown }

  func next(_ level: Float, fine: Bool) -> Float {
    let step: Float = fine ? 1 / 64 : 1 / 16
    switch self {
    case .mute: return level
    case .volumeUp, .brightnessUp: return min(level + step, 1)
    case .volumeDown, .brightnessDown: return max(level - step, 0)
    }
  }
}

struct LevelReading: Equatable {
  enum Kind { case volume, brightness }
  let kind: Kind
  let value: Float
  var muted = false
  var percent: Int { muted ? 0 : Int((value * 100).rounded()) }
}

struct OutputLevels {
  private let device: AudioDeviceID
  private let volume: AudioObjectPropertySelector
  private static let scope = kAudioDevicePropertyScopeOutput

  private static func address(_ property: AudioObjectPropertySelector) -> AudioObjectPropertyAddress
  {
    .init(mSelector: property, mScope: scope, mElement: kAudioObjectPropertyElementMain)
  }

  private static func writable(_ device: AudioDeviceID, _ property: AudioObjectPropertySelector)
    -> Bool
  {
    var address = address(property)
    var writable: DarwinBoolean = false
    return AudioObjectIsPropertySettable(device, &address, &writable) == noErr && writable.boolValue
  }

  init?() {
    guard let output = AudioHardware.output, output != kAudioObjectUnknown else { return nil }
    let properties = [
      kAudioDevicePropertyVolumeScalar, kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
    ]
    guard let property = properties.first(where: { Self.writable(output, $0) }) else { return nil }
    device = output
    volume = property
  }

  private func set<T>(_ property: AudioObjectPropertySelector, _ value: T) -> Bool {
    var address = Self.address(property)
    return withUnsafeBytes(of: value) {
      AudioObjectSetPropertyData(device, &address, 0, nil, UInt32($0.count), $0.baseAddress!)
        == noErr
    }
  }

  func adjust(_ key: LevelKey, fine: Bool) -> LevelReading? {
    guard !key.brightness,
      let before = AudioHardware.value(device, volume, Float(0), scope: Self.scope),
      (0...1).contains(before)
    else { return nil }
    let mute = kAudioDevicePropertyMute
    let muted = AudioHardware.value(device, mute, UInt32(0), scope: Self.scope) == 1
    if key == .mute {
      guard Self.writable(device, mute), set(mute, UInt32(muted ? 0 : 1)) else { return nil }
      return .init(kind: .volume, value: before, muted: !muted)
    }
    let target = key.next(before, fine: fine)
    if muted && !Self.writable(device, mute) { return nil }
    guard target == before || set(volume, target) else { return nil }
    if muted && !set(mute, UInt32(0)) {
      if target != before { _ = set(volume, before) }
      return nil
    }
    return .init(kind: .volume, value: target)
  }
}

struct BuiltInBrightness {
  private typealias Read = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
  private typealias Write = @convention(c) (CGDirectDisplayID, Float) -> Int32
  private let read: Read
  private let write: Write

  static let shared = BuiltInBrightness()

  private init?() {
    guard
      let library = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
        RTLD_LAZY | RTLD_LOCAL),
      let get = dlsym(library, "DisplayServicesGetBrightness"),
      let set = dlsym(library, "DisplayServicesSetBrightness")
    else { return nil }
    read = unsafeBitCast(get, to: Read.self)
    write = unsafeBitCast(set, to: Write.self)
  }

  func adjust(_ key: LevelKey, display: CGDirectDisplayID, fine: Bool) -> LevelReading? {
    var value: Float = 0
    guard key.brightness, CGDisplayIsBuiltin(display) != 0, CGDisplayIsActive(display) != 0,
      read(display, &value) == 0, (0...1).contains(value)
    else { return nil }
    let target = key.next(value, fine: fine)
    guard value == target || write(display, target) == 0 else { return nil }
    return .init(kind: .brightness, value: target)
  }
}

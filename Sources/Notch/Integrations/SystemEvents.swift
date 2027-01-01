import AppKit
import CoreAudio
import IOKit.ps

struct ChargeCycle {
  private var reported = false
  private var previous: Int?
  mutating func update(plugged: Bool, percent: Int) -> Bool {
    defer { previous = percent }
    if !plugged || percent < 95 { reported = false }
    guard plugged, !reported, percent >= 100 else { return false }
    reported = true
    return previous.map { $0 < 100 } ?? false
  }
}
final class SystemEvents {
  let store: Store
  var previousPower: Bool?
  var device: AudioDeviceID = 0
  private var cycle = ChargeCycle()
  private var source: CFRunLoopSource?
  private var powerCheck = Cadence(), podsCheck = Cadence()
  private var audioListener: AudioObjectPropertyListenerBlock?
  var warned = false
  var readingPods = false
  init(_ store: Store) {
    self.store = store
    source = IOPSNotificationCreateRunLoopSource(
      { context in
        if let context { Unmanaged<SystemEvents>.fromOpaque(context).takeUnretainedValue().power() }
      }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
    if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
    power()
    let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.outputChanged() }
    var address = outputAddress
    if AudioObjectAddPropertyListenerBlock(
      AudioObjectID(kAudioObjectSystemObject), &address, .main, listener) == noErr
    {
      audioListener = listener
    }
    outputChanged()
  }
  private var outputAddress: AudioObjectPropertyAddress {
    .init(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: 0)
  }
  deinit {
    if let source { CFRunLoopSourceInvalidate(source) }
    if let audioListener {
      var address = outputAddress
      AudioObjectRemovePropertyListenerBlock(
        AudioObjectID(kAudioObjectSystemObject), &address, .main, audioListener)
    }
  }
  func sample() {
    let now = ProcessInfo.processInfo.systemUptime
    if powerCheck.due(60, at: now) { power() }
    if UserDefaults.standard.bool(forKey: "pods") {
      if podsCheck.due(120, at: now) { refreshPods() }
    } else if store.airPods != nil {
      store.airPods = nil
    }
    if audioListener == nil { outputChanged() }
  }
  private func outputChanged() {
    var address = outputAddress
    var output: AudioDeviceID = 0
    var bytes: UInt32 = 4
    guard
      AudioObjectGetPropertyData(
        AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &bytes, &output) == noErr,
      output != 0
    else { return }
    if device != output {
      var name: Unmanaged<CFString>?
      address.mSelector = kAudioObjectPropertyName
      bytes = UInt32(MemoryLayout.size(ofValue: name))
      if AudioObjectGetPropertyData(output, &address, 0, nil, &bytes, &name) == noErr,
        let title = name?.takeRetainedValue() as String?, device != 0,
        UserDefaults.standard.bool(forKey: "system"),
        (NSApp.delegate as? AppDelegate)?.panel?.session.suspended != true
      {
        store.flash(.output(title))
        if UserDefaults.standard.bool(forKey: "pods") { refreshPods() }
      }
      device = output
    }
  }
  func refreshPods() {
    guard !readingPods else { return }
    readingPods = true
    DispatchQueue.global(qos: .utility).async {
      let result = AirPods.read()
      DispatchQueue.main.async {
        self.readingPods = false
        guard UserDefaults.standard.bool(forKey: "pods") else { return }
        if let result, self.store.airPods == nil { self.store.flash(.output(result)) }
        self.store.airPods = result
      }
    }
  }
  func power() {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
      let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
    else { return }
    for src in sources {
      guard
        let dict = IOPSGetPowerSourceDescription(info, src)?.takeUnretainedValue()
          as? [String: Any],
        let state = dict[kIOPSPowerSourceStateKey] as? String,
        let level = dict[kIOPSCurrentCapacityKey] as? Int
      else { continue }
      if store.battery != level { store.battery = level }
      let plugged = state == kIOPSACPowerValue
      if let old = previousPower, old != plugged { store.flash(.charge(level, plugged)) }
      if cycle.update(plugged: plugged, percent: level),
        UserDefaults.standard.object(forKey: "chargeComplete") as? Bool != false
      {
        store.show(
          .init(
            title: "Fully charged", text: "Battery reached 100%.", tab: .today, sender: "Battery"))
      }
      if !plugged && level <= 15 {
        if !warned {
          store.show(
            .init(
              title: "Low battery", text: "\(level)% remaining. Connect power soon.", tab: .today))
        }
        warned = true
      } else {
        warned = false
      }
      previousPower = plugged
      break
    }
  }
}

enum AirPods {
  static func read() -> String? {
    let proc = Process()
    let pipe = Pipe()
    proc.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
    proc.arguments = ["SPBluetoothDataType", "-json", "-timeout", "8"]
    proc.standardOutput = pipe
    proc.standardError = FileHandle.nullDevice
    do { try proc.run() } catch { return nil }
    let bytes = pipe.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    return parse(bytes)
  }
  static func parse(_ bytes: Data) -> String? {
    guard let root = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
      let groups = root["SPBluetoothDataType"] as? [[String: Any]]
    else { return nil }
    for group in groups {
      let devices = group["device_connected"] as? [[String: [String: Any]]] ?? []
      for device in devices {
        for (name, details) in device {
          guard
            name.localizedCaseInsensitiveContains("airpods")
              || details["device_batteryLevelLeft"] != nil
              || details["device_minorType"] as? String == "Headphones"
          else { continue }
          var values = [String]()
          for (field, label) in [("Left", "L "), ("Right", "R "), ("Case", "Case "), ("Main", "")] {
            guard let raw = details["device_batteryLevel" + field] else { continue }
            let n = String(describing: raw).filter(\.isNumber)
            if let level = Int(n), (0...100).contains(level) { values.append(label + n + "%") }
          }
          if !values.isEmpty { return values.joined(separator: "  ") }
        }
      }
    }
    return nil
  }
}

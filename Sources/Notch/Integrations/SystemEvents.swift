import AppKit
import AudioToolbox
import CoreAudio
import IOKit.ps

final class SystemEvents {
  let store: Store
  var previousPower: Bool?
  var device: AudioDeviceID = 0
  var lastVolume: Int?
  var count = 0
  var warned = false
  init(_ store: Store) { self.store = store }
  func sample() {
    count += 1
    if count % 10 == 1 { power() }
    guard UserDefaults.standard.bool(forKey: "system") else { return }
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: 0)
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
        let title = name?.takeRetainedValue() as String?, device != 0
      {
        store.flash(.output(title))
      }
      device = output
      lastVolume = nil
    }
    address.mScope = kAudioDevicePropertyScopeOutput
    address.mSelector = kAudioHardwareServiceDeviceProperty_VirtualMainVolume
    var value: Float32 = 0
    bytes = 4
    if AudioObjectGetPropertyData(device, &address, 0, nil, &bytes, &value) == noErr {
      var muted: UInt32 = 0
      address.mSelector = kAudioDevicePropertyMute
      AudioObjectGetPropertyData(device, &address, 0, nil, &bytes, &muted)
      let level = muted == 1 ? 0 : Int((100 * value).rounded())
      if let old = lastVolume, old != level { store.flash(.volume(level)) }
      lastVolume = level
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
      let plugged = state == kIOPSACPowerValue
      if let old = previousPower, old != plugged { store.flash(.charge(level, plugged)) }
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

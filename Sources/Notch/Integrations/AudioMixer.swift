import CoreAudio
import SwiftUI
import os

struct AudioClient: Identifiable, Equatable {
  let name: String
  let pid: pid_t
  let id: AudioObjectID
}
enum AudioHardware {
  static func value<T>(
    _ id: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T,
    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
  ) -> T? {
    var address = AudioObjectPropertyAddress(
      mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    var result = initial
    var length = UInt32(MemoryLayout<T>.size)
    let code = withUnsafeMutableBytes(of: &result) {
      AudioObjectGetPropertyData(id, &address, 0, nil, &length, $0.baseAddress!)
    }
    return code == noErr ? result : nil
  }
  static func text(_ id: AudioObjectID, _ key: AudioObjectPropertySelector) -> String? {
    let initial: Unmanaged<CFString>? = nil
    guard let ref = value(id, key, initial) ?? nil else { return nil }
    return ref.takeRetainedValue() as String
  }
  static var output: AudioDeviceID? {
    value(
      AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice,
      AudioDeviceID(0))
  }
  @available(macOS 14.2, *)
  static func clients() -> [AudioClient] {
    let system = AudioObjectID(kAudioObjectSystemObject)
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var length: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &length) == noErr, length > 0
    else { return [] }
    var ids = Array(repeating: AudioObjectID(0), count: Int(length) / 4)
    guard AudioObjectGetPropertyData(system, &address, 0, nil, &length, &ids) == noErr else {
      return []
    }
    return ids.compactMap { id in
      guard value(id, kAudioProcessPropertyIsRunningOutput, UInt32(0)) == 1,
        let pid = value(id, kAudioProcessPropertyPID, pid_t(0)), pid > 0, pid != getpid(),
        let app = NSRunningApplication(processIdentifier: pid), let name = app.localizedName
      else { return nil }
      return AudioClient(name: name, pid: pid, id: id)
    }.sorted { $0.name < $1.name }
  }
}

final class GainControl {
  private let gain: OSAllocatedUnfairLock<Float>
  private var last: Float
  init(_ value: Float) {
    gain = .init(initialState: value)
    last = value
  }
  func set(_ value: Float) { gain.withLock { $0 = min(1, max(0, value)) } }
  func render(
    _ input: UnsafePointer<Float>, left: UnsafeMutablePointer<Float>,
    right: UnsafeMutablePointer<Float>, stride: Int, frames: Int
  ) {
    guard frames > 0 else { return }
    let target = gain.withLockIfAvailable { $0 } ?? last
    let step = (target - last) / Float(frames)
    for i in 0..<frames {
      last += step
      left[i * stride] = input[2 * i] * last
      right[i * stride] = input[2 * i + 1] * last
    }
    last = target
  }
}

@available(macOS 14.2, *)
private final class ProcessRoute {
  private var device = AudioObjectID(0), tap = AudioObjectID(0)
  private var callback: AudioDeviceIOProcID?
  let gain: GainControl
  let output: AudioDeviceID
  init(_ client: AudioClient, level: Float, output: AudioDeviceID) throws {
    gain = GainControl(level)
    self.output = output
    let unsupported = OperationFailure(
      "Choose a stereo output or check System Audio Recording access.")
    guard let uid = AudioHardware.text(output, kAudioDevicePropertyDeviceUID),
      let format = AudioHardware.value(
        output, kAudioDevicePropertyStreamFormat, AudioStreamBasicDescription(),
        scope: kAudioDevicePropertyScopeOutput),
      format.mChannelsPerFrame == 2, format.mFormatID == kAudioFormatLinearPCM,
      format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32
    else { throw unsupported }
    let description = CATapDescription(stereoMixdownOfProcesses: [client.id])
    description.isPrivate = true
    description.muteBehavior = .mutedWhenTapped
    guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { throw unsupported }
    let config: [String: Any] = [
      kAudioAggregateDeviceNameKey: "Notch · " + client.name,
      kAudioAggregateDeviceUIDKey: UUID().uuidString,
      kAudioAggregateDeviceMainSubDeviceKey: uid, kAudioAggregateDeviceIsPrivateKey: true,
      kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid]],
      kAudioAggregateDeviceTapAutoStartKey: true,
      kAudioAggregateDeviceTapListKey: [
        [kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]
      ],
    ]
    guard AudioHardwareCreateAggregateDevice(config as CFDictionary, &device) == noErr,
      let inputFormat = AudioHardware.value(
        tap, kAudioTapPropertyFormat, AudioStreamBasicDescription()),
      inputFormat.mChannelsPerFrame == 2, inputFormat.mBytesPerFrame == 8,
      inputFormat.mFormatFlags & kAudioFormatFlagIsFloat != 0
    else { throw unsupported }
    let control = gain
    let status = AudioDeviceCreateIOProcIDWithBlock(&callback, device, nil) {
      _, input, _, output, _ in
      guard input.pointee.mNumberBuffers > 0, output.pointee.mNumberBuffers > 0 else { return }
      let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
      let outputs = UnsafeMutableAudioBufferListPointer(output)
      guard let source = inputs.last, source.mNumberChannels == 2,
        let samples = source.mData?.assumingMemoryBound(to: Float.self),
        let l = outputs[0].mData?.assumingMemoryBound(to: Float.self)
      else { return }
      let frames = Int(source.mDataByteSize) / 8
      if outputs[0].mNumberChannels == 2 {
        control.render(
          samples, left: l, right: l + 1, stride: 2,
          frames: min(frames, Int(outputs[0].mDataByteSize) / 8))
      } else if outputs.count == 2, outputs[0].mNumberChannels == 1,
        outputs[1].mNumberChannels == 1,
        let r = outputs[1].mData?.assumingMemoryBound(to: Float.self)
      {
        control.render(
          samples, left: l, right: r, stride: 1,
          frames: min(frames, Int(min(outputs[0].mDataByteSize, outputs[1].mDataByteSize)) / 4))
      }
    }
    guard status == noErr, AudioDeviceStart(device, callback) == noErr else { throw unsupported }
  }
  deinit {
    if let callback {
      AudioDeviceStop(device, callback)
      AudioDeviceDestroyIOProcID(device, callback)
    }
    if device != 0 { AudioHardwareDestroyAggregateDevice(device) }
    if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
  }
}
@Observable final class AudioMixer {
  var clients = [AudioClient]()
  var levels = [AudioObjectID: Float]()
  var problem: String?
  @ObservationIgnored private var routes = [AudioObjectID: AnyObject]()
  func refresh() {
    guard #available(macOS 14.2, *) else {
      problem = "Requires macOS 14.2 or later."
      return
    }
    let next = AudioHardware.clients()
    let output = routes.isEmpty ? nil : AudioHardware.output
    for old in clients {
      guard let route = routes[old.id] as? ProcessRoute,
        !next.contains(old) || route.output != output
      else { continue }
      levels[old.id] = nil
      routes[old.id] = nil
    }
    if clients != next { clients = next }
  }
  func set(_ client: AudioClient, _ level: Float) {
    guard #available(macOS 14.2, *), let device = AudioHardware.output else { return }
    if level >= 1 {
      levels[client.id] = nil
      routes[client.id] = nil
      return
    }
    do {
      if let route = routes[client.id] as? ProcessRoute {
        route.gain.set(level)
      } else {
        guard AudioHardware.clients().contains(client) else {
          refresh()
          return
        }
        routes[client.id] = try ProcessRoute(client, level: level, output: device)
      }
      levels[client.id] = level
      problem = nil
    } catch { problem = error.localizedDescription }
  }
  func reset() {
    routes.removeAll()
    levels.removeAll()
    problem = nil
  }
}
struct MixerView: View {
  let store: Store
  var body: some View {
    let mixer = store.mixer
    VStack(spacing: 12) {
      HStack {
        line("App volume", 16, .semibold)
        Spacer()
        tool("Refresh", "arrow.clockwise", 13, .ash) { mixer.refresh() }
        chip("Reset all", 74, .sky) { mixer.reset() }
      }
      if mixer.clients.isEmpty {
        Spacer()
        glyph("speaker.wave.2", 24, .ash)
        line("Play audio in an app to see it here.", 13, .medium, .ash)
        Spacer()
      } else {
        ScrollView {
          ForEach(mixer.clients) { app in
            let level = mixer.levels[app.id] ?? 1
            HStack(spacing: 10) {
              if let icon = NSRunningApplication(processIdentifier: app.pid)?.icon {
                Image(nsImage: icon).resizable().frame(width: 26, height: 26)
              }
              line(app.name, 13, .medium).frame(width: 113, alignment: .leading)
              tool("Mute or reset", level == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", 13) {
                mixer.set(app, level == 0 ? 1 : 0)
              }
              Meter(value: Double(level), color: .sky, knob: true) { mixer.set(app, Float($0)) }
                .frame(height: 26)
              line("\(Int(level*100))%", 12, .medium, .ash).monospacedDigit().frame(width: 43)
            }.padding(.horizontal, 11).frame(height: 48).background(
              Color.tile, in: RoundedRectangle(cornerRadius: 12))
          }
        }
      }
      Text(
        mixer.problem
          ?? "Adjusting an app uses System Audio Recording. Reset to release its audio route."
      ).font(.caption).foregroundStyle(Color.ash).multilineTextAlignment(.center)
    }.frame(width: 410, height: 240).at(230, 165).onAppear { mixer.refresh() }
  }
}

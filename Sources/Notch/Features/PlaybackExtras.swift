import CoreAudio
import SwiftUI

struct OutputDevice: Identifiable {
  let id: AudioDeviceID
  let name: String

  static func all() -> [Self] {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0
    )
    let system = AudioObjectID(kAudioObjectSystemObject)
    var bytes: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &bytes) == noErr, bytes > 0
    else { return [] }
    var ids = [AudioDeviceID](repeating: 0, count: Int(bytes) / MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(system, &address, 0, nil, &bytes, &ids) == noErr else {
      return []
    }
    return ids.compactMap { id in
      guard AudioHardware.value(id, kAudioDevicePropertyDeviceIsAlive, UInt32(0)) == 1,
        AudioHardware.value(
          id, kAudioDevicePropertyDeviceCanBeDefaultDevice, UInt32(0),
          scope: kAudioDevicePropertyScopeOutput) == 1,
        AudioHardware.value(id, kAudioDevicePropertyIsHidden, UInt32(0)) != 1,
        let name = AudioHardware.text(id, kAudioObjectPropertyName)
      else { return nil }
      return Self(id: id, name: name)
    }
  }

  func select() -> Bool {
    var value = id
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: 0)
    return AudioObjectSetPropertyData(
      AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
      UInt32(MemoryLayout.size(ofValue: value)), &value) == noErr
  }
}

struct OutputPicker: View {
  let store: Store
  @State private var devices = [OutputDevice]()
  @State private var current: AudioDeviceID?
  @State private var failed = false
  func reload() {
    devices = OutputDevice.all()
    current = AudioHardware.output
  }
  var body: some View {
    VStack(spacing: 10) {
      HStack {
        line(
          failed
            ? "Output unavailable. Reconnect and try again." : "System audio • connected devices",
          12, .medium, failed ? .peach : .ash)
        Spacer()
        tool("Refresh devices", "arrow.clockwise", 12) {
          failed = false
          reload()
        }
      }
      ScrollView {
        VStack(spacing: 5) {
          ForEach(devices) { device in
            Button {
              guard device.id != current else { return }
              failed = !device.select()
              if !failed {
                store.mixer.reset()
                current = device.id
              } else {
                reload()
              }
            } label: {
              HStack(spacing: 12) {
                glyph("hifispeaker.fill", 16, device.id == current ? .sky : .ash)
                line(device.name, 14, .medium)
                Spacer()
                if device.id == current { glyph("checkmark.circle.fill", 16, .sky) }
              }.padding(.horizontal, 14).frame(height: 44)
                .background(
                  device.id == current ? Color.sky.opacity(0.14) : Color.tile,
                  in: RoundedRectangle(cornerRadius: 12))
            }.accessibilityAddTraits(device.id == current ? .isSelected : [])
          }
          if devices.isEmpty { line("No available outputs", 13, .medium, .ash) }
        }
      }
      line("Switching output resets app mixer levels.", 11, .regular, .ash)
    }.frame(width: 408, height: 245).at(230, 165).onAppear { reload() }
  }
}

@Observable final class MusicSleep {
  private(set) var end: Date?
  @ObservationIgnored private var timer: Timer?
  @ObservationIgnored private var action: (() -> Void)?
  func schedule(minutes: Int, now: Date = Date(), pause: @escaping () -> Void) {
    cancel()
    let deadline = now.addingTimeInterval(Double(minutes) * 60)
    end = deadline
    action = pause
    let wake = Timer(fire: deadline, interval: 0, repeats: false) { [weak self] _ in
      self?.expire(Date())
    }
    timer = wake
    RunLoop.main.add(wake, forMode: .common)
  }
  func expire(_ now: Date) {
    guard let end, now >= end else { return }
    let pause = action
    cancel()
    pause?()
  }
  func cancel() {
    timer?.invalidate()
    timer = nil
    action = nil
    end = nil
  }
  deinit { timer?.invalidate() }
}

struct SleepMenu: View {
  let player: Player
  var body: some View {
    Menu("Sleep timer") {
      if let end = player.sleep.end {
        Button("Cancel • " + end.formatted(date: .omitted, time: .shortened)) {
          player.sleep.cancel()
        }
        Divider()
      }
      ForEach([5, 10, 15, 30, 45, 60, 90], id: \.self) { n in
        Button("Pause in \(n) minutes") { player.scheduleSleep(n) }
      }
    }
  }
}

struct CompactLyric: View {
  let player: Player
  @Environment(\.accessibilityReduceMotion) private var reduced
  var body: some View {
    let lines = player.lyrics
    let changes = Lyric.changes(lines, position: player.position, playing: true, now: .now)
    TimelineView(.explicit(changes)) { _ in
      let position = player.position
      let current = lines.last { $0.time <= position }
      line(
        current?.text ?? player.track?.title ?? "", 12.5, .semibold, current == nil ? .ash : .white
      )
      .id(current?.time).transition(.opacity)
      .frame(maxWidth: .infinity)
      .animation(reduced ? nil : .easeInOut(duration: 0.18), value: current?.time)
    }.padding(.horizontal, 18).frame(height: 26)
  }
}

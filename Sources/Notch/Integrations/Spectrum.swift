import CoreAudio
import SwiftUI

enum ArtworkColor {
  static func thumbnail(_ data: Data) -> NSImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: 240,
        ] as CFDictionary)
    else { return nil }
    return NSImage(cgImage: image, size: .zero)
  }
  static func tint(_ image: NSImage?) -> Color {
    guard let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil),
      let ctx = CGContext(
        data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let bytes = ctx.data?.assumingMemoryBound(to: UInt8.self)
    else { return .peach }
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 16, height: 16))
    var result = Color.peach
    var score = 0.1
    for i in stride(from: 0, to: 1024, by: 4) {
      let r = Double(bytes[i]) / 255
      let g = Double(bytes[i + 1]) / 255
      let b = Double(bytes[i + 2]) / 255
      let value = max(r, g, b) - min(r, g, b)
      if value > score {
        score = value
        let scale = 0.62 / max(r, g, b)
        result = Color(red: 0.38 + r * scale, green: 0.38 + g * scale, blue: 0.38 + b * scale)
      }
    }
    return result
  }
}

@Observable final class Spectrum {
  var levels: [Double]?
  var problem: String?
  @ObservationIgnored private var tap: AnyObject?
  func update(_ enabled: Bool) {
    guard enabled else {
      guard tap != nil || levels != nil || problem != nil else { return }
      tap = nil
      levels = nil
      problem = nil
      return
    }
    guard #available(macOS 14.2, *), tap == nil, problem == nil else { return }
    let listener = SystemAudioTap()
    tap = listener
    do {
      try listener.start { [weak self, weak listener] bands in
        DispatchQueue.main.async { [weak self, weak listener] in
          guard let self, let listener, self.tap === listener else { return }
          self.levels = bands
        }
      }
    } catch {
      tap = nil
      problem = "Live audio is unavailable. Check Screen & System Audio Recording permission."
    }
  }
  static func bands(_ samples: UnsafePointer<Float>, count: Int, channels: Int, rate: Double)
    -> [Double]
  {
    let analyzer = FrequencyAnalyzer(rate: rate, framesPerSecond: 60)
    return analyzer?.push(samples, frames: count, channels: channels)
      ?? Array(repeating: 3, count: 6)
  }
}

@available(macOS 14.2, *)
private final class SystemAudioTap {
  private var tap = AudioObjectID(0), device = AudioObjectID(0)
  private var callback: AudioDeviceIOProcID?
  private let queue = DispatchQueue(label: "Notch.spectrum")

  func start(_ publish: @escaping ([Double]) -> Void) throws {
    let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
    description.isPrivate = true
    let failed = OperationFailure("Audio tap unavailable")
    guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { throw failed }
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var format = AudioStreamBasicDescription()
    var size = UInt32(MemoryLayout.size(ofValue: format))
    guard AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format) == noErr,
      format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
      format.mBitsPerChannel == 32, format.mSampleRate > 0
    else { throw failed }
    guard
      let analyzer = FrequencyAnalyzer(
        rate: format.mSampleRate,
        framesPerSecond: ProcessInfo.processInfo.isLowPowerModeEnabled ? 12 : 24)
    else { throw failed }
    let config: [String: Any] = [
      kAudioAggregateDeviceNameKey: "MacBook Notch waveform",
      kAudioAggregateDeviceUIDKey: UUID().uuidString, kAudioAggregateDeviceIsPrivateKey: true,
      kAudioAggregateDeviceTapAutoStartKey: true,
      kAudioAggregateDeviceTapListKey: [
        [kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]
      ],
    ]
    guard AudioHardwareCreateAggregateDevice(config as CFDictionary, &device) == noErr else {
      throw failed
    }
    let status = AudioDeviceCreateIOProcIDWithBlock(&callback, device, queue) {
      _, input, _, _, _ in
      let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
      guard let first = buffers.first, first.mNumberChannels > 0,
        let samples = first.mData?.assumingMemoryBound(to: Float.self)
      else { return }
      let channels = Int(first.mNumberChannels)
      let second =
        channels == 1 && buffers.count > 1 && buffers[1].mDataByteSize == first.mDataByteSize
        ? buffers[1].mData?.assumingMemoryBound(to: Float.self) : nil
      if let levels = analyzer.push(
        samples, frames: Int(first.mDataByteSize) / 4 / channels, channels: channels, second: second
      ) {
        publish(levels)
      }
    }
    guard status == noErr, AudioDeviceStart(device, callback) == noErr else { throw failed }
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

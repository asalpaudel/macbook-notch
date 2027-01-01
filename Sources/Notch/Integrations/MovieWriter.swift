import AVFoundation
import ScreenCaptureKit

struct RecordingTime {
  private var started: Double?
  private var accumulated = 0.0
  mutating func resume(_ now: Double) { if started == nil { started = now } }
  mutating func pause(_ now: Double) {
    accumulated = elapsed(now)
    started = nil
  }
  func elapsed(_ now: Double) -> Double { accumulated + (started.map { max(0, now - $0) } ?? 0) }
}

final class MovieWriter: NSObject, SCStreamOutput, SCStreamDelegate {
  let queue = DispatchQueue(label: "Notch.movie", qos: .userInitiated)
  let filter: SCContentFilter
  let configuration = SCStreamConfiguration()
  private let writer: AVAssetWriter
  private let input: AVAssetWriterInput
  private let pixels: AVAssetWriterInputPixelBufferAdaptor
  private var time = RecordingTime()
  private var last = CMTime.invalid
  private weak var source: SCStream?
  private let failed: (SCStream) -> Void

  init(
    display: SCDisplay, app: SCRunningApplication, file: URL, failed: @escaping (SCStream) -> Void
  ) throws {
    self.failed = failed
    filter = SCContentFilter(display: display, excludingApplications: [app], exceptingWindows: [])
    let scale = min(1, 1920 / Double(display.width), 1080 / Double(display.height))
    let width = Int(Double(display.width) * scale / 2) * 2
    let height = Int(Double(display.height) * scale / 2) * 2
    configuration.width = width
    configuration.height = height
    configuration.minimumFrameInterval = CMTime(value: 1, timescale: 24)
    configuration.queueDepth = 3
    configuration.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
    configuration.capturesAudio = false
    writer = try AVAssetWriter(outputURL: file, fileType: .mov)
    input = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
      ])
    input.expectsMediaDataInRealTime = true
    pixels = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input, sourcePixelBufferAttributes: nil)
    guard writer.canAdd(input) else { throw OperationFailure("Video encoding unavailable.") }
    writer.add(input)
    guard writer.startWriting() else { throw OperationFailure("Could not create a movie.") }
    writer.startSession(atSourceTime: .zero)
  }

  func makeStream() throws -> SCStream {
    let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
    try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
    queue.sync {
      source = stream
      time.resume(ProcessInfo.processInfo.systemUptime)
    }
    return stream
  }
  func pause() {
    queue.sync {
      source = nil
      time.pause(ProcessInfo.processInfo.systemUptime)
    }
  }
  func stream(_ stream: SCStream, didStopWithError error: Error) {
    DispatchQueue.main.async { self.failed(stream) }
  }
  func stream(
    _ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType
  ) {
    guard stream === source, type == .screen, buffer.isValid,
      let frames = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false)
        as? [[SCStreamFrameInfo: Any]],
      let status = frames.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue,
      let image = buffer.imageBuffer
    else { return }
    if writer.status == .failed {
      source = nil
      DispatchQueue.main.async { self.failed(stream) }
      return
    }
    guard input.isReadyForMoreMediaData else { return }
    let elapsed = time.elapsed(ProcessInfo.processInfo.systemUptime)
    let stamp = last.isValid ? CMTime(seconds: elapsed, preferredTimescale: 600) : .zero
    guard !last.isValid || stamp > last else { return }
    if pixels.append(image, withPresentationTime: stamp) {
      last = stamp
    } else {
      source = nil
      DispatchQueue.main.async { self.failed(stream) }
    }
  }
  func finish() async -> Bool {
    guard writer.status == .writing, last.isValid else {
      if writer.status == .writing { writer.cancelWriting() }
      return false
    }
    let length = max(last.seconds + 1 / 24, time.elapsed(ProcessInfo.processInfo.systemUptime))
    writer.endSession(atSourceTime: CMTime(seconds: length, preferredTimescale: 600))
    input.markAsFinished()
    await writer.finishWriting()
    return writer.status == .completed
  }
}

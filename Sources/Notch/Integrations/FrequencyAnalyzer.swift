import Accelerate
import Foundation

final class FrequencyAnalyzer {
  private static let length = 1024
  private static let edges = [35.0, 145, 370, 940, 2200, 5600, 17000]
  private let transform: vDSP_DFT_Setup
  private let ranges: [Range<Int>]
  private var window = [Float](repeating: 0, count: length)
  private var samples = [Float](repeating: 0, count: length)
  private let zeros = [Float](repeating: 0, count: length)
  private var real = [Float](repeating: 0, count: length)
  private var output = [Float](repeating: 0, count: length)
  private var imaginary = [Float](repeating: 0, count: length)
  private var last = [Double](repeating: 3, count: 6)
  private var cursor = 0
  private var pending = 0
  private let interval: Int
  init?(rate: Double, framesPerSecond: Int) {
    guard rate > 0, framesPerSecond > 0,
      let setup = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(Self.length), .FORWARD)
    else { return nil }
    transform = setup
    interval = max(Self.length, Int(rate / Double(framesPerSecond)))
    let boundaries = Self.edges.map {
      min(Self.length / 2, max(1, Int(ceil($0 * Double(Self.length) / rate))))
    }
    ranges = zip(boundaries, boundaries.dropFirst()).map { $0..<$1 }
    vDSP_hann_window(&window, vDSP_Length(Self.length), Int32(vDSP_HANN_NORM))
  }
  deinit { vDSP_DFT_DestroySetup(transform) }
  func push(
    _ data: UnsafePointer<Float>, frames: Int, channels: Int, second: UnsafePointer<Float>? = nil
  ) -> [Double]? {
    guard channels > 0, frames > 0 else { return nil }
    for frame in 0..<frames {
      let l = data[frame * channels]
      let r = second?[frame] ?? (channels > 1 ? data[frame * channels + 1] : l)
      samples[cursor] = (l + r) * 0.5
      cursor = (cursor + 1) & (Self.length - 1)
    }
    pending += frames
    guard pending >= interval else { return nil }
    pending %= interval
    var sorted = cursor
    for index in window.indices {
      real[index] = samples[sorted] * window[index]
      sorted = (sorted + 1) & (Self.length - 1)
    }
    vDSP_DFT_Execute(transform, real, zeros, &output, &imaginary)
    for (band, range) in ranges.enumerated() {
      var energy: Float = 0
      for i in range { energy += output[i] * output[i] + imaginary[i] * imaginary[i] }
      let magnitude = sqrt(Double(energy)) / Double(Self.length)
      let target = 3 + min(16, log1p(magnitude * 450) * 5)
      last[band] += (target - last[band]) * (target > last[band] ? 0.88 : 0.34)
    }
    return last
  }
}

import Darwin
import SwiftUI

struct Cadence {
  private var last: TimeInterval?
  mutating func due(_ interval: TimeInterval, at time: TimeInterval) -> Bool {
    if let last, time >= last, time - last < interval - 0.05 { return false }
    last = time
    return true
  }
}

struct ProcessSample {
  let time: Double
  let cpu: Double
  let memory: UInt64
  func usage(since old: Self) -> Double {
    guard time > old.time else { return 0 }
    return max(0, 100 * (cpu - old.cpu) / (time - old.time))
  }
  static func read() -> Self? {
    var info = task_vm_info_data_t()
    let capacity = MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size
    var count = mach_msg_type_number_t(capacity)
    let status = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: capacity) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    var r = rusage()
    guard status == KERN_SUCCESS, getrusage(RUSAGE_SELF, &r) == 0 else { return nil }
    func seconds(_ value: timeval) -> Double { Double(value.tv_sec) + Double(value.tv_usec) / 1e6 }
    return Self(
      time: ProcessInfo.processInfo.systemUptime, cpu: seconds(r.ru_utime) + seconds(r.ru_stime),
      memory: info.phys_footprint)
  }
}

struct ResourceView: View {
  let session: Session
  @State private var open = false
  @State private var sample: ProcessSample?
  @State private var usage: Double?
  var body: some View {
    Section("Performance") {
      DisclosureGroup("Resource usage", isExpanded: $open) {
        if open {
          HStack(spacing: 18) {
            metric("CPU", usage.map { String(format: "%.1f%%", $0) } ?? "—")
            metric(
              "Memory", sample.map { String(format: "%.1f MB", Double($0.memory) / 1e6) } ?? "—")
            metric("Mode", session.idling ? "Idle" : "Active")
          }.padding(.vertical, 6)
            .task {
              sample = .read()
              usage = nil
              while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                if let next = ProcessSample.read() {
                  usage = sample.map { next.usage(since: $0) }
                  sample = next
                }
              }
            }
          Text(
            "CPU is per core. Memory shows this app’s footprint. Measurements stop when you close this section."
          ).font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }
  func metric(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(label).font(.caption).foregroundStyle(.secondary)
      Text(value).font(.title3.weight(.medium)).monospacedDigit()
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

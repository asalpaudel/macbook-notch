import SwiftUI

enum ActivityKind: String, CaseIterable {
  case build, codex, claude
  var label: String { self == .claude ? "Claude Code" : rawValue.capitalized }
  var icon: String {
    switch self {
    case .build: "hammer.fill"
    case .codex: "terminal.fill"
    case .claude: "sparkles"
    }
  }
}
struct Activity: Equatable {
  enum State: String { case running, passed, failed }
  let kind: ActivityKind
  let state: State
  let date: Date
  static func read(_ folder: URL, _ kind: ActivityKind) -> Activity? {
    let url = folder.appending(path: kind.rawValue)
    guard
      let attributes = try? url.resourceValues(forKeys: [
        .contentModificationDateKey, .fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey,
      ]),
      attributes.isRegularFile == true, attributes.isSymbolicLink == false,
      (attributes.fileSize ?? 0) < 64,
      let date = attributes.contentModificationDate, date.timeIntervalSinceNow > -86400,
      let contents = try? String(contentsOf: url, encoding: .utf8)
    else { return nil }
    let parts = contents.split(whereSeparator: \.isWhitespace)
    guard parts.count == 2, let status = State(rawValue: String(parts[0])),
      let pid = pid_t(parts[1]), pid >= 0
    else { return nil }
    if status == .running {
      if pid > 0 && kill(pid, 0) != 0 { return nil }
      if pid == 0 && date.timeIntervalSinceNow < -3600 { return nil }
    }
    return Activity(kind: kind, state: status, date: date)
  }
}
@Observable final class DeveloperActivity {
  var events = [Activity]()
  var active: Activity? { events.first { $0.state == .running } }
  func check(_ store: Store) {
    let folder = store.root.appending(path: "Activity")
    let next = ActivityKind.allCases.compactMap { Activity.read(folder, $0) }
    guard events != next else { return }
    if let build = next.first(where: { $0.kind == .build }), !events.contains(build),
      build.state != .running, build.date.timeIntervalSinceNow > -3
    {
      store.show(
        .init(
          title: build.state == .passed ? "Build succeeded" : "Build failed",
          text: "Open your terminal for the build output.", tab: .today, sender: "Build"))
    }
    events = next
  }
}
struct LocalServer: Identifiable {
  let name: String
  let port: Int
  var id: Int { port }
  var url: URL { URL(string: "http://localhost:\(port)")! }
  static func parse(_ string: String) -> [LocalServer] {
    var name = ""
    var seen = Set<Int>()
    var servers = [LocalServer]()
    for line in string.split(separator: "\n") {
      if line.first == "c" { name = String(line.dropFirst()) }
      guard line.first == "n", let index = line.lastIndex(of: ":"),
        ["127.0.0.1", "[::1]", "*", "0.0.0.0", "[::]"].contains(
          String(line.dropFirst().prefix(upTo: index))),
        let port = Int(line[line.index(after: index)...]), (1...65535).contains(port),
        seen.insert(port).inserted
      else { continue }
      servers.append(.init(name: name, port: port))
    }
    return servers.sorted { $0.port < $1.port }
  }
  static func list() async throws -> [LocalServer] {
    let proc = Process()
    let pipe = Pipe()
    proc.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
    proc.arguments = ["-nP", "-a", "-u", String(getuid()), "-iTCP", "-sTCP:LISTEN", "-Fpcn"]
    proc.standardOutput = pipe
    proc.standardError = FileHandle.nullDevice
    try proc.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    guard proc.terminationStatus <= 1 else {
      throw OperationFailure("Could not read local listeners.")
    }
    return parse(String(decoding: data, as: UTF8.self))
  }
}
struct DeveloperView: View {
  let activity: DeveloperActivity
  @State private var servers = [LocalServer]()
  @State private var refresh = 0
  @State private var message = "Reading local ports…"
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        ForEach(ActivityKind.allCases, id: \.self) { kind in
          let event = activity.events.first { $0.kind == kind }
          VStack(alignment: .leading, spacing: 6) {
            Label(kind.label, systemImage: kind.icon).font(.headline)
            Text(event?.state.rawValue.capitalized ?? "Idle")
              .foregroundStyle(
                event?.state == .failed ? Color.red : event == nil ? .secondary : .green)
          }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(
            .quaternary, in: RoundedRectangle(cornerRadius: 12))
        }
      }
      HStack {
        Text("Use notch-activity to report commands or hook events.").font(.caption)
        Spacer()
        Button("Show helper") {
          if let url = Bundle.main.url(forResource: "notch-activity", withExtension: nil) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
          }
        }
      }
      Divider()
      HStack {
        Text("Localhost").font(.title3.bold())
        Spacer()
        Button("Refresh", systemImage: "arrow.clockwise") { refresh += 1 }
      }
      Text("Your listening TCP ports. Only open known HTTP servers.").font(.caption)
        .foregroundStyle(.secondary)
      List(servers) { server in
        HStack {
          Text(server.name)
          Spacer()
          Text(":\(server.port)").monospacedDigit().foregroundStyle(.secondary)
          Button("Copy") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(server.url.absoluteString, forType: .string)
          }
          Button("Open") { NSWorkspace.shared.open(server.url) }
        }.padding(.vertical, 4)
      }.overlay { if servers.isEmpty { Text(message).foregroundStyle(.secondary) } }
    }.padding(20).frame(width: 500, height: 460)
      .task(id: refresh) {
        do {
          servers = try await LocalServer.list()
          message = "No local listeners found."
        } catch { message = error.localizedDescription }
      }
  }
}

import AppKit

enum Tab: String, CaseIterable {
  case music = "Music"
  case shelf = "Shelf"
  case notes = "Notes"
  case clips = "Clips"
  case today = "Today"
  var icon: String {
    switch self {
    case .music: "music.note"
    case .shelf: "tray.fill"
    case .notes: "note.text"
    case .clips: "clipboard.fill"
    case .today: "calendar"
    }
  }
}
struct Note: Codable, Identifiable {
  var id = UUID()
  var title = ""
  var body = ""
  var pinned = false
  var date = Date()
  var sealed: Data?
  var name: String {
    if sealed != nil { return "Locked note" }
    return title.isEmpty
      ? String(body.prefix(44)).components(separatedBy: "\n")[0].nonempty ?? "Untitled" : title
  }
}
extension String {
  var nonempty: String? { isEmpty ? nil : self }
}
struct Item: Codable, Identifiable {
  var id = UUID()
  var url: URL
  var date = Date()
  var pinned = false
}
struct Todo: Codable, Identifiable {
  var id = UUID()
  var text: String
  var done = false
}
struct Library: Codable {
  var notes: [Note] = []
  var shelf: [Item] = []
  var collections: [String: [Item]]?
  var selectedShelf: String?
  var destinations: [URL]?
  var tasks: [Todo] = []
  var hearts: Set<String> = []
  var end: Date?
  var paused: TimeInterval?
  var timers: [Countdown]?
  var duration = 1500
  func remaining(_ now: Date) -> Int? {
    guard let t = end?.timeIntervalSince(now) ?? paused else { return nil }
    return max(0, Int(ceil(t)))
  }
  mutating func prune(_ now: Date, hours: Int) {
    guard hours > 0 else { return }
    shelf.removeAll { !$0.pinned && now.timeIntervalSince($0.date) >= Double(hours) * 3600 }
  }
  mutating func add(_ urls: [URL]) {
    insert(urls, into: currentShelf)
  }
}
struct Clip: Identifiable {
  let id = UUID()
  var text: String?
  var image: NSImage?
  var cost = 0
  var recognized: String?
  var date = Date()
  var pinned = false
}
struct Notice: Identifiable {
  let id = UUID()
  var title: String
  var text: String
  var tab: Tab
  var sender = "MacBook Notch"
  var isSample = false
  var messenger: Messenger?
  var closeBanner: (() -> Void)?
}
enum HUD: Hashable {
  case charge(Int, Bool)
  case output(String)
}
struct Meeting {
  var title: String
  var start: Date
  var end: Date
  var url: URL?
}
func clock(_ seconds: Int) -> String {
  String(format: "%d:%02d", max(0, seconds) / 60, max(0, seconds) % 60)
}

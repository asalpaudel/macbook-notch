import SwiftUI

enum ToolPage: String, Hashable {
  case palette = "Quick actions"
  case timers = "Timers"
  case activities = "Live now"
  case prompt = "Prompter"
  case mixer = "Mixer"
  case outputs = "Output"
  case files = "File actions"
}
struct ToolsView: View {
  let session: Session
  let page: ToolPage
  var body: some View {
    ZStack {
      tool("Back", "chevron.left", 14, .sky) {
        session.open()
        session.held = false
        session.editing = false
      }.at(30, 19)
      line(page.rawValue, 13, .semibold).left(49, 19, 88)
      tool(page == .timers ? "Search" : "Timers", page == .timers ? "magnifyingglass" : "timer") {
        session.tools(page == .timers ? .palette : .timers)
      }.at(387, 19)
      tool("Close", "xmark") { session.close() }.at(425, 19)
      switch page {
      case .palette: Palette(session: session)
      case .timers: TimersView(store: session.store)
      case .activities: ActivityList(session: session)
      case .prompt: Teleprompter(session: session)
      case .mixer: MixerView(store: session.store)
      case .outputs: OutputPicker(store: session.store)
      case .files: DropActions(session: session)
      }
    }
  }
}

struct PaletteItem: Identifiable {
  let id: String
  let label: String
  let icon: String
  let kind: String
  let run: () -> Void
}
struct Palette: View {
  let session: Session
  @State private var query = ""
  @State private var selected = 0
  @FocusState private var focused: Bool
  var store: Store { session.store }
  func matches() -> [PaletteItem] {
    var items = [PaletteItem]()
    func add(
      _ id: String, _ title: String, _ icon: String, _ kind: String, _ keywords: String = "",
      run: @escaping () -> Void
    ) {
      if query.isEmpty
        || (title + " " + kind + " " + keywords).localizedCaseInsensitiveContains(query)
      {
        items.append(.init(id: id, label: title, icon: icon, kind: kind, run: run))
      }
    }
    if let answer = Conversion.evaluate(query) ?? Calculation.evaluate(query), answer != query {
      items.append(
        .init(id: "math", label: "= " + answer, icon: "equal.circle", kind: "Copy answer") {
          store.history.copy(Clip(text: answer))
          session.close()
        })
    }
    add("note", "Create note", "square.and.pencil", "Action") { session.newNote() }
    add("timers", "Manage timers", "timer", "Action") { session.tools(.timers) }
    add("activities", "Live activities", "waveform.path.ecg", "Action") {
      session.tools(.activities)
    }
    add("outputs", "Switch audio output", "airplayaudio", "Audio", "AirPods speakers") {
      session.tools(.outputs)
    }
    if store.player.track != nil {
      for minutes in [15, 30, 60] {
        add("sleep-\(minutes)", "Sleep timer • \(minutes) min", "moon", "Music", "pause") {
          store.player.scheduleSleep(minutes)
          session.close()
        }
      }
      if store.player.sleep.end != nil {
        add("sleep-stop", "Cancel sleep timer", "moon", "Music") { store.player.sleep.cancel() }
      }
    }
    add("mixer", "App volume mixer", "slider.horizontal.3", "Audio") { session.tools(.mixer) }
    add("prompter", "Teleprompter", "text.alignleft", "Notes") { session.tools(.prompt) }
    add("record", "Record main display", "record.circle", "Action") {
      session.close()
      store.recording.start(store)
    }
    add("privacy", "Enable privacy mode", "eye.slash", "Action") {
      (NSApp.delegate as? AppDelegate)?.togglePrivacy()
    }
    add("settings", "Open Settings", "gearshape", "Action") {
      session.close()
      (NSApp.delegate as? AppDelegate)?.configure()
    }
    if store.player.track != nil {
      add("play", "Play or pause", "playpause.fill", "Music") {
        store.player.refresh(.toggle)
        session.close()
      }
    }
    if let meeting = store.agenda.meeting, let url = meeting.url {
      add("meeting", "Join " + meeting.title, "video", "Calendar") {
        session.close()
        NSWorkspace.shared.open(url)
      }
    }
    for tab in session.tabs {
      add(tab.rawValue, tab.rawValue, tab.icon, "Tab") { session.open(tab) }
    }
    for note in store.data.notes where note.sealed == nil {
      add(note.id.uuidString, note.name, "note.text", "Note", note.body) {
        session.open(.notes)
        session.noteID = note.id
      }
    }
    for item in store.data.shelf + (store.data.collections ?? [:]).values.flatMap({ $0 }) {
      add(item.id.uuidString, item.url.lastPathComponent, "doc", "Show in Finder") {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
        session.close()
      }
    }
    for clip in store.history.clips {
      add(clip.id.uuidString, clip.text ?? "Image", "clipboard", "Copy clip", clip.recognized ?? "")
      {
        store.history.copy(clip)
        session.close()
      }
    }
    return items
  }
  var body: some View {
    let results = matches()
    ZStack {
      HStack {
        glyph("magnifyingglass", 14, .ash)
        TextField("Search, calculate or convert • 10 km to mi", text: $query).textFieldStyle(.plain)
          .focused($focused)
          .onSubmit { if results.indices.contains(selected) { results[selected].run() } }
          .onChange(of: query) { _, _ in selected = 0 }
          .onKeyPress(.downArrow) {
            selected = min(selected + 1, max(0, results.count - 1))
            return .handled
          }
          .onKeyPress(.upArrow) {
            selected = max(0, selected - 1)
            return .handled
          }
        line("⌘K", 12, .medium, .ash)
      }.padding(.horizontal, 12).frame(width: 418, height: 36).background(
        Color.tile, in: RoundedRectangle(cornerRadius: 11)
      ).at(230, 62)
      if results.isEmpty { line("No matches", 14, .medium, .ash).at(230, 175) }
      ScrollViewReader { reader in
        ScrollView {
          LazyVStack(spacing: 2) {
            ForEach(Array(results.enumerated()), id: \.element.id) { index, item in
              Button(action: item.run) {
                HStack(spacing: 10) {
                  glyph(item.icon, 14, .sky).frame(width: 22)
                  line(item.label, 13, .medium)
                  Spacer()
                  line(item.kind, 11, .medium, .ash)
                  if selected == index { glyph("return", 11, .ash) }
                }.padding(.horizontal, 10).frame(height: 36).background(
                  selected == index ? Color(0x192f46) : .clear,
                  in: RoundedRectangle(cornerRadius: 9))
              }.id(index)
            }
          }
        }.onChange(of: selected) { _, i in reader.scrollTo(i) }
      }.frame(width: 418, height: 203).at(230, 190)
    }.onAppear {
      session.takeFocus?()
      focused = true
    }
  }
}
struct TimersView: View {
  let store: Store
  @State private var name = ""
  @State private var minutes = 5
  var body: some View {
    ZStack {
      HStack {
        TextField("Timer name", text: $name).textFieldStyle(.plain)
        Stepper("\(minutes) min", value: $minutes, in: 1...1440).fixedSize()
        chip("Start", 68, .peach) {
          var items = store.timers
          items.append(
            Countdown(
              name: name.trimmingCharacters(in: .whitespacesAndNewlines).nonempty
                ?? "\(minutes) minute timer", end: Date().addingTimeInterval(Double(minutes) * 60)))
          store.data.timers = items
          name = ""
        }
      }.padding(.horizontal, 10).frame(width: 418, height: 40).background(
        Color.tile, in: RoundedRectangle(cornerRadius: 10)
      ).at(230, 66)
      if store.timers.isEmpty {
        line("Start a timer alongside your focus session.", 13, .medium, .ash).at(230, 178)
      }
      TimelineView(.periodic(from: .now, by: 1)) { context in
        ScrollView {
          VStack(spacing: 4) {
            ForEach(store.timers) { timer in
              HStack {
                glyph("timer", 14, .peach)
                line(timer.name, 14, .medium)
                Spacer()
                line(clock(timer.remaining(context.date)), 16, .semibold).monospacedDigit()
                tool(
                  timer.paused == nil ? "Pause" : "Resume",
                  timer.paused == nil ? "pause.fill" : "play.fill"
                ) {
                  if let i = store.timers.firstIndex(where: { $0.id == timer.id }) {
                    store.data.timers?[i].toggle(Date())
                  }
                }
                tool("Remove", "xmark", 12) { store.data.timers?.removeAll { $0.id == timer.id } }
              }.frame(height: 37)
            }
          }
        }
      }.frame(width: 410, height: 185).at(230, 192)
    }
  }
}

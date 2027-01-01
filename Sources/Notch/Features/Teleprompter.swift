import SwiftUI

struct Teleprompter: View {
  let session: Session
  @AppStorage("promptSpeed") private var speed = 35.0
  @AppStorage("promptSize") private var size = 23.0
  @State private var running = false
  @State private var progress = 0.0
  @State private var restart = 0
  var body: some View {
    ZStack {
      if let script = session.script {
        ScriptScroller(
          text: script, size: size, speed: speed, playing: $running, progress: $progress,
          restart: restart
        )
        .frame(width: 404, height: 180)
        .mask(
          LinearGradient(
            stops: [
              .init(color: .clear, location: 0), .init(color: .black, location: 0.12),
              .init(color: .black, location: 0.88), .init(color: .clear, location: 1),
            ], startPoint: .top, endPoint: .bottom)
        )
        .at(230, 132)
        Meter(value: progress, color: .sky).frame(width: 402, height: 5).at(230, 236)
        HStack(spacing: 9) {
          tool("Restart", "backward.end.fill", 14, .ash) { restart += 1 }
          Button {
            if progress >= 1 { restart += 1 }
            running.toggle()
          } label: {
            glyph(running ? "pause.fill" : "play.fill", 15, .black).frame(width: 34, height: 34)
              .background(.white, in: Circle())
          }
          glyph("speedometer", 14, .ash)
          Slider(value: $speed, in: 10...95).frame(width: 96).controlSize(.small)
            .accessibilityLabel("Scroll speed")
          line("\(Int(speed)) pt/s", 11, .regular, .ash).monospacedDigit().frame(width: 54)
          Spacer()
          tool("Smaller text", "textformat.size.smaller", 14, .white) { size = max(16, size - 2) }
          tool("Larger text", "textformat.size.larger", 14, .white) { size = min(38, size + 2) }
        }.frame(width: 406).at(230, 270)
      } else {
        glyph("text.alignleft", 30, .sky).at(230, 102)
        line("Choose an unlocked note to read", 15, .semibold).at(230, 151)
        Menu("Choose script") {
          ForEach(session.store.data.notes.filter { $0.sealed == nil && !$0.body.isEmpty }) {
            note in
            Button(note.name) { session.script = note.body }
          }
          Button("Write a new note") { session.newNote() }
        }.fixedSize().at(230, 192)
      }
    }
  }
}
private struct ScriptScroller: NSViewRepresentable {
  let text: String
  let size: Double
  let speed: Double
  @Binding var playing: Bool
  @Binding var progress: Double
  let restart: Int
  func makeNSView(context: Context) -> Reader { Reader() }
  func updateNSView(_ view: Reader, context: Context) {
    view.update(text, size: size, speed: speed, playing: playing, restart: restart) { fraction in
      progress = fraction
      if fraction >= 1 { playing = false }
    }
  }
  static func dismantleNSView(_ nsView: Reader, coordinator: ()) { nsView.stop() }
  final class Reader: NSScrollView {
    private let script = NSTextView()
    private var pointSize = 0.0, rate = 0.0, offset = 0.0, last = 0.0
    private var sequence = 0
    private var timer: Timer?
    private var report: ((Double) -> Void)?
    private var distance: Double { max(1, script.frame.height - contentSize.height) }
    init() {
      super.init(frame: NSRect(x: 0, y: 0, width: 404, height: 180))
      drawsBackground = false
      script.drawsBackground = false
      script.isEditable = false
      script.isSelectable = false
      script.textContainerInset = NSSize(width: 0, height: 66)
      script.textContainer?.containerSize = NSSize(
        width: 404, height: CGFloat.greatestFiniteMagnitude)
      documentView = script
    }
    required init?(coder: NSCoder) { nil }
    func update(
      _ value: String, size: Double, speed: Double, playing: Bool, restart: Int,
      report: @escaping (Double) -> Void
    ) {
      self.report = report
      rate = speed
      if pointSize != size || script.string != value {
        let fraction = offset / distance
        pointSize = size
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 7
        paragraph.alignment = .center
        script.textStorage?.setAttributedString(
          NSAttributedString(
            string: value,
            attributes: [
              .font: NSFont.systemFont(ofSize: size, weight: .semibold),
              .foregroundColor: NSColor.white, .paragraphStyle: paragraph,
            ]))
        if let layout = script.layoutManager, let container = script.textContainer {
          layout.ensureLayout(for: container)
          script.setFrameSize(
            NSSize(width: 404, height: layout.usedRect(for: container).height + 160))
          offset = distance * fraction
        }
      }
      if restart != sequence {
        sequence = restart
        offset = 0
        DispatchQueue.main.async { report(0) }
      }
      contentView.scroll(to: NSPoint(x: 0, y: offset))
      guard playing else {
        stop()
        return
      }
      guard timer == nil else { return }
      last = ProcessInfo.processInfo.systemUptime
      let timer = Timer(
        timeInterval: ProcessInfo.processInfo.isLowPowerModeEnabled ? 1 / 20 : 1 / 30, repeats: true
      ) { [weak self] _ in self?.advance() }
      self.timer = timer
      RunLoop.main.add(timer, forMode: .common)
    }
    override func scrollWheel(with event: NSEvent) {
      super.scrollWheel(with: event)
      offset = min(distance, max(0, contentView.bounds.minY))
      report?(offset / distance)
    }
    func stop() {
      timer?.invalidate()
      timer = nil
    }
    private func advance() {
      let now = ProcessInfo.processInfo.systemUptime
      defer { last = now }
      guard window?.occlusionState.contains(.visible) == true else { return }
      let previous = offset
      offset = min(distance, offset + min(0.1, now - last) * rate)
      contentView.scroll(to: NSPoint(x: 0, y: offset))
      if offset == distance || Int(previous / 5) != Int(offset / 5) { report?(offset / distance) }
      if offset >= distance { stop() }
    }
  }
}

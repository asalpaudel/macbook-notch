import SwiftUI

struct Wave: View {
  var playing: Bool
  let player: Player
  @Environment(\.accessibilityReduceMotion) var reduced
  var body: some View {
    TimelineView(
      .animation(
        minimumInterval: 1 / 24, paused: !playing || reduced || player.spectrum.levels != nil)
    ) { ctx in
      let time = ctx.date.timeIntervalSinceReferenceDate
      HStack(spacing: 1.55) {
        ForEach(0..<6) { i in
          let level = 0.7 + 0.3 * sin(time * 7 + Double(i) * 1.65)
          let height =
            reduced ? 10.0 : player.spectrum.levels?[i] ?? ([7.0, 14, 19, 11, 16, 8][i] * level)
          Capsule().fill(player.tint).frame(
            width: 2.45, height: playing ? height : 3)
        }
      }
    }.frame(width: 24, height: 20)
  }
}
struct Art: View {
  let player: Player
  var body: some View {
    GeometryReader { g in
      Group {
        if let cover = player.art {
          Image(nsImage: cover).resizable().scaledToFill()
        } else {
          ZStack {
            LinearGradient(
              colors: [Color(0x833958), .peach, Color(0x742745)], startPoint: .topLeading,
              endPoint: .bottomTrailing)
            glyph("music.note", g.size.width * 0.47)
          }
        }
      }.frame(width: g.size.width, height: g.size.height).clipShape(
        RoundedRectangle(cornerRadius: g.size.width * 0.19))
    }
  }
}
struct Compact: View {
  let session: Session
  var body: some View {
    let store = session.store
    ZStack {
      if store.jobs.current != nil {
        let fraction = store.jobs.fraction
        ProgressView(value: fraction).progressViewStyle(.circular).controlSize(.small).tint(.sky)
          .at(30, 18)
        line(fraction.map { "\(Int($0*100))%" } ?? "…", 12, .semibold, .sky).at(278, 18)
      } else if let event = store.developer.active {
        glyph(event.kind.icon, 15, .leaf).symbolEffect(.pulse).at(30, 18)
        line(event.kind.rawValue.capitalized, 12, .semibold, .leaf).at(278, 18)
      } else if let t = store.data.remaining(store.focusNow) {
        if store.player.track?.playing == true {
          Art(player: store.player).frame(width: 25, height: 25).at(35, 17.5)
        } else {
          glyph(store.data.paused == nil ? "timer" : "pause.fill", 15, .peach).at(34, 17)
        }
        line(clock(t), 13, .semibold, .peach).monospacedDigit().at(296, 17)
      } else if store.player.track?.playing == true {
        Art(player: store.player).frame(width: 25, height: 25).scaleEffect(
          session.compact ? 0.7 : 1
        ).at(session.compact ? 15 : 22, 17.5)
        Wave(playing: true, player: store.player).scaleEffect(session.compact ? 0.7 : 1).at(
          session.compact ? 219 : 234, 17)
      } else {
        Color.clear
      }
    }.contentShape(Rectangle()).onTapGesture {
      if store.jobs.current != nil {
        session.open(.shelf)
        return
      }
      if store.developer.active != nil {
        (NSApp.delegate as? AppDelegate)?.showDeveloper()
        return
      }
      session.open(session.store.activeTimer ? .today : nil)
      session.focus = session.store.activeTimer
    }
  }
}
struct Meter: View {
  var value: Double
  var color: Color = .white
  var knob = false
  var commit: ((Double) -> Void)?
  @GestureState var drag: Double?
  var body: some View {
    GeometryReader { g in
      let progress = max(0, min(drag ?? value, 1))
      let x = progress * g.size.width
      ZStack(alignment: .leading) {
        Capsule().fill(Color(0x39393d)).frame(height: 4)
        Capsule().fill(color).frame(width: x, height: 4)
        if knob || drag != nil {
          Circle().fill(.white).frame(width: 8.6, height: 8.6).offset(x: x - 4.3)
        }
      }.frame(height: 4).frame(height: g.size.height)
        .contentShape(Rectangle())
        .gesture(
          DragGesture(minimumDistance: 0).updating($drag) { v, state, _ in
            state = v.location.x / g.size.width
          }
          .onEnded { v in commit?(min(1, max(0, v.location.x / g.size.width))) },
          including: commit == nil ? .none : .all)
    }
  }
}
struct MusicView: View {
  let session: Session
  var player: Player { session.store.player }
  var body: some View {
    ZStack {
      if let t = player.track {
        Wave(playing: t.playing, player: player).at(43, 18)
        ForEach(MusicExtra.allCases, id: \.self) { extra in
          tool(
            extra.rawValue, extra == .lyrics ? "quote.bubble" : "list.bullet", 14,
            session.musicExtra == extra ? player.tint : .ash
          ) {
            session.musicExtra = session.musicExtra == extra ? nil : extra
          }.at(extra == .lyrics ? 86 : 383, 18)
        }
        if let mode = session.musicExtra {
          MusicDetails(session: session, mode: mode, track: t).id(
            t.key + mode.rawValue + (player.source?.rawValue ?? "")
          ).frame(width: 410, height: 105).at(230, 230)
        }
        Button {
          if let url = player.source?.url { NSWorkspace.shared.open(url) }
        } label: {
          Art(player: player).frame(width: 74, height: 74)
        }.help("Open player").at(59, 77)
        line(t.title, 18, .semibold).left(112, 55, 287)
        line(t.artist, 14, .medium, .ash).left(112, 77, 290)
        let liked = session.store.data.hearts.contains(t.key)
        tool("Save favorite locally", liked ? "heart.fill" : "heart", 17, liked ? .peach : .white) {
          if liked {
            session.store.data.hearts.remove(t.key)
          } else {
            session.store.data.hearts.insert(t.key)
          }
        }.at(424, 59)
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
          let pos = player.position
          ZStack {
            Meter(value: t.total > 0 ? pos / t.total : 0, color: player.tint, knob: true) {
              player.refresh(.seek($0 * t.total))
            }.frame(width: 317, height: 18).at(271.5, 99)
            line(clock(Int(pos)), 10, .medium, .ash).left(113, 113, 66)
            line(t.total > 0 ? "−" + clock(Int(t.total - pos)) : "Live", 10, .medium, .ash).frame(
              width: 65, alignment: .trailing
            ).at(398, 113)
          }
        }
        if player.source?.browser != true {
          tool("Shuffle", "shuffle", 15, t.shuffle ? player.tint : .ash) {
            player.refresh(.shuffle)
          }.at(
            45, 151)
        }
        tool("Previous", "backward.fill", 21, .white) { player.refresh(.previous) }.at(140, 151)
        tool(t.playing ? "Pause" : "Play", t.playing ? "pause.fill" : "play.fill", 26, .white) {
          player.refresh(.toggle)
        }.at(194, 151)
        tool("Next", "forward.fill", 21, .white) { player.refresh(.next) }.at(248, 151)
        tool("Toggle sound", t.volume > 0 ? "speaker.wave.2.fill" : "speaker.slash.fill", 13) {
          player.refresh(.volume(t.volume > 0 ? 0 : 0.5))
        }.at(331, 151)
        Meter(value: t.volume) { player.refresh(.volume($0)) }.frame(width: 81, height: 24).at(
          390, 151)
      } else {
        line("Music", 15, .semibold).at(45, 19)
        glyph("music.note", 23, .ash).at(49, 85)
        line("Nothing playing", 17, .semibold).left(84, 73, 215)
        line(player.message, 12.5, .regular, .ash).left(84, 97, 231)
        ForEach([Source.music, .spotify], id: \.self) { source in
          if let url = source.url {
            Button {
              player.select(source)
            } label: {
              Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(
                width: 44, height: 44)
            }
            .help("Connect " + source.rawValue).at(source == .music ? 348 : 401, 85)
          }
        }
      }
      Menu {
        Button((player.automatic ? "✓ " : "") + "Automatic") { player.detect() }
        ForEach(Source.allCases, id: \.self) { src in
          if src.url != nil {
            Button(
              (!player.automatic && src == player.source ? "✓ " : "") + src.rawValue
                + (src.browser ? " · active tab" : "")
            ) { player.select(src) }
          }
        }
        Divider()
        Button("Disconnect") { player.select(nil) }
      } label: {
        glyph("airplayaudio", 15, .ash).frame(width: 30, height: 26)
      }
      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Choose media source")
      .at(425, 18)
    }
  }
}

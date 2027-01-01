import SwiftUI

struct Art: View {
  @Environment(\.accessibilityReduceMotion) var reduced
  let player: Player
  var body: some View {
    GeometryReader { g in
      Group {
        if let cover = player.art {
          Image(nsImage: cover).resizable().scaledToFill().id(ObjectIdentifier(cover)).transition(
            .opacity)
        } else {
          ZStack {
            LinearGradient(
              colors: [Color(0x833958), .peach, Color(0x742745)], startPoint: .topLeading,
              endPoint: .bottomTrailing)
            glyph("music.note", g.size.width * 0.47)
          }
        }
      }.animation(
        reduced ? nil : .easeInOut(duration: 0.35), value: player.art.map(ObjectIdentifier.init)
      ).frame(width: g.size.width, height: g.size.height).clipShape(
        RoundedRectangle(cornerRadius: g.size.width * 0.19))
    }
  }
}
struct Wings<Left: View, Right: View>: View {
  let height: CGFloat
  @ViewBuilder let left: () -> Left
  @ViewBuilder let right: () -> Right
  var body: some View {
    GeometryReader { g in
      let width = max(0, (g.size.width - 184) / 2)
      let factor = min(1, height / 33)
      HStack(spacing: 0) {
        left().scaleEffect(factor).frame(width: width, height: height)
        Spacer(minLength: 184)
        right().scaleEffect(factor).frame(width: width, height: height)
      }
    }
  }
}
struct Compact: View {
  let session: Session
  var body: some View {
    let store = session.store
    let size = session.size
    let countdown = store.activeTimer || !store.timers.isEmpty
    let small: CGFloat = session.compact ? 0.68 : 1
    let bar = session.showLine ? size.height - 28 : size.height
    Wings(height: bar) {
      WingContent(
        kind: session.quiet || session.suspended ? .silent : session.leftWidget, store: store
      ) {
        if store.jobs.current != nil {
          ProgressView(value: store.jobs.fraction).progressViewStyle(.circular).controlSize(.small)
            .tint(.sky)
        } else if let event = store.developer.active {
          glyph(event.kind.icon, 15, .leaf).symbolEffect(.pulse)
        } else if store.player.track?.playing == true {
          Art(player: store.player).frame(width: 25, height: 25).scaleEffect(small)
        } else if countdown {
          glyph(store.data.paused == nil ? "timer" : "pause.fill", 15, .peach)
        }
      }
    } right: {
      WingContent(
        kind: session.quiet || session.suspended ? .silent : session.rightWidget, store: store
      ) {
        if store.jobs.current != nil {
          line(store.jobs.fraction.map { "\(Int($0*100))%" } ?? "…", 12, .semibold, .sky)
        } else if let event = store.developer.active {
          line(event.kind.rawValue.capitalized, 12, .semibold, .leaf)
        } else if let remaining = store.data.remaining(store.focusNow) {
          line(clock(remaining), 13, .semibold, .peach).monospacedDigit()
        } else if !store.timers.isEmpty {
          TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let time = store.timers.map { $0.remaining(ctx.date) }.min() ?? 0
            line(clock(time), 12, .semibold, .peach).monospacedDigit()
          }
        } else if store.player.track?.playing == true {
          Wave(playing: true, player: store.player).scaleEffect(small)
        }
      }
    }
    .frame(height: bar)
    .frame(height: size.height, alignment: .top)
    .overlay(alignment: .bottom) {
      if session.showLine { CompactLyric(player: store.player).padding(.bottom, 4) }
    }
    .contentShape(Rectangle()).onTapGesture(count: 2) { session.perform(GestureSlot.double.action) }
    .onTapGesture {
      if store.jobs.current != nil {
        session.open(.shelf)
        return
      }
      if store.developer.active != nil {
        (NSApp.delegate as? AppDelegate)?.showDeveloper()
        return
      }
      if store.activeTimer {
        session.open(.today)
        session.focus = true
      } else if !store.timers.isEmpty {
        session.tools(.timers)
      } else {
        session.perform(GestureSlot.tap.action)
      }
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
        extraButton(.lyrics, "quote.bubble").at(86, 18)
        if let source = player.queueSource {
          extraButton(.queue, "music.note.list").at(383, 18)
          if session.visibleMusicExtra == .queue {
            if source == .spotify && !player.spotifyLogin.connected {
              SpotifyQueueAccess(login: player.spotifyLogin, tint: player.tint)
                .frame(width: 414, height: 105).at(230, 230)
            } else {
              QueueView(player: player, source: source)
                .id(t.key + source.rawValue)
                .frame(width: 414, height: 166).at(230, 258)
            }
          }
        }
        if session.visibleMusicExtra == .lyrics {
          LyricsView(session: session, track: t).id(t.key + (player.source?.rawValue ?? ""))
            .frame(width: 410, height: 105).at(230, 230)
        }
        let openLabel = "Open " + (player.source?.rawValue ?? "player")
        Button(action: openPlayer) {
          Art(player: player).frame(width: 74, height: 74).scaleEffect(t.playing ? 1 : 0.92)
            .animation(.easeInOut(duration: 0.24), value: t.playing)
        }.help(openLabel).accessibilityLabel(openLabel).at(59, 77)
        Button(action: openPlayer) {
          VStack(alignment: .leading, spacing: 0) {
            line(t.title, 18, .semibold).frame(height: 22)
            line(t.artist, 14, .medium, .ash).frame(height: 22)
          }.frame(width: 287, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain).help(openLabel).accessibilityHint(openLabel).at(255.5, 66)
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
        Button("Sound output…") { session.tools(.outputs) }
        if player.track != nil { SleepMenu(player: player) }
        Button("App volume mixer…") { session.tools(.mixer) }
        Button("Disconnect player") { player.select(nil) }
      } label: {
        glyph("airplayaudio", 15, .ash).frame(width: 30, height: 26)
      }
      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(
        "Media source, sound output and sleep timer"
      )
      .at(425, 18)
    }.onChange(of: player.queueSource) { _, source in
      if source == nil && session.musicExtra == .queue { session.musicExtra = nil }
    }
  }
  private func openPlayer() {
    guard let url = player.source?.url else { return }
    session.close()
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = true
    NSWorkspace.shared.openApplication(at: url, configuration: configuration)
  }

  private func extraButton(_ extra: MusicExtra, _ icon: String) -> some View {
    let selected = session.visibleMusicExtra == extra
    return tool(extra.rawValue, icon, 14, selected ? player.tint : .ash) {
      session.musicExtra = selected ? nil : extra
    }.background(selected ? player.tint.opacity(0.15) : .clear, in: Circle())
      .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

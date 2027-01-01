import SwiftUI

extension Color {
  init(_ hex: Int) {
    self.init(
      red: Double(hex >> 16) / 255, green: Double((hex >> 8) & 255) / 255,
      blue: Double(hex & 255) / 255)
  }
  static let ash = Color(0xa4a4af), peach = Color(0xff946e), sky = Color(0x6eb7ff),
    sun = Color(0xffd367), leaf = Color(0x59e28b), tile = Color(0x1c1c1f)
}
extension View {
  func at(_ x: CGFloat, _ y: CGFloat) -> some View { position(x: x, y: y) }
  func left(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat) -> some View {
    frame(width: w, alignment: .leading).at(x + w / 2, y)
  }
}
func line(
  _ string: String, _ size: CGFloat, _ weight: Font.Weight = .regular, _ color: Color = .white
) -> some View {
  Text(verbatim: string).font(.system(size: size, weight: weight)).foregroundStyle(color).lineLimit(
    1
  ).truncationMode(.tail)
}
func glyph(_ name: String, _ size: CGFloat, _ color: Color = .white) -> some View {
  Image(systemName: name).symbolRenderingMode(.monochrome).font(
    .system(size: size, weight: .medium)
  ).foregroundStyle(color)
}
struct SoftButton: ButtonStyle {
  @State private var over = false
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.contentShape(Rectangle()).background(
      .white.opacity(over ? 0.095 : 0), in: RoundedRectangle(cornerRadius: 10)
    )
    .scaleEffect(configuration.isPressed ? 0.9 : 1).animation(
      .easeOut(duration: 0.12), value: configuration.isPressed
    ).onHover { over = $0 }
  }
}
func tool(
  _ title: String, _ name: String, _ size: CGFloat = 14, _ color: Color = .ash,
  _ action: @escaping () -> Void
) -> some View {
  Button(action: action) {
    glyph(name, size, color).frame(width: max(size + 12, 28), height: max(size + 10, 28))
  }.help(title).accessibilityLabel(title)
}
func chip(_ title: String, _ width: CGFloat, _ color: Color, _ action: @escaping () -> Void)
  -> some View
{
  Button(action: action) {
    line(title, 12.5, .semibold, color).frame(width: width, height: 28).background(
      color.opacity(0.17), in: Capsule())
  }
}
struct Outline: Shape {
  var w: CGFloat, h: CGFloat
  var animatableData: AnimatablePair<CGFloat, CGFloat> {
    get { .init(w, h) }
    set {
      w = newValue.first
      h = newValue.second
    }
  }
  func path(in rect: CGRect) -> Path {
    let x = (rect.width - w) / 2
    let y = x + w
    let r = min(30, h * 0.32)
    var p = Path()
    p.move(to: .init(x: x - 6, y: 0))
    p.addQuadCurve(to: .init(x: x, y: 6), control: .init(x: x, y: 0))
    p.addLine(to: .init(x: x, y: h - r))
    p.addCurve(
      to: .init(x: x + r, y: h), control1: .init(x: x, y: h - r * 0.36),
      control2: .init(x: x + r * 0.36, y: h))
    p.addLine(to: .init(x: y - r, y: h))
    p.addCurve(
      to: .init(x: y, y: h - r), control1: .init(x: y - r * 0.36, y: h),
      control2: .init(x: y, y: h - r * 0.36))
    p.addLine(to: .init(x: y, y: 6))
    p.addQuadCurve(to: .init(x: y + 6, y: 0), control: .init(x: y, y: 0))
    p.closeSubpath()
    return p
  }
}
struct Island: View {
  @AppStorage("spotifyTimedLyrics") private var automaticLyrics = false
  private var compactLookup: String? {
    let player = session.store.player
    guard session.canShowLine, let track = player.track, player.lyrics.isEmpty,
      MusicLookup.shouldSync(enabled: automaticLyrics, source: player.source, track: track)
    else { return nil }
    return track.key
  }
  @AppStorage("tabOrder") var order = ""
  let session: Session
  @Environment(\.accessibilityReduceMotion) var reduced
  var body: some View {
    let size = session.size
    let shape = Outline(w: size.width, h: size.height)
    let motion: Animation =
      reduced
      ? .linear(duration: 0.08)
      : .spring(
        duration: (session.opened || session.dropping ? 0.36 : 0.29) / session.look.speed,
        bounce: session.look.bounce)
    ZStack(alignment: .top) {
      shape.fill(.black).shadow(
        color: .black.opacity(session.inMenuBar ? 0 : 0.26), radius: size.height > 42 ? 10 : 3,
        y: 5)
      ZStack(alignment: .top) {
        content.frame(width: size.width, height: size.height - (session.banner ? 45 : 0))
          .id(session.surface).transition(
            .opacity.combined(with: .offset(y: reduced ? 0 : -6)))
        ZStack {
          if let reading = session.levelKeys.reading {
            let height = session.inMenuBar ? size.height : 36
            LevelIndicator(reading: reading, height: height)
              .frame(width: size.width, height: height)
              .transition(.opacity)
          }
        }
        .animation(
          reduced ? nil : .easeInOut(duration: 0.14), value: session.levelKeys.reading != nil
        )
        .allowsHitTesting(false)
        .zIndex(1)
        if session.banner, let n = session.store.notice {
          AlertStrip(session: session, n: n).frame(width: size.width - 30, height: 36).offset(
            y: size.height - 51)
        }
      }.frame(width: 510, height: 480, alignment: .top).clipShape(shape)
    }.frame(width: 510, height: 480, alignment: .top)
      .foregroundStyle(.white).tint(
        session.look.accent == .artwork ? .sky : session.store.player.tint
      ).buttonStyle(SoftButton()).preferredColorScheme(.dark)
      .animation(motion, value: size).animation(.easeInOut(duration: 0.17), value: session.surface)
      .scaleEffect(session.scale, anchor: .top).frame(
        width: 510 * session.scale, height: 480 * session.scale, alignment: .top
      ).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .task(id: compactLookup) {
        let player = session.store.player
        guard let key = compactLookup, player.lyricAttempt != key, let track = player.track else {
          return
        }
        do {
          try await Task.sleep(for: .milliseconds(450))
          guard !Task.isCancelled, compactLookup == key else { return }
          let lyrics = try await MusicLookup.lyrics(track)
          guard !Task.isCancelled, compactLookup == key else { return }
          player.lyricAttempt = key
          player.lyrics = lyrics
        } catch {
          if !Task.isCancelled && compactLookup == key { player.lyricAttempt = key }
        }
      }
  }
  @ViewBuilder var content: some View {
    switch session.surface {
    case .tools(let page): ToolsView(session: session, page: page)
    case .call: if let call = session.store.call { CallControls(call: call) }
    case .compact: if session.levelKeys.reading == nil { Compact(session: session) }
    case .hud(.charge(let level, let plugged)):
      Wings(height: session.size.height) {
        ChargingMark(plugged: plugged)
      } right: {
        HStack {
          line("\(level)%", 13, .semibold, .leaf)
          glyph(
            plugged ? "battery.100percent.bolt" : "battery.50percent", 17, plugged ? .leaf : .ash)
        }
      }
    case .hud(let h): SystemHUD(h: h)
    case .alert: if let n = session.store.notice { AlertView(session: session, n: n) }
    case .timer: FocusView(session: session)
    case .drop: DropZones(session: session)
    case .tab(let t):
      ZStack(alignment: .bottom) {
        switch t {
        case .music: MusicView(session: session)
        case .notes: NotesView(session: session)
        case .shelf: ShelfView(session: session)
        case .clips: ClipsView(session: session)
        case .today: TodayView(session: session)
        }
        HStack(spacing: 2) {
          ForEach(session.visibleTabs(order), id: \.self) { item in
            Button {
              session.open(item)
            } label: {
              HStack(spacing: 5) {
                Image(systemName: item.icon).symbolRenderingMode(.monochrome)
                Text(item.rawValue)
              }
              .font(.system(size: 11.5, weight: .medium)).foregroundStyle(
                t == item ? Color.white : Color.ash
              )
              .frame(maxWidth: .infinity).frame(height: 28).contentShape(Rectangle())
              .background(
                t == item
                  ? (session.look.accent == .artwork
                    ? Color(0x2b2b2e) : session.store.player.tint.opacity(0.25)) : .clear,
                in: Capsule())
            }.buttonStyle(.plain)
          }
        }.padding(.horizontal, 16).padding(.bottom, 15)
      }
    }
  }
}

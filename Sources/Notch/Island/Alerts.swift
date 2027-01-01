import SwiftUI

struct AlertStrip: View {
  var session: Session
  let n: Notice
  var body: some View {
    HStack {
      glyph("message.fill", 15, .leaf)
      Button {
        if session.privateAlert { session.action(n) } else { session.store.expandNotice() }
      } label: {
        HStack {
          line(session.privateAlert ? "New notification" : n.title, 13, .semibold)
          if !session.privateAlert { line(n.text, 12, .regular, .ash) }
          Spacer()
        }
      }
      tool("Dismiss", "xmark", 11) { session.store.notice = nil }
    }.padding(.horizontal, 10).frame(maxHeight: .infinity).background(
      Color.tile, in: RoundedRectangle(cornerRadius: 16))
  }
}
struct AlertView: View {
  let session: Session, n: Notice
  var body: some View {
    ZStack {
      if let app = n.messenger ?? (n.isSample ? .messages : nil),
        let link = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.identifier)
      {
        Image(nsImage: NSWorkspace.shared.icon(forFile: link.path)).resizable().frame(
          width: 26, height: 26
        ).at(32, 17)
      } else {
        if n.sender == "Build" {
          let ok = n.title == "Build succeeded"
          glyph(ok ? "checkmark.circle.fill" : "xmark.circle.fill", 18, ok ? .leaf : .red)
            .symbolEffect(.bounce, value: n.id).at(30, 17)
        } else {
          glyph("bell.fill", 15, .leaf).at(30, 17)
        }
      }
      line(n.sender, 11, .medium, .ash).left(46, 17, 60)
      line("now", 11, .medium, .ash).at(337, 17)
      tool("Dismiss", "xmark.circle.fill", 15) { session.store.notice = nil }.at(373, 17)
      if session.privateAlert {
        glyph("lock.fill", 17, .ash).at(36, 60)
        line("New notification", 15, .semibold).left(60, 60, 210)
        chip("Reveal", 78, .sky) { session.store.revealed = true }.at(335, 60)
      } else {
        ZStack {
          Circle().fill(Color(0x6255ba))
          line(
            n.title.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }
              .joined().uppercased(), 15, .semibold)
        }.frame(width: 42, height: 42).at(43, 64)
        line(n.title, 15, .semibold).left(78, 52, 300)
        if session.store.expandedNotice {
          ScrollView {
            Text(verbatim: n.text).font(.system(size: 14)).frame(
              maxWidth: .infinity, alignment: .leading
            ).textSelection(.enabled)
          }.frame(width: 298, height: 105).at(226, 121)
        } else {
          Button {
            session.store.expandNotice()
          } label: {
            HStack {
              line(n.text, 14)
              Spacer()
              glyph("chevron.down", 11, .ash)
            }
          }.left(78, 76, 300).help("Expand notification")
        }
        chip("Open " + (n.isSample || n.messenger != nil ? n.sender : n.tab.rawValue), 148, .sky) {
          session.action(n)
        }.at(152, session.store.expandedNotice ? 198 : 108)
        chip(n.closeBanner == nil ? "Dismiss" : "Dismiss on Mac", 145, .white) {
          session.store.dismissNotice()
        }.at(305, session.store.expandedNotice ? 198 : 108)
      }
    }
  }
}
struct SystemHUD: View {
  var h: HUD
  var body: some View {
    ZStack {
      switch h {
      case .charge(let level, let plugged):
        glyph("bolt.fill", 14, .leaf).at(20, 19)
        line(plugged ? "Charging" : "On battery", 12, .semibold, .leaf).left(34, 19, 62)
        line("\(level)%", 13, .semibold, .leaf).at(303, 19)
        glyph("battery.75percent", 17, .leaf).at(344, 19)
      case .output(let name):
        glyph("airpodspro", 17).at(30, 19)
        line(name, 15, .semibold).left(22, 49, 214)
        line("Connected", 13, .medium, .ash).at(296, 49)
      }
    }
  }
}

import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

struct DropZones: View {
  let session: Session
  func zone(_ isShare: Bool) -> some View {
    let active = session.air == isShare
    return VStack(spacing: 7) {
      Group {
        if isShare {
          AirDropMark().frame(width: 34, height: 34).foregroundStyle(active ? Color.sky : .white)
        } else {
          glyph("tray.and.arrow.down.fill", 34, active ? .sky : .white)
        }
      }.padding(.bottom, 6)
      line(isShare ? "AirDrop" : "Add to Shelf", 17, .semibold)
      line(
        isShare ? "Share nearby" : "Keep originals in place", 12, .regular,
        active ? Color(0x98b9d9) : .ash)
    }.frame(width: isShare ? 162 : 252, height: 145)
      .background(
        active ? Color(0x10253d) : Color(0x151517), in: RoundedRectangle(cornerRadius: 20)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 20).stroke(
          active ? Color.sky : .ash.opacity(0.55),
          style: StrokeStyle(lineWidth: active ? 1.65 : 1, dash: active ? [] : [4, 4]))
      )
      .animation(.easeOut(duration: 0.12), value: active)
  }
  var body: some View {
    ZStack {
      glyph("tray.fill", 14, .sky).at(32, 18)
      line("\(session.dropCount) file" + (session.dropCount == 1 ? "" : "s"), 12, .semibold).left(
        48, 18, 74)
      line(session.air ? "Release to share" : "Release to add", 12, .medium, .sky).at(390, 18)
      zone(false).at(143, 113)
      zone(true).at(362, 113)
    }
  }
}
struct Thumbnail: View {
  let url: URL
  @State private var image: NSImage?
  var body: some View {
    Image(nsImage: image ?? NSWorkspace.shared.icon(forFile: url.path)).resizable().scaledToFit()
      .task(id: url) {
        let req = QLThumbnailGenerator.Request(
          fileAt: url, size: CGSize(width: 80, height: 60), scale: 2, representationTypes: .all)
        image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req).nsImage
      }
  }
}
struct FileTile: View {
  let session: Session, item: Item
  var mini = false
  var body: some View {
    let chosen = session.selectedFile == item.id
    VStack(spacing: 10) {
      Thumbnail(url: item.url).frame(width: 68, height: 54)
      if !mini { line(item.url.lastPathComponent, 12.5, .medium).truncationMode(.middle) }
    }.padding(.horizontal, 6).frame(width: mini ? 76 : 133, height: mini ? 68 : 108)
      .background(
        chosen ? Color(0x152b45) : Color(0x18181b), in: RoundedRectangle(cornerRadius: 15)
      )
      .overlay(alignment: .topTrailing) {
        if item.pinned { glyph("pin.fill", 11, .sky).padding(8) }
      }
      .onTapGesture(count: 2) { session.store.preview(item.url) }
      .onTapGesture {
        session.selectedFile = item.id
        session.takeFocus?()
      }
      .onDrag { NSItemProvider(object: item.url as NSURL) }
      .contextMenu {
        ShelfActions(item: item, session: session)
        Button("Quick Look") { session.store.preview(item.url) }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
        Button("AirDrop") { session.store.share([item.url]) }
        Button(item.pinned ? "Unpin" : "Pin") {
          if let i = session.store.data.currentItems.firstIndex(where: { $0.id == item.id }) {
            session.store.data.currentItems[i].pinned.toggle()
          }
        }
        Button("Remove from Shelf") {
          session.store.data.currentItems.removeAll { $0.id == item.id }
        }
      }
  }
}
struct ShelfView: View {
  let session: Session
  var body: some View {
    let files = session.store.data.currentItems
    let selection = files.first { $0.id == session.selectedFile }
    ZStack {
      ShelfPicker(session: session)
      tool("Download HTTPS link", "arrow.down.circle", 14, .sky) { session.downloadLink() }
        .disabled(session.store.jobs.current != nil).at(314, 174)
      tool("Open floating basket", "rectangle.on.rectangle", 13) { session.toggleBasket?() }.at(
        339, 20)
      if !files.isEmpty {
        tool("Pin selection", selection?.pinned == true ? "pin.fill" : "pin", 13) {
          if let i = files.firstIndex(where: { $0.id == session.selectedFile }) {
            session.store.data.currentItems[i].pinned.toggle()
          }
        }.disabled(selection == nil).at(370, 20)
        Button("Clear") { session.store.data.currentItems.removeAll { !$0.pinned } }.font(
          .system(size: 13, weight: .medium)
        ).foregroundStyle(Color.sky).help("Clear unpinned items").at(414, 20)
      }
      ScrollViewReader { reader in
        ScrollView(.horizontal) {
          LazyHStack(spacing: 9) {
            ForEach(files) { item in FileTile(session: session, item: item).id(item.id) }
            Button {
              session.choose { session.store.data.add($0) }
            } label: {
              VStack(spacing: files.isEmpty ? 6 : 22) {
                glyph(
                  files.isEmpty ? "tray.and.arrow.down" : "plus", 20, files.isEmpty ? .sky : .ash)
                if files.isEmpty {
                  line("Drop files here", 14, .semibold)
                  line("or click to browse", 12, .medium, .ash)
                } else {
                  line("Add files", 12.5, .medium, .ash)
                }
              }
              .frame(width: files.isEmpty ? 416 : 132, height: 107).background(
                Color(0x18181b), in: RoundedRectangle(cornerRadius: 15)
              )
              .overlay(
                RoundedRectangle(cornerRadius: 15).stroke(
                  Color.ash.opacity(0.46), style: .init(dash: [3, 4])))
            }
          }
        }.onChange(of: files.count) { _, _ in
          if let last = files.last { reader.scrollTo(last.id, anchor: .trailing) }
        }
      }.frame(width: 418, height: 110).id(session.store.data.currentShelf).at(230, 99)
      glyph("hand.draw", 13, .ash).at(36, 174)
      TransferStatus(jobs: session.store.jobs).left(54, 174, 237)
      Button {
        session.store.share(selection.map { [$0.url] } ?? files.map(\.url))
      } label: {
        Label("AirDrop", systemImage: "square.and.arrow.up").font(
          .system(size: 12, weight: .semibold)
        ).foregroundStyle(Color.sky)
      }
      .disabled(files.isEmpty).at(397, 174)
    }
  }
}
struct Basket: View {
  let session: Session
  var body: some View {
    VStack(spacing: 6) {
      HStack {
        line("Quick basket", 14, .semibold)
        Spacer()
        tool("Show Shelf", "arrow.up.to.line", 14, .sky) {
          session.toggleBasket?()
          session.open(.shelf)
          session.held = true
        }
        tool("Dismiss", "xmark", 11) { session.toggleBasket?() }
      }
      ScrollView(.horizontal) {
        HStack {
          ForEach(session.store.data.currentItems) { item in
            FileTile(session: session, item: item, mini: true)
          }
          glyph("plus", 18, .sky).frame(width: 60, height: 68)
        }
      }.overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.sky, style: .init(dash: [4, 4])))
    }.padding(14).frame(width: 266, height: 131).background(
      Color(0x101012), in: RoundedRectangle(cornerRadius: 22)
    ).buttonStyle(SoftButton()).preferredColorScheme(.dark)
  }
}
struct AirDropMark: View {
  var body: some View {
    Canvas { ctx, size in
      let center = CGPoint(x: size.width / 2, y: size.height / 2)
      for r in [7.0, 11.5, 16] {
        var ring = Path()
        ring.addArc(
          center: center, radius: r, startAngle: .radians(.pi / 2 + 4.3 / r),
          endAngle: .radians(.pi * 2.5 - 4.3 / r), clockwise: false)
        ctx.stroke(ring, with: .foreground, style: .init(lineWidth: 2.15, lineCap: .round))
      }
      var mark = Path(ellipseIn: CGRect(x: 14.4, y: 14.4, width: 5.2, height: 5.2))
      mark.move(to: CGPoint(x: 17, y: 23))
      mark.addLine(to: CGPoint(x: 11, y: 34))
      mark.addLine(to: CGPoint(x: 23, y: 34))
      mark.closeSubpath()
      ctx.fill(mark, with: .foreground)
    }
  }
}

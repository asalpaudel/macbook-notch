import SwiftUI
import UniformTypeIdentifiers

enum DropTarget: String, CaseIterable {
  case actions = "Actions"
  case shelf = "Shelf"
  case share = "AirDrop"
  init(x: CGFloat) { self = x < -86 ? .actions : x > 86 ? .share : .shelf }
  var symbol: String {
    switch self {
    case .actions: "wand.and.stars"
    case .shelf: "tray.and.arrow.down.fill"
    case .share: "airplayaudio"
    }
  }
}

struct DropZones: View {
  let session: Session
  var body: some View {
    ZStack {
      line(session.dropCount == 1 ? "1 item" : "\(session.dropCount) items", 13, .semibold).left(
        24, 19, 100)
      line("Release to choose", 12, .medium, .ash).at(383, 19)
      HStack(spacing: 10) {
        ForEach(DropTarget.allCases, id: \.self) { zone in
          let active = zone == session.target
          VStack(spacing: 12) {
            if zone == .share {
              AirDropMark().frame(width: 34, height: 34).scaleEffect(0.85).frame(
                width: 29, height: 29
              ).foregroundStyle(active ? Color.sky : .white)
            } else {
              glyph(zone.symbol, 26, active ? .sky : .white).frame(height: 29)
            }
            line(zone.rawValue, 14, .semibold)
          }
          .frame(width: zone == .shelf ? 162 : 118, height: 142)
          .background(
            active ? Color.sky.opacity(0.18) : Color.tile, in: RoundedRectangle(cornerRadius: 18)
          )
          .overlay(
            RoundedRectangle(cornerRadius: 18).stroke(
              active ? Color.sky : Color.white.opacity(0.10), lineWidth: 1)
          )
          .animation(.easeOut(duration: 0.12), value: active)
        }
      }.at(230, 113)
    }
  }
}

struct DropActions: View {
  let session: Session
  private var files: [URL] { session.dropItems }
  private var store: Store { session.store }
  private var images: Bool {
    !files.isEmpty
      && files.allSatisfy {
        UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true
      }
  }
  private func run(_ job: (URL) -> FileJob) {
    let batch = files.map(job)
    guard !batch.isEmpty, store.jobs.current == nil else { return }
    session.open(.shelf)
    session.held = false
    store.jobs.runBatch(batch, store: store)
  }
  private func copy() {
    let picker = NSOpenPanel()
    picker.canChooseFiles = false
    picker.canChooseDirectories = true
    picker.prompt = "Copy here"
    session.inDialog = true
    defer { session.inDialog = false }
    NSApp.activate(ignoringOtherApps: true)
    if picker.runModal() == .OK, let url = picker.url { run { .copy($0, url) } }
  }
  private func tile(_ symbol: String, _ title: String) -> some View {
    HStack(spacing: 10) {
      if symbol == "airplayaudio" {
        AirDropMark().frame(width: 34, height: 34).scaleEffect(0.55).frame(width: 24)
          .foregroundStyle(Color.sky)
      } else {
        glyph(symbol, 16, .sky).frame(width: 24)
      }
      line(title, 13, .semibold)
      Spacer(minLength: 0)
    }.padding(.horizontal, 12).frame(width: 196, height: 48).background(
      Color.tile, in: RoundedRectangle(cornerRadius: 13))
  }
  var body: some View {
    VStack(spacing: 12) {
      HStack(spacing: 10) {
        if let first = files.first { Thumbnail(url: first).frame(width: 34, height: 34) }
        line(files.count == 1 ? files[0].lastPathComponent : "\(files.count) items", 14, .semibold)
        Spacer()
        line("Originals stay put", 11, .medium, .ash)
      }.frame(width: 396, height: 44)
      Grid(horizontalSpacing: 10, verticalSpacing: 8) {
        GridRow {
          Button {
            store.data.add(files)
            session.open(.shelf)
            session.held = false
          } label: {
            tile("tray.and.arrow.down", "Add to Shelf")
          }
          Button {
            let items = files
            session.close()
            store.share(items)
          } label: {
            tile("airplayaudio", "AirDrop")
          }
        }
        GridRow {
          Button {
            run { .archive($0, .zip) }
          } label: {
            tile("doc.zipper", files.count == 1 ? "Create ZIP" : "ZIP each item")
          }
          Menu {
            Button("Choose folder…") { copy() }
            ForEach(store.data.destinations ?? [], id: \.self) { folder in
              Button(folder.lastPathComponent) { run { .copy($0, folder) } }.help(folder.path)
            }
          } label: {
            tile("folder", "Copy to folder")
          }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 196, height: 48)
            .background(Color.tile, in: RoundedRectangle(cornerRadius: 13))
        }.disabled(store.jobs.current != nil)
        if images {
          GridRow {
            Button {
              run { .image($0, .compress) }
            } label: {
              tile("arrow.down.right.and.arrow.up.left", "Compress JPEG")
            }
            Menu {
              ForEach(ImageFormat.allCases, id: \.self) { format in
                Button(format.rawValue) { run { .convert($0, format) } }
              }
            } label: {
              tile("photo", "Convert image")
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 196, height: 48)
              .background(Color.tile, in: RoundedRectangle(cornerRadius: 13))
          }.disabled(store.jobs.current != nil)
        }
      }
      if store.jobs.current != nil {
        line("Finish the current transfer for more actions.", 11, .medium, .ash)
      }
    }.frame(width: 412, height: 254).at(230, 166)
  }
}

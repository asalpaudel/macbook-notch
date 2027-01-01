import SwiftUI

struct SearchBar: View {
  @Binding var text: String
  let hint: String
  @FocusState var focused: Bool
  var body: some View {
    HStack {
      glyph("magnifyingglass", 12, .ash)
      TextField(hint, text: $text).textFieldStyle(.plain).font(.system(size: 13)).focused($focused)
      Button("⌘F") { focused = true }.keyboardShortcut("f").foregroundStyle(Color.ash).font(
        .system(size: 12))
    }.padding(.horizontal, 12).frame(width: 418, height: 30).background(
      Color.tile, in: RoundedRectangle(cornerRadius: 10))
  }
}
struct ClipsView: View {
  let session: Session
  @State private var query = ""
  @State private var pinned = false
  @State private var filter = ClipFilter.all
  @State private var indexing = false
  var body: some View {
    let store = session.store
    let items = store.history.clips.filter {
      filter.includes($0, query: query, pinned: pinned)
    }
    ZStack {
      line("Clipboard", 15, .semibold).left(24, 19, 105)
      if store.history.enabled {
        Menu {
          Picker("Show", selection: $filter) {
            ForEach(ClipFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
          }.pickerStyle(.inline)
          Divider()
          Button("Recognize text in images on this Mac") { indexing = true }
            .disabled(
              indexing || !store.history.clips.contains { $0.image != nil && $0.recognized == nil })
        } label: {
          glyph("line.3.horizontal.decrease.circle", 15, filter == .all ? .ash : .sky)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
          .help("Filter clips and search image text").at(326, 19)
          .task(id: indexing) {
            if indexing {
              await store.history.indexImages()
              indexing = false
            }
          }
        tool("Pinned only", pinned ? "pin.fill" : "pin", 13, pinned ? .sky : .ash) {
          pinned.toggle()
        }.at(359, 19)
        Button {
          store.history.clips.removeAll { !$0.pinned }
        } label: {
          line("Clear", 12, .medium, .sky)
        }.at(420, 19)
        SearchBar(
          text: $query,
          hint: indexing
            ? "Reading images locally…"
            : (filter == .all ? "Search clips" : "Search " + filter.rawValue.lowercased())
        ).at(230, 57)
        if items.isEmpty {
          line(
            store.history.clips.isEmpty ? "No clips yet" : "No matching clips", 13, .medium, .ash
          ).at(230, 136)
        }
        ScrollView {
          LazyVStack(spacing: 5) {
            ForEach(items) { clip in
              Button {
                store.history.copy(clip)
                session.close()
              } label: {
                HStack(spacing: 12) {
                  if let image = clip.image {
                    Image(nsImage: image).resizable().scaledToFit().frame(width: 25, height: 20)
                  } else {
                    glyph(
                      clip.isLink ? "link" : "text.alignleft", 14, .sky
                    ).frame(width: 25)
                  }
                  line(clip.text ?? clip.recognized?.nonempty ?? "Image", 13.5, .medium)
                  Spacer()
                  glyph(clip.pinned ? "pin.fill" : "doc.on.doc", 13, .sky)
                }.padding(.horizontal, 11).frame(height: 36).background(
                  items.first?.id == clip.id ? Color(0x152b45) : .clear,
                  in: RoundedRectangle(cornerRadius: 10))
              }.contextMenu {
                Button(clip.pinned ? "Unpin" : "Pin") {
                  if let i = store.history.clips.firstIndex(where: { $0.id == clip.id }) {
                    store.history.clips[i].pinned.toggle()
                  }
                }
                if let image = clip.image {
                  Button("Save image to Shelf") {
                    do {
                      let folder = store.root.appending(path: "Drops")
                      try FileManager.default.createDirectory(
                        at: folder, withIntermediateDirectories: true)
                      let url = folder.appending(path: "Clipboard-" + clip.id.uuidString + ".png")
                      guard let data = image.tiffRepresentation,
                        let png = NSBitmapImageRep(data: data)?.representation(
                          using: .png, properties: [:])
                      else { throw OperationFailure("Image unavailable") }
                      if !FileManager.default.fileExists(atPath: url.path) {
                        try png.write(to: url, options: .withoutOverwriting)
                      }
                      store.data.add([url])
                      session.open(.shelf)
                    } catch {
                      store.show(
                        .init(title: "Image", text: error.localizedDescription, tab: .clips))
                    }
                  }
                }
                if let t = clip.text { Button("New note") { session.newNote(t) } }
                Button("Remove") { store.history.clips.removeAll { $0.id == clip.id } }
              }
            }
          }
        }.frame(width: 418, height: 119).at(230, 138)
      } else {
        line("Keep up to 40 clips in memory", 16, .semibold).at(230, 82)
        line("History clears when you quit or turn it off.", 13, .regular, .ash).at(230, 108)
        chip("Enable history", 139, .sky) { store.history.enabled = true }.at(230, 149)
      }
    }
  }
}

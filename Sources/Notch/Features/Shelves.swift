import SwiftUI

extension Library {
  static let tray = "Tray"
  var currentShelf: String {
    selectedShelf.flatMap { collections?[$0] != nil ? $0 : nil } ?? Self.tray
  }
  var names: [String] {
    [Self.tray]
      + (collections ?? [:]).keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
  }
  var currentItems: [Item] {
    get { collections?[currentShelf] ?? shelf }
    set {
      let key = currentShelf
      if key == Self.tray { shelf = newValue } else { collections?[key] = newValue }
    }
  }
  mutating func createShelf(_ value: String) -> Bool {
    let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, name.count <= 40,
      !names.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame })
    else { return false }
    if collections == nil { collections = [:] }
    collections?[name] = []
    selectedShelf = name
    return true
  }
  mutating func insert(_ urls: [URL], into name: String) {
    if name != Self.tray, var items = collections?[name] {
      for url in urls where !items.contains(where: { $0.url == url }) {
        items.append(Item(url: url))
      }
      collections?[name] = items
    } else {
      for url in urls where !shelf.contains(where: { $0.url == url }) {
        shelf.append(Item(url: url))
      }
    }
  }
  mutating func removeShelf() {
    let key = currentShelf
    guard key != Self.tray else { return }
    let items = collections?.removeValue(forKey: key) ?? []
    for item in items {
      if let i = shelf.firstIndex(where: { $0.url == item.url }) {
        shelf[i].pinned = shelf[i].pinned || item.pinned
      } else {
        shelf.append(item)
      }
    }
    selectedShelf = nil
  }
}

extension Session {
  func shelfPrompt() {
    inDialog = true
    defer { inDialog = false }
    let alert = NSAlert()
    alert.messageText = "New file shelf"
    let input = NSTextField(frame: .init(x: 0, y: 0, width: 245, height: 24))
    input.placeholderString = "Shelf name"
    alert.accessoryView = input
    alert.window.initialFirstResponder = input
    alert.addButton(withTitle: "Create")
    alert.addButton(withTitle: "Cancel")
    NSApp.activate(ignoringOtherApps: true)
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    if store.data.createShelf(input.stringValue) {
      selectedFile = nil
    } else {
      store.show(.init(title: "Choose a unique name", text: "Use 1–40 characters.", tab: .shelf))
    }
  }
  func pinDestination() {
    inDialog = true
    defer { inDialog = false }
    let dialog = NSOpenPanel()
    dialog.canChooseFiles = false
    dialog.canChooseDirectories = true
    dialog.prompt = "Pin folder"
    NSApp.activate(ignoringOtherApps: true)
    guard dialog.runModal() == .OK, let folder = dialog.url else { return }
    var saved = store.data.destinations ?? []
    if !saved.contains(folder) {
      saved.append(folder)
      store.data.destinations = saved
    }
  }
}
struct ShelfPicker: View {
  let session: Session
  var body: some View {
    let store = session.store
    Menu {
      ForEach(store.data.names, id: \.self) { name in
        Button((store.data.currentShelf == name ? "✓  " : "") + name) {
          session.selectedFile = nil
          store.data.selectedShelf = name
        }
      }
      Divider()
      Button("New shelf…") { session.shelfPrompt() }
      if store.data.currentShelf != Library.tray {
        Button("Move contents to Tray and remove shelf") {
          store.data.removeShelf()
          session.selectedFile = nil
        }
      }
      Divider()
      Button("Pin destination folder…") { session.pinDestination() }
      if let folders = store.data.destinations, !folders.isEmpty {
        Menu("Unpin folder") {
          ForEach(folders, id: \.self) { url in
            Button(url.path) { store.data.destinations?.removeAll { $0 == url } }
          }
        }
      }
    } label: {
      HStack(spacing: 4) {
        line(
          store.data.currentShelf == Library.tray ? "Shelf" : store.data.currentShelf, 14, .semibold
        )
        glyph("chevron.down", 10, .ash)
        line("\(store.data.currentItems.count)", 12, .medium, .ash)
      }.frame(maxWidth: 112, alignment: .leading)
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 112).at(78, 19)
  }
}

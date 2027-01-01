import SwiftUI

extension Session {
  func noteError(_ message: String) {
    inDialog = true
    defer { inDialog = false }
    let alert = NSAlert()
    alert.messageText = "Notes"
    alert.informativeText = message
    alert.runModal()
  }
  func connectNotes(export: Note? = nil) {
    guard export?.sealed == nil, vault.unlocked == nil else { return }
    inDialog = true
    let input = export.map { Data(($0.name + "\n" + $0.body).utf8) }
    DispatchQueue.global(qos: .userInitiated).async {
      let importScript = """
        const a=Application("com.apple.Notes");
        const n=a.selection()[0];
        if(!n||n.passwordProtected())throw Error();
        JSON.stringify([n.name(),n.plaintext()])
        """
      let exportScript = """
        ObjC.import('Foundation')
        const a=Application("com.apple.Notes");
        const input=$.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;
        const text=ObjC.unwrap($.NSString.alloc.initWithDataEncoding(input,$.NSUTF8StringEncoding));
        const html=text.replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/\\n/g,'<br>');
        a.notes.push(a.Note({body:html}));
        JSON.stringify([])
        """
      let response = MediaBridge.run(input == nil ? importScript : exportScript, input: input)
      DispatchQueue.main.async {
        self.inDialog = false
        guard let response, let fields = try? JSONDecoder().decode([String].self, from: response)
        else {
          self.noteError(
            input == nil
              ? "Select an unprotected note in Apple Notes and allow Automation access."
              : "Check Automation access to Apple Notes.")
          return
        }
        if fields.count == 2 {
          var body = fields[1]
          if body.hasPrefix(fields[0] + "\n") { body.removeFirst(fields[0].count + 1) }
          let note = Note(title: fields[0], body: body)
          self.store.data.notes.insert(note, at: 0)
          self.open(.notes)
          self.noteID = note.id
        } else if input != nil {
          self.store.show(.init(title: "Apple Notes", text: "Saved a copy.", tab: .notes))
        }
      }
    }
  }
}

final class Stickies: NSObject, NSWindowDelegate {
  var hasPanels: Bool { !panels.isEmpty }
  private var panels = [UUID: NSPanel]()
  func hide(_ hidden: Bool) {
    for panel in panels.values {
      if hidden { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
    }
  }
  func dismiss(_ id: UUID) { panels[id]?.close() }
  func windowWillClose(_ notification: Notification) {
    guard let window = notification.object as? NSPanel else { return }
    panels = panels.filter { $0.value !== window }
  }
  func show(_ note: Note, store: Store) {
    guard note.sealed == nil else { return }
    if let existing = panels[note.id] {
      existing.makeKeyAndOrderFront(nil)
      return
    }
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 300, height: 236),
      styleMask: [.titled, .closable, .resizable, .nonactivatingPanel], backing: .buffered,
      defer: false)
    panel.isFloatingPanel = true
    panel.hidesOnDeactivate = false
    panel.title = "Sticky note"
    panel.titlebarAppearsTransparent = true
    panel.backgroundColor = NSColor(red: 1, green: 0.94, blue: 0.69, alpha: 1)
    panel.contentView = NSHostingView(rootView: StickyView(id: note.id, store: store))
    panel.isReleasedWhenClosed = false
    panel.delegate = self
    panel.center()
    panels[note.id] = panel
    panel.makeKeyAndOrderFront(nil)
  }
}
private struct StickyView: View {
  let id: UUID
  let store: Store
  func binding(_ field: WritableKeyPath<Note, String>) -> Binding<String> {
    Binding(
      get: { store.data.notes.first { $0.id == id && $0.sealed == nil }?[keyPath: field] ?? "" },
      set: { text in
        guard let i = store.data.notes.firstIndex(where: { $0.id == id && $0.sealed == nil }) else {
          return
        }
        store.data.notes[i][keyPath: field] = text
        store.data.notes[i].date = Date()
      })
  }
  var body: some View {
    VStack(alignment: .leading) {
      TextField("Title", text: binding(\.title)).font(.title3.bold()).textFieldStyle(.plain)
      TextEditor(text: binding(\.body)).scrollContentBackground(.hidden).font(.body)
    }.padding().frame(minWidth: 220, minHeight: 130).foregroundStyle(.black).environment(
      \.colorScheme, .light)
  }
}

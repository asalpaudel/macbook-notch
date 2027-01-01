import SwiftUI

struct NotesView: View {
  let session: Session
  @State private var query = ""
  var body: some View {
    let store = session.store
    if let i = store.data.notes.firstIndex(where: { $0.id == session.noteID }) {
      let current = store.data.notes[i]
      if current.sealed == nil {
        NoteEditor(session: session, note: store.editableNote(current.id)).id(current.id)
      } else if let unlocked = session.vault.unlocked, unlocked.id == current.id {
        NoteEditor(session: session, note: session.vault.binding(unlocked, store: store)).id(
          current.id)
      } else {
        ZStack {
          chip("Unlock with Touch ID", 180, .sun) {
            session.vault.authenticate(current, session: session)
          }.at(230, 108)
          tool("Back", "chevron.left", 15, .sun) { session.noteID = nil }.at(34, 19)
        }
      }
    } else {
      let notes = store.data.notes.filter {
        query.isEmpty || ($0.title + " " + $0.body).localizedCaseInsensitiveContains(query)
      }
      .sorted { $0.pinned != $1.pinned ? $0.pinned : $0.date > $1.date }
      ZStack {
        line("Notes", 15, .semibold).left(24, 19, 100)
        tool("Import selected Apple Note", "square.and.arrow.down", 15, .sun) {
          session.connectNotes()
        }.at(385, 19)
        tool("New note", "square.and.pencil", 15, .sun) { session.newNote() }.at(425, 19)
        SearchBar(text: $query, hint: "Search notes").at(230, 57)
        if notes.isEmpty { chip("New note", 120, .sun) { session.newNote() }.at(230, 133) }
        ScrollView {
          LazyVStack(spacing: 5) {
            ForEach(notes) { note in
              Button {
                session.noteID = note.id
              } label: {
                HStack(spacing: 12) {
                  glyph(
                    note.sealed != nil ? "lock.fill" : note.pinned ? "pin.fill" : "note.text", 14,
                    note.pinned ? .sun : .ash
                  )
                  .frame(width: 22)
                  line(note.name, 14, .medium)
                  Spacer()
                  line(
                    note.date.formatted(
                      date: Calendar.current.isDateInToday(note.date) ? .omitted : .abbreviated,
                      time: .shortened), 12, .regular, .ash)
                }.padding(.horizontal, 11).frame(height: 36).background(
                  note.pinned ? Color(0x302817) : .clear, in: RoundedRectangle(cornerRadius: 10))
              }.contextMenu {
                if note.sealed == nil {
                  Button("Float as sticky note") { session.stickies.show(note, store: store) }
                  Button(note.pinned ? "Unpin" : "Pin") {
                    if let i = store.data.notes.firstIndex(where: { $0.id == note.id }) {
                      store.data.notes[i].pinned.toggle()
                    }
                  }
                  Button("Copy Markdown") {
                    store.history.copy(Clip(text: "# " + note.name + "\n" + note.body))
                  }
                }
                Button("Delete…", role: .destructive) {
                  session.inDialog = true
                  defer { session.inDialog = false }
                  let a = NSAlert()
                  a.messageText = "Delete “" + note.name + "”?"
                  a.addButton(withTitle: "Cancel")
                  a.addButton(withTitle: "Delete")
                  if a.runModal() == .alertSecondButtonReturn {
                    session.stickies.dismiss(note.id)
                    store.data.notes.removeAll { $0.id == note.id }
                  }
                }.disabled(note.sealed != nil)
              }
            }
          }
        }.frame(width: 418, height: 119).allowsHitTesting(!notes.isEmpty).at(230, 138)
      }
    }
  }
}
extension Store {
  func editableNote(_ id: UUID) -> Binding<Note> {
    Binding(
      get: { self.data.notes.first { $0.id == id && $0.sealed == nil } ?? Note(id: id) },
      set: { value in
        guard value.id == id, value.sealed == nil,
          let index = self.data.notes.firstIndex(where: { $0.id == id && $0.sealed == nil })
        else { return }
        self.data.notes[index] = value
      })
  }
}
struct NoteEditor: View {
  let session: Session
  @Binding var note: Note
  @FocusState var title: Bool
  @State private var editor = MarkdownText()
  func back() {
    session.noteID = nil
    session.editing = false
    session.large = false
    session.store.flush()
  }
  var body: some View {
    let extra: CGFloat = session.large ? 142 : 0
    ZStack {
      Button(action: back) {
        Label("All notes", systemImage: "chevron.left").font(.system(size: 12, weight: .medium))
          .foregroundStyle(Color.sun)
      }.at(56, 19)
      tool("Search notes", "magnifyingglass", 13, .ash, back).at(360, 19)
      tool("Pin", note.pinned ? "pin.fill" : "pin", 13, .sun) { note.pinned.toggle() }.at(392, 19)
      tool("New note", "square.and.pencil", 14, .sun) { session.newNote() }.at(426, 19)
      TextField("Title", text: $note.title).textFieldStyle(.plain).font(
        .system(size: 21, weight: .bold)
      ).focused($title)
        .onSubmit { editor.focus() }.onChange(of: title) { _, active in
          if active { session.editing = true }
        }
        .onChange(of: note.title) { _, _ in note.date = Date() }.left(24, 55, 325)
      line(
        session.store.saveError ? "Save failed" : session.store.dirty ? "Saving…" : "✓  Saved", 12,
        .medium, session.store.saveError ? .red : .ash
      ).at(401, 55)
      BodyEditor(editor: editor, text: $note.body, session: session).frame(
        width: 416, height: 86 + extra
      ).at(230, 117 + extra / 2)
        .onChange(of: note.body) { _, _ in note.date = Date() }
      Color.tile.frame(width: 416, height: 1).at(230, 162 + extra)
      Button {
        editor.wrap("**")
      } label: {
        line("Aa", 16, .medium, .sun)
      }.help("Bold Markdown").at(34, 184 + extra)
      tool("Checklist", "checklist", 16, .sun) { editor.checklist() }.at(77, 184 + extra)
      tool("Link a file", "paperclip", 15, .sun) {
        session.choose { urls in
          editor.append(
            urls.map { "[\($0.lastPathComponent)](\($0.absoluteString))" }.joined(separator: "\n"))
        }
      }.at(121, 184 + extra)
      tool("Code", "chevron.left.forwardslash.chevron.right", 14, .sun) {
        editor.wrap(String(UnicodeScalar(96)))
      }.at(163, 184 + extra)
      if session.vault.unlocked == nil {
        tool("Read in teleprompter", "text.alignleft", 14, .sun) {
          let text = note.body
          session.tools(.prompt)
          session.script = text
        }.disabled(note.body.isEmpty).at(366, 184 + extra)
        tool("Float as sticky note", "macwindow.on.rectangle", 14, .sun) {
          session.stickies.show(note, store: session.store)
        }.at(241, 184 + extra)
        tool("Save copy in Apple Notes", "square.and.arrow.up", 14, .sun) {
          session.connectNotes(export: note)
        }.at(283, 184 + extra)
        tool("Protect with Touch ID", "lock", 14, .sun) {
          session.vault.authenticate(note, session: session)
        }.at(325, 184 + extra)
      } else {
        Menu {
          Button("Lock now") { back() }
          Button("Remove protection") { session.vault.removeProtection(session.store) }
        } label: {
          Label("Protected", systemImage: "lock.fill")
        }.menuStyle(.borderlessButton).fixedSize().at(302, 184 + extra)
      }
      tool("Resize", "arrow.up.left.and.arrow.down.right", 14) { session.large.toggle() }.at(
        423, 184 + extra)
    }.tint(.sun).onAppear {
      if note.title.isEmpty && note.body.isEmpty {
        session.takeFocus?()
        title = true
      }
    }
  }
}

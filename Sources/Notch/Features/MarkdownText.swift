import SwiftUI

final class MarkdownText: NSTextView {
  var changed: ((String) -> Void)?
  var began: (() -> Void)?
  override func becomeFirstResponder() -> Bool {
    let result = super.becomeFirstResponder()
    if result { began?() }
    return result
  }
  func focus() { window?.makeFirstResponder(self) }
  func wrap(_ token: String) {
    focus()
    let r = selectedRange()
    let value = (string as NSString).substring(with: r)
    insertText(token + value + token, replacementRange: r)
    setSelectedRange(NSRange(location: r.location + token.utf16.count, length: r.length))
  }
  func append(_ content: String) {
    focus()
    insertText(
      (string.isEmpty ? "" : "\n") + content,
      replacementRange: NSRange(location: string.utf16.count, length: 0))
  }
  func checklist() { append("○  ") }
  override func mouseDown(with e: NSEvent) {
    let pt = convert(e.locationInWindow, from: nil)
    let i = characterIndexForInsertion(at: pt)
    let str = string as NSString
    let range = str.lineRange(for: NSRange(location: min(i, str.length), length: 0))
    if pt.x < 24, range.length > 0,
      ["○", "●"].contains(str.substring(with: NSRange(location: range.location, length: 1)))
    {
      insertText(
        str.substring(with: range).hasPrefix("○") ? "●" : "○",
        replacementRange: NSRange(location: range.location, length: 1))
      return
    }
    super.mouseDown(with: e)
  }
  override func didChangeText() {
    super.didChangeText()
    style()
    changed?(string)
  }
  func style() {
    guard let storage = textStorage else { return }
    let range = NSRange(location: 0, length: storage.length)
    let para = NSMutableParagraphStyle()
    para.lineSpacing = 7
    let attributes: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.white, .paragraphStyle: para,
    ]
    storage.beginEditing()
    storage.setAttributes(attributes, range: range)
    for match in Self.rows.matches(in: string, range: range) {
      let checked = (string as NSString).substring(with: match.range).hasPrefix("●")
      if checked {
        storage.addAttribute(
          .foregroundColor, value: NSColor.secondaryLabelColor, range: match.range)
      }
      storage.addAttribute(
        .foregroundColor, value: checked ? NSColor.systemYellow : NSColor.lightGray,
        range: NSRange(location: match.range.location, length: 1))
    }
    storage.endEditing()
    typingAttributes = attributes
  }
  static let rows = try! NSRegularExpression(pattern: "(?m)^[○●].*")
}
struct BodyEditor: NSViewRepresentable {
  let editor: MarkdownText
  @Binding var text: String
  let session: Session
  func makeNSView(context: Context) -> NSScrollView {
    let scroll = NSScrollView()
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.scrollerStyle = .overlay
    editor.isRichText = false
    editor.drawsBackground = false
    editor.isVerticallyResizable = true
    editor.isHorizontallyResizable = false
    editor.autoresizingMask = [.width]
    editor.textContainer?.widthTracksTextView = true
    editor.textContainer?.lineFragmentPadding = 2
    editor.textContainer?.containerSize = NSSize(
      width: 416, height: CGFloat.greatestFiniteMagnitude)
    editor.frame = CGRect(x: 0, y: 0, width: 416, height: 86)
    editor.allowsUndo = true
    editor.insertionPointColor = .systemYellow
    editor.string = text
    editor.style()
    scroll.documentView = editor
    return scroll
  }
  func updateNSView(_ view: NSScrollView, context: Context) {
    editor.began = { session.editing = true }
    editor.changed = { value in
      text = value
      session.editing = true
    }
  }
  static func dismantleNSView(_ view: NSScrollView, coordinator: ()) {
    (view.documentView as? MarkdownText)?.changed = nil
    (view.documentView as? MarkdownText)?.began = nil
  }
}

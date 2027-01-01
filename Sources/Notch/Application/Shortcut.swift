import AppKit
import Carbon.HIToolbox

final class QuickNoteShortcut {
  private var hotKey: EventHotKeyRef?
  private var handler: EventHandlerRef?
  let perform: () -> Void
  init(perform: @escaping () -> Void) {
    self.perform = perform
    var type = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, context in
        guard let context, let event else { return OSStatus(eventNotHandledErr) }
        var id = EventHotKeyID()
        guard
          GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
            MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr, id.signature == 0x4D42_4E54
        else { return OSStatus(eventNotHandledErr) }
        Unmanaged<QuickNoteShortcut>.fromOpaque(context).takeUnretainedValue().perform()
        return noErr
      }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    register()
  }
  func register() {
    if let old = hotKey {
      UnregisterEventHotKey(old)
      hotKey = nil
    }
    guard UserDefaults.standard.bool(forKey: "shortcut") else { return }
    let id = EventHotKeyID(signature: 0x4D42_4E54, id: 1)
    if RegisterEventHotKey(
      UInt32(kVK_ANSI_N), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0,
      &hotKey) != noErr
    {
      UserDefaults.standard.set(false, forKey: "shortcut")
      let alert = NSAlert()
      alert.messageText = "Control–Option–N is unavailable."
      alert.runModal()
    }
  }
  deinit {
    if let hotKey { UnregisterEventHotKey(hotKey) }
    if let handler { RemoveEventHandler(handler) }
  }
}

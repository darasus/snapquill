import Carbon
import SnipCore

extension CaptureMode {
    var shortcut: (key: Int, label: String) {
        switch self {
        case .area: return (kVK_ANSI_4, "4")
        case .window: return (kVK_ANSI_5, "5")
        case .screen: return (kVK_ANSI_3, "3")
        case .text: return (kVK_ANSI_6, "6")
        }
    }

    var symbol: String {
        switch self {
        case .area: return "viewfinder"
        case .window: return "macwindow"
        case .screen: return "display"
        case .text: return "text.viewfinder"
        }
    }
}

final class Shortcuts {
    private var registered: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private let action: (CaptureMode) -> Void
    private(set) var unavailable: Set<CaptureMode> = []

    init(action: @escaping (CaptureMode) -> Void) {
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard result == noErr, key.signature == 0x53514C4C,
                  CaptureMode.allCases.indices.contains(Int(key.id))
            else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<Shortcuts>.fromOpaque(userData).takeUnretainedValue()
            owner.action(CaptureMode.allCases[Int(key.id)])
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        for (index, mode) in CaptureMode.allCases.enumerated() {
            var reference: EventHotKeyRef?
            let key = EventHotKeyID(signature: 0x53514C4C, id: UInt32(index))
            if status == noErr,
               RegisterEventHotKey(UInt32(mode.shortcut.key), UInt32(cmdKey | shiftKey | optionKey),
                                   key, GetApplicationEventTarget(), 0, &reference) == noErr,
               let reference {
                registered.append(reference)
            } else {
                unavailable.insert(mode)
            }
        }
    }

    deinit {
        registered.forEach { UnregisterEventHotKey($0) }
        if let handler { RemoveEventHandler(handler) }
    }
}

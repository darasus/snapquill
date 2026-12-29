import AppKit
import Carbon
import SnipCore

extension CaptureMode {
    var shortcut: (key: Int, label: String) {
        switch self {
        case .area: return (kVK_ANSI_4, "4")
        case .window: return (kVK_ANSI_5, "5")
        case .screen: return (kVK_ANSI_3, "3")
        case .text: return (kVK_ANSI_6, "6")
        case .record: return (kVK_ANSI_7, "7")
        case .unified: return (kVK_ANSI_1, "1")
        case .repeatArea: return (kVK_ANSI_2, "2")
        case .scroll: return (kVK_ANSI_8, "8")
        case .timer: return (kVK_ANSI_9, "9")
        case .freeze: return (kVK_ANSI_0, "0")
        }
    }

    var symbol: String {
        switch self {
        case .area: return "viewfinder"
        case .window: return "macwindow"
        case .screen: return "display"
        case .text: return "text.viewfinder"
        case .record: return "record.circle"
        case .unified: return "square.dashed.inset.filled"
        case .repeatArea: return "repeat"
        case .scroll: return "scroll"
        case .timer: return "timer"
        case .freeze: return "snowflake"
        }
    }
}

struct KeyBinding: Codable, Equatable {
    let code: UInt16
    let flags: UInt
    let label: String

    static func standard(_ mode: CaptureMode) -> Self {
        Self(code: UInt16(mode.shortcut.key), flags: NSEvent.ModifierFlags([.command, .shift, .option]).rawValue,
             label: mode.shortcut.label)
    }

    var modifiers: NSEvent.ModifierFlags { .init(rawValue: flags) }
    var display: String {
        (modifiers.contains(.control) ? "⌃" : "") + (modifiers.contains(.option) ? "⌥" : "")
            + (modifiers.contains(.shift) ? "⇧" : "") + (modifiers.contains(.command) ? "⌘" : "") + label
    }

    var carbon: UInt32 {
        var result = 0
        if modifiers.contains(.command) { result |= cmdKey }
        if modifiers.contains(.option) { result |= optionKey }
        if modifiers.contains(.control) { result |= controlKey }
        if modifiers.contains(.shift) { result |= shiftKey }
        return UInt32(result)
    }
}

final class Shortcuts: ObservableObject {
    @Published private(set) var keys: [CaptureMode: KeyBinding] = [:]
    @Published private(set) var unavailable: Set<CaptureMode> = []
    @Published private(set) var recording: CaptureMode?
    @Published private(set) var warning: String?
    private var registered: [CaptureMode: EventHotKeyRef] = [:]
    private var monitor: Any?
    private let defaults: UserDefaults
    private var handler: EventHandlerRef?
    private let action: (CaptureMode) -> Void

    init(defaults: UserDefaults = .standard, action: @escaping (CaptureMode) -> Void) {
        self.action = action
        self.defaults = defaults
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
            let mode = CaptureMode.allCases[Int(key.id)]
            if owner.recording == nil { owner.action(mode) }
            else if let binding = owner.keys[mode] { owner.assign(binding) }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        for mode in CaptureMode.allCases {
            let name = "shortcut." + mode.rawValue
            let binding: KeyBinding
            if let data = defaults.data(forKey: name) {
                guard let decoded = try? JSONDecoder().decode(KeyBinding.self, from: data) else { continue }
                binding = decoded
            } else { binding = .standard(mode) }
            keys[mode] = binding
            if status != noErr || !register(binding, for: mode) { unavailable.insert(mode) }
        }
    }

    private func register(_ binding: KeyBinding, for mode: CaptureMode) -> Bool {
        guard handler != nil else { return false }
        let id = EventHotKeyID(signature: 0x53514C4C, id: UInt32(CaptureMode.allCases.firstIndex(of: mode)!))
        var reference: EventHotKeyRef?
        guard RegisterEventHotKey(UInt32(binding.code), binding.carbon, id, GetApplicationEventTarget(), 0,
                                  &reference) == noErr, let reference else { return false }
        unregister(mode)
        registered[mode] = reference
        return true
    }

    private func unregister(_ mode: CaptureMode) {
        if let old = registered.removeValue(forKey: mode) { UnregisterEventHotKey(old) }
    }

    func record(_ mode: CaptureMode) {
        stop()
        recording = mode
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.recording != nil else { return event }
            if !event.isARepeat { self.read(event) }
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
        warning = nil
    }

    private func read(_ event: NSEvent) {
        let code = Int(event.keyCode)
        if code == kVK_Escape { stop(); return }
        if code == kVK_Delete || code == kVK_ForwardDelete {
            if let recording { clear(recording) }
            return
        }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let names = [kVK_Space: "Space", kVK_Return: "↩", kVK_LeftArrow: "←", kVK_RightArrow: "→",
                     kVK_DownArrow: "↓", kVK_UpArrow: "↑", kVK_Tab: "⇥"]
        let character = event.characters(byApplyingModifiers: []) ?? ""
        let function = character.unicodeScalars.first.map { Int($0.value) - NSF1FunctionKey + 1 } ?? 0
        let isFunction = (1...20).contains(function)
        guard isFunction || !flags.intersection([.command, .control, .option]).isEmpty else {
            warning = "Include ⌘, ⌥ or ⌃, or use a function key."
            return
        }
        let label = isFunction ? "F\(function)" : (names[code] ?? character.uppercased())
        guard !label.isEmpty, !label.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
            warning = "Try another key."
            return
        }
        if flags == .command && [kVK_ANSI_Q, kVK_ANSI_W, kVK_ANSI_Comma, kVK_ANSI_O, kVK_ANSI_S,
                                  kVK_ANSI_Z, kVK_ANSI_C, kVK_ANSI_A, kVK_ANSI_V, kVK_ANSI_X, kVK_Return].contains(code) {
            warning = "That shortcut is used by an app menu."
            return
        }
        assign(KeyBinding(code: event.keyCode, flags: flags.rawValue, label: label))
    }

    private func assign(_ binding: KeyBinding) {
        guard let mode = recording else { return }
        if let conflict = keys.first(where: { $0.value.code == binding.code && $0.value.flags == binding.flags }) {
            if conflict.key != mode {
                warning = "Already assigned to \(conflict.key.rawValue)."
                return
            }
            if registered[mode] != nil { stop(); return }
        }
        guard register(binding, for: mode) else {
            warning = "This shortcut is unavailable. Try another combination."
            return
        }
        keys[mode] = binding
        unavailable.remove(mode)
        defaults.set(try? JSONEncoder().encode(binding), forKey: "shortcut." + mode.rawValue)
        stop()
    }

    func clear(_ mode: CaptureMode) {
        stop()
        unregister(mode)
        keys[mode] = nil
        unavailable.remove(mode)
        defaults.set(Data(), forKey: "shortcut." + mode.rawValue)
    }

    func restore() {
        stop()
        CaptureMode.allCases.forEach(unregister)
        unavailable.removeAll()
        for mode in CaptureMode.allCases {
            defaults.removeObject(forKey: "shortcut." + mode.rawValue)
            keys[mode] = .standard(mode)
            if !register(.standard(mode), for: mode) { unavailable.insert(mode) }
        }
    }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
        registered.values.forEach { UnregisterEventHotKey($0) }
        if let handler { RemoveEventHandler(handler) }
    }
}

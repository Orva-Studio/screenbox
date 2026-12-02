import Cocoa
import Carbon.HIToolbox

/// A key plus modifiers, in the form Carbon's `RegisterEventHotKey` takes.
struct KeyCombo: Equatable, Codable {
    var keyCode: UInt32
    /// Carbon modifier mask (`cmdKey | optionKey ...`), not `NSEvent.ModifierFlags`.
    var modifiers: UInt32
    /// How the key itself reads, captured when it was recorded ("B", "F5", "Space").
    var key: String

    /// Carbon knows a shortcut by key code and modifiers only; the label can
    /// differ for the same chord (recorded under another keyboard layout).
    static func == (a: KeyCombo, b: KeyCombo) -> Bool {
        a.keyCode == b.keyCode && a.modifiers == b.modifiers
    }

    /// In the order macOS menus use: ⌃⌥⇧⌘.
    var label: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + key
    }

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var mask: UInt32 = 0
        if flags.contains(.control) { mask |= UInt32(controlKey) }
        if flags.contains(.option) { mask |= UInt32(optionKey) }
        if flags.contains(.shift) { mask |= UInt32(shiftKey) }
        if flags.contains(.command) { mask |= UInt32(cmdKey) }
        return mask
    }

    /// The combo a key event describes, or nil if it can't be a global shortcut:
    /// a bare key or Shift-only chord would fire every time you typed it.
    /// Function keys are the exception, since nobody types them.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        let code = Int(event.keyCode)
        let name = KeyCombo.specialKeys[code]
            ?? event.characters(byApplyingModifiers: [])?.uppercased()
        guard let name, !name.isEmpty,
              !flags.intersection([.control, .option, .command]).isEmpty || KeyCombo.functionKeys.contains(code)
        else { return nil }
        self.init(keyCode: UInt32(code), modifiers: KeyCombo.carbonModifiers(flags), key: name)
    }

    init(keyCode: UInt32, modifiers: UInt32, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    private static let functionKeys: Set<Int> = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    /// Keys whose character is invisible or unhelpful as a label.
    private static let specialKeys: [Int: String] = {
        var names: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
            kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→",
            kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘",
            kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        ]
        for (index, code) in [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9,
                              kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16,
                              kVK_F17, kVK_F18, kVK_F19, kVK_F20].enumerated() {
            names[code] = "F\(index + 1)"
        }
        return names
    }()
}

/// The shortcuts that work from any app, as opposed to the single keys that
/// only work while drawing.
enum GlobalAction: UInt32, CaseIterable {
    // Raw values are the Carbon hotkey ids, so they must stay unique and stable.
    case draw = 1, clickThrough = 2, fade = 3

    var title: String {
        switch self {
        case .draw: "Start or stop drawing"
        case .clickThrough: "Click through"
        case .fade: "Marks fade out"
        }
    }

    var defaultCombo: KeyCombo {
        let mods = UInt32(controlKey | optionKey | cmdKey)
        switch self {
        case .draw: return KeyCombo(keyCode: UInt32(kVK_ANSI_B), modifiers: mods, key: "B")
        case .clickThrough: return KeyCombo(keyCode: UInt32(kVK_ANSI_X), modifiers: mods, key: "X")
        case .fade: return KeyCombo(keyCode: UInt32(kVK_ANSI_F), modifiers: mods, key: "F")
        }
    }
}

/// Registers the global shortcuts with Carbon, which needs no Accessibility
/// permission, and rebinds them.
final class HotKeys {
    enum RebindError: Error {
        /// Another ScreenBox shortcut already uses the combo.
        case taken(by: GlobalAction)
        /// Carbon refused it, usually because another app holds it.
        case unavailable

        var message: String {
            switch self {
            case .taken(let other): "That's already the shortcut for “\(other.title)”."
            case .unavailable: "Another app is using that shortcut. Try a different one."
            }
        }
    }

    var onPress: ((GlobalAction) -> Void)?

    private let prefs = Prefs.shared
    private var refs: [GlobalAction: EventHotKeyRef] = [:]
    /// Actions bound in Settings this session, which hold their keys exclusively.
    /// Kept across suspend/resume so recording doesn't quietly turn that off.
    private var exclusive: Set<GlobalAction> = []
    private(set) var isSuspended = false
    private static let signature = OSType(0x5342_4F58) // 'SBOX'

    /// Installs the one event handler every shortcut lands in. Done once at
    /// launch: installing it again per rebind would stack handlers and fire
    /// each press several times.
    init() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData -> OSStatus in
            guard let userData else { return noErr }
            let hotKeys = Unmanaged<HotKeys>.fromOpaque(userData).takeUnretainedValue()

            // On a read failure `pressed` stays zeroed, which matches no
            // action; do nothing rather than fall through to draw mode.
            var pressed = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            guard status == noErr, let action = GlobalAction(rawValue: pressed.id) else { return noErr }
            DispatchQueue.main.async { hotKeys.onPress?(action) }
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    /// Registers every action's current combo. A failure is logged rather than
    /// fatal: one taken combo shouldn't stop the others from working. Shared
    /// rather than exclusive, so a saved shortcut another app also happens to
    /// use keeps working as it always has.
    func registerAll() {
        for action in GlobalAction.allCases where refs[action] == nil {
            if let ref = register(prefs.combo(for: action), as: action, exclusive: exclusive.contains(action)) {
                refs[action] = ref
            } else {
                NSLog("ScreenBox: could not register the \(action) shortcut \(prefs.combo(for: action).label)")
            }
        }
    }

    /// False when the action's saved combo couldn't be registered, so pressing
    /// it does nothing.
    func isRegistered(_ action: GlobalAction) -> Bool {
        refs[action] != nil
    }

    /// Releases every shortcut while one is being recorded, so its keys reach
    /// the recorder instead of firing.
    func suspend() {
        unregisterAll()
        isSuspended = true
    }

    func resume() {
        isSuspended = false
        registerAll()
    }

    /// Lets every combo through to the app while a shortcut is being recorded,
    /// so pressing the current ⌃⌥⌘B records it instead of starting to draw.
    func unregisterAll() {
        refs.values.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
    }

    /// Moves `action` to `combo` only if that fully works: the new combo is
    /// registered before the old one is let go, and saved only on success.
    func rebind(_ action: GlobalAction, to combo: KeyCombo) -> RebindError? {
        if combo == prefs.combo(for: action), refs[action] != nil { return nil }
        if let other = GlobalAction.allCases.first(where: { $0 != action && prefs.combo(for: $0) == combo }) {
            return .taken(by: other)
        }
        // Exclusive, so a combo another app already holds is refused here
        // instead of both apps reacting to one press.
        guard let ref = register(combo, as: action, exclusive: true) else { return .unavailable }
        if let old = refs[action] { UnregisterEventHotKey(old) }
        refs[action] = ref
        exclusive.insert(action)
        prefs.setCombo(combo, for: action)
        return nil
    }

    private func register(_ combo: KeyCombo, as action: GlobalAction, exclusive: Bool) -> EventHotKeyRef? {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(combo.keyCode, combo.modifiers,
                                         EventHotKeyID(signature: HotKeys.signature, id: action.rawValue),
                                         GetApplicationEventTarget(),
                                         exclusive ? OptionBits(kEventHotKeyExclusive) : 0, &ref)
        return status == noErr ? ref : nil
    }
}

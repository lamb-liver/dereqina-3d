import AppKit
import Carbon.HIToolbox

extension HotkeyChord {
    // Preferences store character values. RegisterEventHotKey takes virtual
    // key codes instead (e.g. the character "1" has the code of the space bar).
    private static let keys: [UInt32: UInt32] = {
        var table = [UInt32: UInt32]()
        func add(_ chars: String, _ codes: [Int]) {
            precondition(chars.unicodeScalars.count == codes.count)
            for (char, code) in zip(chars.unicodeScalars, codes) { table[char.value] = UInt32(code) }
        }
        add("ABCDEFGHIJKLMNOPQRSTUVWXYZ", [
            kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F,
            kVK_ANSI_G, kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L,
            kVK_ANSI_M, kVK_ANSI_N, kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q, kVK_ANSI_R,
            kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U, kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X,
            kVK_ANSI_Y, kVK_ANSI_Z
        ])
        let digits = [kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4,
                      kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        add("0123456789", digits)
        add(")!@#$%^&*(", digits)
        let punctuation = [kVK_ANSI_Grave, kVK_ANSI_Minus, kVK_ANSI_Equal, kVK_ANSI_LeftBracket,
                           kVK_ANSI_RightBracket, kVK_ANSI_Backslash, kVK_ANSI_Semicolon,
                           kVK_ANSI_Quote, kVK_ANSI_Comma, kVK_ANSI_Period, kVK_ANSI_Slash]
        add(#"`-=[]\;',./"#, punctuation)
        add(#"~_+{}|:"<>?"#, punctuation)
        add(" \t\r\u{7f}", [kVK_Space, kVK_Tab, kVK_Return, kVK_Delete])
        for (key, code) in zip([NSUpArrowFunctionKey, NSDownArrowFunctionKey, NSLeftArrowFunctionKey,
                                NSRightArrowFunctionKey, NSHomeFunctionKey, NSEndFunctionKey,
                                NSPageUpFunctionKey, NSPageDownFunctionKey, NSDeleteFunctionKey],
                               [kVK_UpArrow, kVK_DownArrow, kVK_LeftArrow, kVK_RightArrow, kVK_Home,
                                kVK_End, kVK_PageUp, kVK_PageDown, kVK_ForwardDelete]) {
            table[UInt32(key)] = UInt32(code)
        }
        for (i, code) in [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8,
                          kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15,
                          kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20].enumerated() {
            table[UInt32(NSF1FunctionKey + i)] = UInt32(code)
        }
        return table
    }()

    var virtualKey: UInt32? { Self.keys[Safety.asciiUpper(key)] }

    var carbonModifiers: UInt32 {
        var mods: UInt32 = 0
        if modifiers & Safety.macOption != 0 { mods |= UInt32(optionKey) }
        if modifiers & Safety.macCommand != 0 { mods |= UInt32(cmdKey) }
        if modifiers & Safety.macShift != 0 { mods |= UInt32(shiftKey) }
        if modifiers & Safety.macControl != 0 { mods |= UInt32(controlKey) }
        return mods
    }

    var systemConflict: Bool {
        if Safety.macSystemConflict(key: key, modifiers: modifiers) { return true }
        var list: Unmanaged<CFArray>?
        guard let code = virtualKey, CopySymbolicHotKeys(&list) == noErr,
              let shortcuts = list?.takeRetainedValue() as? [[String: NSNumber]] else { return false }
        return shortcuts.contains {
            $0[kHISymbolicHotKeyEnabled as String]?.boolValue == true &&
            $0[kHISymbolicHotKeyCode as String]?.uint32Value == code &&
            $0[kHISymbolicHotKeyModifiers as String]?.uint32Value == carbonModifiers
        }
    }

    static func binding(key: UInt32, modifiers: UInt32) -> HotkeyChord {
        var chord = HotkeyChord(assigned: true, key: key, modifiers: modifiers)
        chord.label = Safety.chordLabel(key: key, modifiers: modifiers)
        switch Int(key) {
        case 32: chord.label += "空白鍵"
        case 9: chord.label += "⇥"
        case 13: chord.label += "↩"
        case 127: chord.label += "⌫"
        case NSF1FunctionKey...NSF20FunctionKey: chord.label += "F\(Int(key) - NSF1FunctionKey + 1)"
        default:
            let names = [NSUpArrowFunctionKey:"↑", NSDownArrowFunctionKey:"↓", NSLeftArrowFunctionKey:"←",
                         NSRightArrowFunctionKey:"→", NSHomeFunctionKey:"↖", NSEndFunctionKey:"↘",
                         NSPageUpFunctionKey:"⇞", NSPageDownFunctionKey:"⇟", NSDeleteFunctionKey:"⌦"]
            if let name = names[Int(key)] { chord.label += name }
            else if chord.virtualKey == nil { chord.label += "未知按鍵" }
        }
        return chord
    }
}

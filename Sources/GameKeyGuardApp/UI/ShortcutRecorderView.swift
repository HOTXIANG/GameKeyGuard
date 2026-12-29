import AppKit
import Carbon.HIToolbox
import GameKeyGuardCore
import os
import SwiftUI

enum ShortcutKeyFormatter {
    static let escapeKeyCode: UInt16 = 53
    static let capsLockKeyCode: UInt16 = 57
    static let functionKeyCode: UInt16 = 63

    private static let modifierKeyNames: [UInt16: String] = [
        54: "右⌘",
        55: "左⌘",
        61: "右⌥",
        58: "左⌥",
        60: "右⇧",
        56: "左⇧",
        62: "右⌃",
        59: "左⌃",
    ]

    private static let keyNames: [UInt16: String] = [
        UInt16(kVK_ANSI_A): "A",
        UInt16(kVK_ANSI_B): "B",
        UInt16(kVK_ANSI_C): "C",
        UInt16(kVK_ANSI_D): "D",
        UInt16(kVK_ANSI_E): "E",
        UInt16(kVK_ANSI_F): "F",
        UInt16(kVK_ANSI_G): "G",
        UInt16(kVK_ANSI_H): "H",
        UInt16(kVK_ANSI_I): "I",
        UInt16(kVK_ANSI_J): "J",
        UInt16(kVK_ANSI_K): "K",
        UInt16(kVK_ANSI_L): "L",
        UInt16(kVK_ANSI_M): "M",
        UInt16(kVK_ANSI_N): "N",
        UInt16(kVK_ANSI_O): "O",
        UInt16(kVK_ANSI_P): "P",
        UInt16(kVK_ANSI_Q): "Q",
        UInt16(kVK_ANSI_R): "R",
        UInt16(kVK_ANSI_S): "S",
        UInt16(kVK_ANSI_T): "T",
        UInt16(kVK_ANSI_U): "U",
        UInt16(kVK_ANSI_V): "V",
        UInt16(kVK_ANSI_W): "W",
        UInt16(kVK_ANSI_X): "X",
        UInt16(kVK_ANSI_Y): "Y",
        UInt16(kVK_ANSI_Z): "Z",
        UInt16(kVK_ANSI_0): "0",
        UInt16(kVK_ANSI_1): "1",
        UInt16(kVK_ANSI_2): "2",
        UInt16(kVK_ANSI_3): "3",
        UInt16(kVK_ANSI_4): "4",
        UInt16(kVK_ANSI_5): "5",
        UInt16(kVK_ANSI_6): "6",
        UInt16(kVK_ANSI_7): "7",
        UInt16(kVK_ANSI_8): "8",
        UInt16(kVK_ANSI_9): "9",
        UInt16(kVK_ANSI_Minus): "-",
        UInt16(kVK_ANSI_Equal): "=",
        UInt16(kVK_ANSI_LeftBracket): "[",
        UInt16(kVK_ANSI_RightBracket): "]",
        UInt16(kVK_ANSI_Backslash): "\\",
        UInt16(kVK_ANSI_Semicolon): ";",
        UInt16(kVK_ANSI_Quote): "'",
        UInt16(kVK_ANSI_Comma): ",",
        UInt16(kVK_ANSI_Period): ".",
        UInt16(kVK_ANSI_Slash): "/",
        UInt16(kVK_ANSI_Grave): "`",
        UInt16(kVK_Space): "Space",
        UInt16(kVK_Return): "↩",
        UInt16(kVK_Tab): "⇥",
        UInt16(kVK_Delete): "⌫",
        UInt16(kVK_ForwardDelete): "⌦",
        UInt16(kVK_Escape): "⎋",
        UInt16(kVK_LeftArrow): "←",
        UInt16(kVK_RightArrow): "→",
        UInt16(kVK_UpArrow): "↑",
        UInt16(kVK_DownArrow): "↓",
        UInt16(kVK_Home): "Home",
        UInt16(kVK_End): "End",
        UInt16(kVK_PageUp): "PgUp",
        UInt16(kVK_PageDown): "PgDn",
        UInt16(kVK_F1): "F1",
        UInt16(kVK_F2): "F2",
        UInt16(kVK_F3): "F3",
        UInt16(kVK_F4): "F4",
        UInt16(kVK_F5): "F5",
        UInt16(kVK_F6): "F6",
        UInt16(kVK_F7): "F7",
        UInt16(kVK_F8): "F8",
        UInt16(kVK_F9): "F9",
        UInt16(kVK_F10): "F10",
        UInt16(kVK_F11): "F11",
        UInt16(kVK_F12): "F12",
        UInt16(kVK_F13): "F13",
        UInt16(kVK_F14): "F14",
        UInt16(kVK_F15): "F15",
        UInt16(kVK_F16): "F16",
        UInt16(kVK_F17): "F17",
        UInt16(kVK_F18): "F18",
        UInt16(kVK_F19): "F19",
        UInt16(kVK_F20): "F20",
    ]

    private static let functionKeyCodes: Set<UInt16> = [
        UInt16(kVK_F1), UInt16(kVK_F2), UInt16(kVK_F3), UInt16(kVK_F4),
        UInt16(kVK_F5), UInt16(kVK_F6), UInt16(kVK_F7), UInt16(kVK_F8),
        UInt16(kVK_F9), UInt16(kVK_F10), UInt16(kVK_F11), UInt16(kVK_F12),
        UInt16(kVK_F13), UInt16(kVK_F14), UInt16(kVK_F15), UInt16(kVK_F16),
        UInt16(kVK_F17), UInt16(kVK_F18), UInt16(kVK_F19), UInt16(kVK_F20),
    ]

    static func isFunctionKey(_ keyCode: UInt16) -> Bool {
        functionKeyCodes.contains(keyCode)
    }

    static func isSupportedModifierKeyCode(_ keyCode: UInt16) -> Bool {
        modifierKeyNames[keyCode] != nil
    }

    static func modifierKeyDisplayName(for keyCode: UInt16) -> String {
        modifierKeyNames[keyCode] ?? "Key(\(keyCode))"
    }

    static func keyDisplayName(for keyCode: UInt16) -> String {
        if let known = keyNames[keyCode] {
            return known
        }
        if let mod = modifierKeyNames[keyCode] {
            return mod
        }
        return "Key(\(keyCode))"
    }

    static func displayString(for toggleKey: SafeToggleKey) -> String {
        switch toggleKey {
        case let .modifierTap(keyCode, _):
            return modifierKeyDisplayName(for: keyCode)
        case let .keyCombo(keyCode, modifiers):
            return displayString(keyCode: keyCode, modifiers: modifiers)
        }
    }

    static func displayString(keyCode: UInt16, modifiers: ModifierFlags) -> String {
        "\(modifiers.displaySymbols)\(keyDisplayName(for: keyCode))"
    }
}

struct SafeToggleKeyRecorderView: View {
    let currentKey: SafeToggleKey
    let existingRules: [CustomShortcutRule]
    let onRecord: (SafeToggleKey) -> Void

    @State private var isRecording = false
    @State private var pendingModifierKeyCode: UInt16?
    @State private var monitorHandle = LocalEventMonitorHandle()
    @State private var warningText: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 8) {
                Text(isRecording ? "请按下单修饰键或组合键（Esc 取消）" : ShortcutKeyFormatter.displayString(for: currentKey))
                    .font(.system(.body, design: isRecording ? .default : .monospaced))
                    .foregroundStyle(isRecording ? Color.accentColor : Color.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isRecording ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.12))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(isRecording ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: 1)
                    )

                Button(isRecording ? "取消" : "录制") {
                    if isRecording {
                        stopRecording()
                    } else {
                        startRecording()
                    }
                }
            }

            if let warningText {
                Text(warningText)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func startRecording() {
        stopRecording()
        warningText = nil
        pendingModifierKeyCode = nil
        isRecording = true

        let token = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            let type = event.type
            let keyCode = event.keyCode
            let rawFlags = UInt64(event.modifierFlags.rawValue)
            let isRepeat = event.isARepeat
            let consumed = MainActor.assumeIsolated {
                handleEvent(type: type, keyCode: keyCode, rawFlags: rawFlags, isRepeat: isRepeat)
            }
            return consumed ? nil : event
        }
        monitorHandle.replace(token)
    }

    private func stopRecording() {
        monitorHandle.invalidate()
        pendingModifierKeyCode = nil
        isRecording = false
    }

    private func handleEvent(
        type: NSEvent.EventType,
        keyCode: UInt16,
        rawFlags: UInt64,
        isRepeat: Bool
    ) -> Bool {
        guard isRecording else {
            return false
        }

        let modifiers = ModifierFlags(cgEventFlags: rawFlags)

        switch type {
        case .flagsChanged:
            guard ShortcutKeyFormatter.isSupportedModifierKeyCode(keyCode) else {
                // Ignore Caps Lock / Fn or cancel pending modifier tap if another modifier interferes.
                if keyCode != ShortcutKeyFormatter.capsLockKeyCode && keyCode != ShortcutKeyFormatter.functionKeyCode {
                    pendingModifierKeyCode = nil
                }
                return true
            }

            let isPressed = isModifierPressed(keyCode: keyCode, rawFlags: rawFlags, modifiers: modifiers)
            if isPressed {
                let otherModifiers = SafeToggleDetector.modifierMask(forModifierKeyCode: keyCode)
                    .map { modifiers.subtracting($0) } ?? modifiers
                let otherDeviceBits = otherDeviceModifierBits(for: keyCode, rawFlags: rawFlags)
                if otherModifiers.isEmpty && otherDeviceBits == 0 {
                    pendingModifierKeyCode = keyCode
                } else {
                    pendingModifierKeyCode = nil
                }
            } else if pendingModifierKeyCode == keyCode {
                let recorded = SafeToggleKey.modifierTap(keyCode: keyCode, maxDurationMs: 400)
                stopRecording()
                applyWarningIfNeeded(for: recorded)
                onRecord(recorded)
            }
            return true

        case .keyDown:
            pendingModifierKeyCode = nil
            if isRepeat {
                return true
            }
            if keyCode == ShortcutKeyFormatter.escapeKeyCode && modifiers.isEmpty {
                stopRecording()
                return true
            }
            guard !ShortcutKeyFormatter.isSupportedModifierKeyCode(keyCode) else {
                return true
            }
            let recorded = SafeToggleKey.keyCombo(keyCode: keyCode, modifiers: modifiers)
            stopRecording()
            applyWarningIfNeeded(for: recorded)
            onRecord(recorded)
            return true

        default:
            return false
        }
    }

    private func applyWarningIfNeeded(for toggleKey: SafeToggleKey) {
        let conflicts = ShortcutConflictChecker.findConflictingRules(for: toggleKey, in: existingRules)
        if !conflicts.isEmpty {
            warningText = "与 \(conflicts.count) 条已启用自定义规则冲突"
        } else {
            warningText = nil
        }
    }

    private static let allDeviceModifierMask: UInt64 =
        0x0001 | 0x2000 | 0x0002 | 0x0004 | 0x0008 | 0x0010 | 0x0020 | 0x0040

    private static func deviceBit(for keyCode: UInt16) -> UInt64? {
        switch keyCode {
        case 54: return 0x0010 // Right Cmd
        case 55: return 0x0008 // Left Cmd
        case 61: return 0x0040 // Right Opt
        case 58: return 0x0020 // Left Opt
        case 60: return 0x0004 // Right Shift
        case 56: return 0x0002 // Left Shift
        case 62: return 0x2000 // Right Ctrl
        case 59: return 0x0001 // Left Ctrl
        default: return nil
        }
    }

    private static func familyDeviceMask(for mask: ModifierFlags) -> UInt64 {
        switch mask {
        case .command: return 0x0008 | 0x0010
        case .option: return 0x0020 | 0x0040
        case .shift: return 0x0002 | 0x0004
        case .control: return 0x0001 | 0x2000
        default: return 0
        }
    }

    private func otherDeviceModifierBits(for keyCode: UInt16, rawFlags: UInt64) -> UInt64 {
        guard let targetBit = Self.deviceBit(for: keyCode) else {
            return rawFlags & Self.allDeviceModifierMask
        }
        return rawFlags & (Self.allDeviceModifierMask & ~targetBit)
    }

    private func isModifierPressed(
        keyCode: UInt16,
        rawFlags: UInt64,
        modifiers: ModifierFlags
    ) -> Bool {
        guard let mask = SafeToggleDetector.modifierMask(forModifierKeyCode: keyCode) else {
            return false
        }
        if let bit = Self.deviceBit(for: keyCode) {
            let familyBits = Self.familyDeviceMask(for: mask)
            if (rawFlags & familyBits) != 0 {
                return (rawFlags & bit) != 0
            }
        }
        return modifiers.contains(mask)
    }
}

struct KeyComboRecorderView: View {
    @Binding var keyCode: UInt16?
    @Binding var modifiers: ModifierFlags
    let safeToggleKey: SafeToggleKey
    let existingRules: [CustomShortcutRule]
    let excludingRuleID: UUID?

    @State private var isRecording = false
    @State private var monitorHandle = LocalEventMonitorHandle()

    private var conflictWarning: String? {
        guard let keyCode else {
            return nil
        }
        if ShortcutConflictChecker.conflictsWithToggleKey(
            keyCode: keyCode,
            modifiers: modifiers,
            toggleKey: safeToggleKey
        ) {
            return "与安全切换键（\(ShortcutKeyFormatter.displayString(for: safeToggleKey))）冲突，无法保存"
        }
        if ShortcutConflictChecker.findDuplicateRule(
            keyCode: keyCode,
            modifiers: modifiers,
            in: existingRules,
            excludingID: excludingRuleID
        ) != nil {
            return "已存在相同的自定义快捷键规则"
        }
        if modifiers.isEmpty && !ShortcutKeyFormatter.isFunctionKey(keyCode) {
            return "提示：未包含修饰键可能会影响游戏内普通按键"
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(displayText)
                    .font(.system(.body, design: isRecording || keyCode == nil ? .default : .monospaced))
                    .foregroundStyle(isRecording ? Color.accentColor : (keyCode == nil ? Color.secondary : Color.primary))
                    .frame(minWidth: 160, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isRecording ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.12))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(isRecording ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: 1)
                    )

                Button(isRecording ? "取消" : "录制") {
                    if isRecording {
                        stopRecording()
                    } else {
                        startRecording()
                    }
                }
            }

            if let conflictWarning {
                Text(conflictWarning)
                    .font(.caption)
                    .foregroundStyle(conflictWarning.contains("无法保存") ? Color.red : Color.orange)
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private var displayText: String {
        if isRecording {
            return "请按下组合键（Esc 取消）"
        }
        guard let keyCode else {
            return "未录入"
        }
        return ShortcutKeyFormatter.displayString(keyCode: keyCode, modifiers: modifiers)
    }

    private func startRecording() {
        stopRecording()
        isRecording = true

        let token = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            let type = event.type
            let keyCode = event.keyCode
            let rawFlags = UInt64(event.modifierFlags.rawValue)
            let isRepeat = event.isARepeat
            let consumed = MainActor.assumeIsolated {
                handleEvent(type: type, keyCode: keyCode, rawFlags: rawFlags, isRepeat: isRepeat)
            }
            return consumed ? nil : event
        }
        monitorHandle.replace(token)
    }

    private func stopRecording() {
        monitorHandle.invalidate()
        isRecording = false
    }

    private func handleEvent(
        type: NSEvent.EventType,
        keyCode capturedKeyCode: UInt16,
        rawFlags: UInt64,
        isRepeat: Bool
    ) -> Bool {
        guard isRecording else {
            return false
        }
        switch type {
        case .flagsChanged:
            return true

        case .keyDown:
            if isRepeat {
                return true
            }
            let capturedModifiers = ModifierFlags(cgEventFlags: rawFlags)
            if capturedKeyCode == ShortcutKeyFormatter.escapeKeyCode && capturedModifiers.isEmpty {
                stopRecording()
                return true
            }
            guard !ShortcutKeyFormatter.isSupportedModifierKeyCode(capturedKeyCode) else {
                return true
            }
            keyCode = capturedKeyCode
            modifiers = capturedModifiers
            stopRecording()
            return true

        default:
            return false
        }
    }
}

private final class LocalEventMonitorHandle: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock<UncheckedAnyBox?>(initialState: nil)

    func replace(_ newToken: Any?) {
        let wrapped = newToken.map(UncheckedAnyBox.init)
        let oldBox = lock.withLock { storage -> UncheckedAnyBox? in
            let previous = storage
            storage = wrapped
            return previous
        }
        Self.removeMonitor(oldBox)
    }

    func invalidate() {
        replace(nil)
    }

    deinit {
        invalidate()
    }

    private static func removeMonitor(_ box: UncheckedAnyBox?) {
        guard let box else {
            return
        }
        if Thread.isMainThread {
            NSEvent.removeMonitor(box.value)
        } else {
            DispatchQueue.main.async {
                NSEvent.removeMonitor(box.value)
            }
        }
    }
}

private final class UncheckedAnyBox: @unchecked Sendable {
    let value: Any

    init(_ value: Any) {
        self.value = value
    }
}

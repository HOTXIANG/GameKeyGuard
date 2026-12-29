import Foundation

public enum ShortcutConflictChecker {
    public static func conflictsWithToggleKey(
        keyCode: UInt16,
        modifiers: ModifierFlags,
        toggleKey: SafeToggleKey
    ) -> Bool {
        switch toggleKey {
        case .modifierTap(let toggleKeyCode, _):
            return keyCode == toggleKeyCode
        case .keyCombo(let toggleKeyCode, let toggleModifiers):
            return keyCode == toggleKeyCode && modifiers == toggleModifiers
        }
    }

    public static func findConflictingRules(
        for toggleKey: SafeToggleKey,
        in rules: [CustomShortcutRule]
    ) -> [UUID] {
        rules.compactMap { rule in
            guard rule.enabled,
                  conflictsWithToggleKey(
                      keyCode: rule.keyCode,
                      modifiers: rule.modifiers,
                      toggleKey: toggleKey
                  ) else {
                return nil
            }
            return rule.id
        }
    }

    public static func findDuplicateRule(
        keyCode: UInt16,
        modifiers: ModifierFlags,
        in rules: [CustomShortcutRule],
        excludingID: UUID?
    ) -> UUID? {
        rules.first { rule in
            rule.id != excludingID && rule.keyCode == keyCode && rule.modifiers == modifiers
        }?.id
    }
}

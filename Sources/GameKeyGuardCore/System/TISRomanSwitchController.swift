import CoreFoundation
import Foundation

public final class CFPreferencesTISRomanSwitchBackend: TISRomanSwitchBackend {
    private static let key = "TISRomanSwitchState"
    private static let inputSourcesChangedNotification = Notification.Name(
        "AppleSelectedInputSourcesChangedNotification"
    )

    public init() {}

    public func readState() -> Int {
        guard let rawValue = CFPreferencesCopyValue(
            Self.key as CFString,
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        ) else {
            return 0
        }

        if CFGetTypeID(rawValue) == CFBooleanGetTypeID() {
            let boolValue = CFBooleanGetValue((rawValue as! CFBoolean))
            return boolValue ? 1 : 0
        }
        if let number = rawValue as? NSNumber {
            return number.intValue
        }
        if let string = rawValue as? String, let intValue = Int(string) {
            return intValue
        }
        return 0
    }

    public func writeState(_ value: Int) -> Bool {
        CFPreferencesSetValue(
            Self.key as CFString,
            NSNumber(value: value),
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        let synchronized = CFPreferencesSynchronize(
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        DistributedNotificationCenter.default().postNotificationName(
            Self.inputSourcesChangedNotification,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
        return synchronized
    }
}

public final class TISRomanSwitchController {
    private let backend: TISRomanSwitchBackend

    public init(backend: TISRomanSwitchBackend = CFPreferencesTISRomanSwitchBackend()) {
        self.backend = backend
    }

    public func readState() -> Int {
        backend.readState()
    }

    public func suspendIfEnabled() -> Int? {
        guard backend.readState() == 1 else {
            return nil
        }
        guard backend.writeState(0) else {
            return nil
        }
        return 1
    }

    public func restoreIfNeeded(savedState: Int?) {
        guard savedState == 1 else {
            return
        }
        _ = backend.writeState(1)
    }
}

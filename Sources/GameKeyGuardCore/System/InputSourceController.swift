import Carbon.HIToolbox
import Foundation

public final class CarbonInputSourceBackend: InputSourceBackend {
    public init() {}

    public func availableKeyboardInputSources() -> [InputSourceInfo] {
        guard let cfList = TISCreateInputSourceList(nil, false)?.takeRetainedValue() else {
            return []
        }
        let sources = (cfList as NSArray).compactMap { element -> TISInputSource? in
            CFGetTypeID(element as CFTypeRef) == TISInputSourceGetTypeID()
                ? (element as! TISInputSource)
                : nil
        }

        let keyboardCategory = kTISCategoryKeyboardInputSource as String
        return sources.compactMap { source in
            guard
                stringProperty(of: source, key: kTISPropertyInputSourceCategory) == keyboardCategory,
                boolProperty(of: source, key: kTISPropertyInputSourceIsSelectCapable),
                let id = stringProperty(of: source, key: kTISPropertyInputSourceID)
            else {
                return nil
            }
            let localizedName = stringProperty(of: source, key: kTISPropertyLocalizedName) ?? id
            let isASCIICapable = boolProperty(of: source, key: kTISPropertyInputSourceIsASCIICapable)
            return InputSourceInfo(
                id: id,
                localizedName: localizedName,
                isASCIICapable: isASCIICapable,
                isSelectCapable: true
            )
        }
    }

    public func currentInputSourceID() -> String? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
            return nil
        }
        return stringProperty(of: source, key: kTISPropertyInputSourceID)
    }

    public func selectInputSource(id: String) -> Bool {
        let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
        guard let cfList = TISCreateInputSourceList(filter, false)?.takeRetainedValue() else {
            return false
        }
        guard
            let first = (cfList as NSArray).firstObject,
            CFGetTypeID(first as CFTypeRef) == TISInputSourceGetTypeID()
        else {
            return false
        }
        let source = first as! TISInputSource
        return TISSelectInputSource(source) == noErr
    }

    private func stringProperty(of source: TISInputSource, key: CFString) -> String? {
        guard let pointer = TISGetInputSourceProperty(source, key) else {
            return nil
        }
        return Unmanaged<CFTypeRef>.fromOpaque(pointer).takeUnretainedValue() as? String
    }

    private func boolProperty(of source: TISInputSource, key: CFString) -> Bool {
        guard let pointer = TISGetInputSourceProperty(source, key) else {
            return false
        }
        let value = Unmanaged<CFTypeRef>.fromOpaque(pointer).takeUnretainedValue()
        if CFGetTypeID(value) == CFBooleanGetTypeID() {
            return CFBooleanGetValue((value as! CFBoolean))
        }
        return (value as? NSNumber)?.boolValue ?? false
    }
}

private final class UncheckedControllerBox: @unchecked Sendable {
    let value: InputSourceController

    init(_ value: InputSourceController) {
        self.value = value
    }
}

public final class InputSourceController {
    private static let defaultEnglishID = "com.apple.keylayout.ABC"

    private let backend: InputSourceBackend
    public private(set) var isSelfSwitching: Bool = false

    public init(backend: InputSourceBackend = CarbonInputSourceBackend()) {
        self.backend = backend
    }

    public func availableKeyboardInputSources() -> [InputSourceInfo] {
        backend.availableKeyboardInputSources()
    }

    public func currentInputSourceID() -> String? {
        backend.currentInputSourceID()
    }

    public func isASCIICapable(id: String) -> Bool {
        availableKeyboardInputSources().first(where: { $0.id == id })?.isASCIICapable ?? false
    }

    public func displayName(for id: String) -> String {
        availableKeyboardInputSources().first(where: { $0.id == id })?.localizedName ?? id
    }

    public func resolveEnglishInputSourceID(preferred: String?) -> String? {
        let sources = availableKeyboardInputSources()
        if let preferred, !preferred.isEmpty,
           sources.contains(where: { $0.id == preferred && $0.isSelectCapable }) {
            return preferred
        }
        if sources.contains(where: { $0.id == Self.defaultEnglishID && $0.isSelectCapable }) {
            return Self.defaultEnglishID
        }
        return sources.first(where: { $0.isASCIICapable && $0.isSelectCapable })?.id
    }

    public func resolveTypingInputSourceID(
        preGameID: String?,
        sessionID: String?,
        preferred: String?
    ) -> String? {
        let sources = availableKeyboardInputSources()

        if let preGameID,
           sources.contains(where: { $0.id == preGameID && $0.isSelectCapable && !$0.isASCIICapable }) {
            return preGameID
        }
        if let sessionID,
           sources.contains(where: { $0.id == sessionID && $0.isSelectCapable && !$0.isASCIICapable }) {
            return sessionID
        }
        if let preferred, !preferred.isEmpty,
           sources.contains(where: { $0.id == preferred && $0.isSelectCapable }) {
            return preferred
        }
        return sources.first(where: { !$0.isASCIICapable && $0.isSelectCapable })?.id
    }

    @discardableResult
    public func selectInputSource(
        id: String,
        retryCJKV: Bool = false,
        afterDelay: ((@escaping @Sendable () -> Void) -> Void)? = nil
    ) -> Bool {
        if backend.currentInputSourceID() == id {
            return true
        }

        let succeeded = performSelect(id: id)

        if retryCJKV, let afterDelay, backend.currentInputSourceID() != id {
            let box = UncheckedControllerBox(self)
            afterDelay {
                guard box.value.backend.currentInputSourceID() != id else {
                    return
                }
                _ = box.value.performSelect(id: id)
            }
        }

        return succeeded
    }

    public func consumeSelfSwitchSuppression() -> Bool {
        guard isSelfSwitching else {
            return false
        }
        isSelfSwitching = false
        return true
    }

    private func performSelect(id: String) -> Bool {
        isSelfSwitching = true
        let succeeded = backend.selectInputSource(id: id)
        if !succeeded {
            isSelfSwitching = false
        }
        return succeeded
    }
}

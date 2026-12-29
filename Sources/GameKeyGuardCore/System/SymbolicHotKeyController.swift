import Darwin
import Foundation

public final class CoreGraphicsSymbolicHotKeyBackend: SymbolicHotKeyBackend {
    private typealias IsEnabledFn = @convention(c) (Int32) -> Bool
    private typealias SetEnabledFn = @convention(c) (Int32, Bool) -> Int32
    private typealias GetValueFn = @convention(c) (
        Int32,
        UnsafeMutablePointer<UInt16>?,
        UnsafeMutablePointer<UInt16>?,
        UnsafeMutablePointer<UInt32>?
    ) -> Int32

    private static let frameworkPath = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"
    private static let unboundKeyCode: UInt16 = 0xFFFF

    private let handle: UnsafeMutableRawPointer?
    private let isEnabledFn: IsEnabledFn?
    private let setEnabledFn: SetEnabledFn?
    private let getValueFn: GetValueFn?

    public let isAvailable: Bool

    public init() {
        guard let handle = dlopen(Self.frameworkPath, RTLD_LAZY) else {
            self.handle = nil
            self.isEnabledFn = nil
            self.setEnabledFn = nil
            self.getValueFn = nil
            self.isAvailable = false
            return
        }

        let isEnabledSym = dlsym(handle, "CGSIsSymbolicHotKeyEnabled")
        let setEnabledSym = dlsym(handle, "CGSSetSymbolicHotKeyEnabled")
        let getValueSym = dlsym(handle, "CGSGetSymbolicHotKeyValue")

        guard let isEnabledSym, let setEnabledSym, let getValueSym else {
            dlclose(handle)
            self.handle = nil
            self.isEnabledFn = nil
            self.setEnabledFn = nil
            self.getValueFn = nil
            self.isAvailable = false
            return
        }

        self.handle = handle
        self.isEnabledFn = unsafeBitCast(isEnabledSym, to: IsEnabledFn.self)
        self.setEnabledFn = unsafeBitCast(setEnabledSym, to: SetEnabledFn.self)
        self.getValueFn = unsafeBitCast(getValueSym, to: GetValueFn.self)
        self.isAvailable = true
    }

    deinit {
        if let handle {
            dlclose(handle)
        }
    }

    public func isEnabled(_ id: Int) -> Bool {
        guard isAvailable, let isEnabledFn, let hotKeyID = Int32(exactly: id) else {
            return false
        }
        return isEnabledFn(hotKeyID)
    }

    public func setEnabled(_ id: Int, _ enabled: Bool) -> Bool {
        guard isAvailable, let setEnabledFn, let hotKeyID = Int32(exactly: id) else {
            return false
        }
        return setEnabledFn(hotKeyID, enabled) == 0
    }

    public func getValue(_ id: Int) -> (keyCode: UInt16, modifiers: UInt32)? {
        guard isAvailable, let getValueFn, let hotKeyID = Int32(exactly: id) else {
            return nil
        }
        var keyEquivalent: UInt16 = 0
        var virtualKeyCode: UInt16 = Self.unboundKeyCode
        var modifiers: UInt32 = 0
        guard getValueFn(hotKeyID, &keyEquivalent, &virtualKeyCode, &modifiers) == 0 else {
            return nil
        }
        guard virtualKeyCode != Self.unboundKeyCode else {
            return nil
        }
        return (keyCode: virtualKeyCode, modifiers: modifiers)
    }
}

public final class SymbolicHotKeyController {
    public static let inputSourceIDs = [60, 61]
    public static let missionControlAndSpaceIDs = [
        32, 33, 34, 36, 79, 81, 118, 119, 120, 121, 122, 123, 124, 125, 126, 127
    ]
    public static let spotlightIDs = [64, 65]
    public static let allCommonPresetIDs: [Int] = Array(
        Set(inputSourceIDs)
            .union(missionControlAndSpaceIDs)
            .union(spotlightIDs)
    ).sorted()

    private static let dynamicScanRange = 0..<256

    private let backend: SymbolicHotKeyBackend
    private var runtimeDegraded = false

    public private(set) var currentlyDisabledIDs: [Int] = []

    public var isDegraded: Bool {
        !backend.isAvailable || runtimeDegraded
    }

    public init(backend: SymbolicHotKeyBackend = CoreGraphicsSymbolicHotKeyBackend()) {
        self.backend = backend
    }

    public func computeTargetIDs(presets: PresetRules, customRules: [CustomShortcutRule]) -> [Int] {
        var targets = Set<Int>()
        if presets.protectInputSourceSwitch {
            targets.formUnion(Self.inputSourceIDs)
        }
        if presets.protectMissionControlAndSpaces {
            targets.formUnion(Self.missionControlAndSpaceIDs)
        }
        if presets.protectSpotlight {
            targets.formUnion(Self.spotlightIDs)
        }

        let passThroughRules = customRules.filter { $0.enabled && $0.mode == .passThroughKey }
        if !passThroughRules.isEmpty && backend.isAvailable {
            let candidateIDs = Set(Self.allCommonPresetIDs).union(Self.dynamicScanRange)
            for id in candidateIDs {
                guard let value = backend.getValue(id) else {
                    continue
                }
                let normalizedModifiers = ModifierFlags(cgEventFlags: UInt64(value.modifiers))
                if passThroughRules.contains(where: {
                    $0.keyCode == value.keyCode && $0.modifiers == normalizedModifiers
                }) {
                    targets.insert(id)
                }
            }
        }

        return targets.sorted()
    }

    public func filterCurrentlyEnabled(ids: [Int]) -> [Int] {
        guard backend.isAvailable else {
            return []
        }
        return Array(Set(ids)).sorted().filter { backend.isEnabled($0) }
    }

    public func suspend(ids: [Int]) -> [Int] {
        guard backend.isAvailable else {
            return currentlyDisabledIDs
        }

        var tracked = Set(currentlyDisabledIDs)
        for id in Array(Set(ids)).sorted() where !tracked.contains(id) {
            guard backend.isEnabled(id) else {
                continue
            }
            if backend.setEnabled(id, false) {
                tracked.insert(id)
            } else {
                runtimeDegraded = true
            }
        }

        currentlyDisabledIDs = tracked.sorted()
        return currentlyDisabledIDs
    }

    public func restore(ids: [Int]) {
        guard backend.isAvailable else {
            return
        }

        var tracked = Set(currentlyDisabledIDs)
        for id in Array(Set(ids)).sorted() {
            if backend.setEnabled(id, true) {
                tracked.remove(id)
            } else {
                runtimeDegraded = true
            }
        }
        currentlyDisabledIDs = tracked.sorted()
    }

    public func forceEnableCommonHotKeys() {
        guard backend.isAvailable else {
            return
        }

        var tracked = Set(currentlyDisabledIDs)
        for id in Self.allCommonPresetIDs {
            if backend.setEnabled(id, true) {
                tracked.remove(id)
            }
        }
        currentlyDisabledIDs = tracked.sorted()
    }
}

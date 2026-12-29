import ApplicationServices
import CoreGraphics
import Foundation
import GameKeyGuardCore
import os

public final class CGEventTapManager: @unchecked Sendable {
    public var onToggleMode: (@Sendable () -> Void)? {
        get { sharedState.lock.withLock { $0.onToggleMode } }
        set { sharedState.lock.withLock { $0.onToggleMode = newValue } }
    }

    public var onRuleTriggered: (@Sendable (String) -> Void)? {
        get { sharedState.lock.withLock { $0.onRuleTriggered } }
        set { sharedState.lock.withLock { $0.onRuleTriggered = newValue } }
    }

    public var onTapCreationFailed: (@Sendable () -> Void)? {
        get { sharedState.lock.withLock { $0.onTapCreationFailed } }
        set { sharedState.lock.withLock { $0.onTapCreationFailed = newValue } }
    }

    private let sharedState: SharedState
    private let lifecycleLock = NSLock()
    private var tapThread: Thread?
    private var exitSemaphore: DispatchSemaphore?

    public init(
        initialSnapshot: EventDecisionSnapshot = EventDecisionSnapshot(
            appState: .idle,
            presets: PresetRules(),
            customRules: [],
            safeToggleKey: .defaultRightCommand,
            isSymbolicHotKeysDegraded: false
        )
    ) {
        self.sharedState = SharedState(initialSnapshot: initialSnapshot)
    }

    deinit {
        stop()
    }

    public func start() -> Bool {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }

        let alreadyRunning = sharedState.lock.withLock { $0.isRunning }
        if alreadyRunning {
            return true
        }

        let readySemaphore = DispatchSemaphore(value: 0)
        let doneSemaphore = DispatchSemaphore(value: 0)
        let startResult = StartResultBox()
        let state = sharedState

        let thread = Thread {
            Self.runTapLoop(
                sharedState: state,
                readySemaphore: readySemaphore,
                doneSemaphore: doneSemaphore,
                startResult: startResult
            )
        }
        thread.name = "com.hotxiang.GameKeyGuard.EventTap"
        thread.qualityOfService = .userInteractive
        self.tapThread = thread
        self.exitSemaphore = doneSemaphore
        thread.start()

        readySemaphore.wait()

        if !startResult.started {
            doneSemaphore.wait()
            self.tapThread = nil
            self.exitSemaphore = nil
            return false
        }
        return true
    }

    public func stop() {
        lifecycleLock.lock()
        let semaphore = exitSemaphore
        let runLoop = sharedState.lock.withLockUnchecked { data -> CFRunLoop? in
            data.mode = .disabled
            data.engine.resetTransientState()
            return data.runLoop
        }
        self.tapThread = nil
        self.exitSemaphore = nil
        lifecycleLock.unlock()

        if let runLoop {
            CFRunLoopStop(runLoop)
        }
        if let semaphore, Thread.current.name != "com.hotxiang.GameKeyGuard.EventTap" {
            semaphore.wait()
        }
    }

    public func updateSnapshot(_ snapshot: EventDecisionSnapshot) {
        sharedState.lock.withLock { data in
            if data.snapshot.appState != snapshot.appState {
                data.engine.resetTransientState()
            }
            data.snapshot = snapshot
        }
    }

    public func setMode(_ mode: EventTapMode) {
        let tap = sharedState.lock.withLockUnchecked { data -> CFMachPort? in
            if data.mode != mode {
                data.engine.resetTransientState()
            }
            data.mode = mode
            return data.tap
        }

        if let tap {
            CGEvent.tapEnable(tap: tap, enable: mode != .disabled)
        }
    }

    // MARK: - Event Tap Thread & Callback

    private static let eventMask: CGEventMask = {
        let types: [CGEventType] = [
            .keyDown,
            .keyUp,
            .flagsChanged,
            .leftMouseDown,
            .leftMouseUp,
            .leftMouseDragged,
            .rightMouseDown,
            .otherMouseDown,
        ]
        return types.reduce(CGEventMask(0)) { mask, type in
            mask | (CGEventMask(1) << type.rawValue)
        }
    }()

    private static func runTapLoop(
        sharedState: SharedState,
        readySemaphore: DispatchSemaphore,
        doneSemaphore: DispatchSemaphore,
        startResult: StartResultBox
    ) {
        let retainedUserInfo = Unmanaged.passRetained(sharedState)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: eventTapCallback,
            userInfo: retainedUserInfo.toOpaque()
        ) else {
            retainedUserInfo.release()
            let failureCallback = sharedState.lock.withLock { data -> (@Sendable () -> Void)? in
                data.isRunning = false
                data.tap = nil
                data.runLoop = nil
                return data.onTapCreationFailed
            }
            startResult.started = false
            readySemaphore.signal()
            doneSemaphore.signal()
            if let failureCallback {
                DispatchQueue.main.async {
                    failureCallback()
                }
            }
            return
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0),
              let runLoop = CFRunLoopGetCurrent() else {
            CFMachPortInvalidate(tap)
            retainedUserInfo.release()
            let failureCallback = sharedState.lock.withLock { data -> (@Sendable () -> Void)? in
                data.isRunning = false
                data.tap = nil
                data.runLoop = nil
                return data.onTapCreationFailed
            }
            startResult.started = false
            readySemaphore.signal()
            doneSemaphore.signal()
            if let failureCallback {
                DispatchQueue.main.async {
                    failureCallback()
                }
            }
            return
        }

        CFRunLoopAddSource(runLoop, source, .commonModes)

        let initialMode = sharedState.lock.withLockUnchecked { data -> EventTapMode in
            data.tap = tap
            data.runLoop = runLoop
            data.isRunning = true
            return data.mode
        }
        CGEvent.tapEnable(tap: tap, enable: initialMode != .disabled)

        startResult.started = true
        readySemaphore.signal()

        CFRunLoopRun()

        CGEvent.tapEnable(tap: tap, enable: false)
        CFRunLoopRemoveSource(runLoop, source, .commonModes)
        CFMachPortInvalidate(tap)

        sharedState.lock.withLock { data in
            data.tap = nil
            data.runLoop = nil
            data.isRunning = false
            data.engine.resetTransientState()
        }

        retainedUserInfo.release()
        doneSemaphore.signal()
    }

    private static let eventTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else {
            return Unmanaged.passUnretained(event)
        }
        let sharedState = Unmanaged<SharedState>.fromOpaque(userInfo).takeUnretainedValue()
        return sharedState.handleEvent(type: type, event: event)
    }
}

private final class StartResultBox: @unchecked Sendable {
    var started = false
}

private final class SharedState: @unchecked Sendable {
    struct LockedData: @unchecked Sendable {
        var snapshot: EventDecisionSnapshot
        var engine = EventDecisionEngine()
        var mode: EventTapMode = .disabled
        var tap: CFMachPort?
        var runLoop: CFRunLoop?
        var isRunning = false
        var onToggleMode: (@Sendable () -> Void)?
        var onRuleTriggered: (@Sendable (String) -> Void)?
        var onTapCreationFailed: (@Sendable () -> Void)?
    }

    let lock: OSAllocatedUnfairLock<LockedData>

    init(initialSnapshot: EventDecisionSnapshot) {
        self.lock = OSAllocatedUnfairLock(initialState: LockedData(snapshot: initialSnapshot))
    }

    func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let tapToReenable = lock.withLockUnchecked { data -> CFMachPort? in
                data.engine.resetTransientState()
                guard data.mode != .disabled else {
                    return nil
                }
                return data.tap
            }
            if let tapToReenable {
                CGEvent.tapEnable(tap: tapToReenable, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        let rawFlags = event.flags.rawValue
        let kind: InputEventKind
        let isLeftMouseEvent: Bool
        let isNonLeftMouseEvent: Bool

        switch type {
        case .keyDown:
            let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            let modifiers = ModifierFlags(cgEventFlags: rawFlags)
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            kind = .keyDown(keyCode: keyCode, modifiers: modifiers, isRepeat: isRepeat)
            isLeftMouseEvent = false
            isNonLeftMouseEvent = false

        case .keyUp:
            let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            let modifiers = ModifierFlags(cgEventFlags: rawFlags)
            kind = .keyUp(keyCode: keyCode, modifiers: modifiers)
            isLeftMouseEvent = false
            isNonLeftMouseEvent = false

        case .flagsChanged:
            let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            let modifiers = ModifierFlags(cgEventFlags: rawFlags)
            kind = .flagsChanged(keyCode: keyCode, rawFlags: rawFlags, modifiers: modifiers)
            isLeftMouseEvent = false
            isNonLeftMouseEvent = false

        case .leftMouseDown:
            kind = .mouseButtonDown
            isLeftMouseEvent = true
            isNonLeftMouseEvent = false

        case .leftMouseUp:
            kind = .mouseButtonUp
            isLeftMouseEvent = true
            isNonLeftMouseEvent = false

        case .leftMouseDragged:
            kind = .mouseDragged
            isLeftMouseEvent = true
            isNonLeftMouseEvent = false

        case .rightMouseDown, .otherMouseDown:
            // Forward non-left clicks so pending modifier taps cancel,
            // but never apply stripControlOnLeftClick to non-left buttons.
            kind = .mouseButtonDown
            isLeftMouseEvent = false
            isNonLeftMouseEvent = true

        default:
            return Unmanaged.passUnretained(event)
        }

        let timestampNs = event.timestamp != 0 ? event.timestamp : DispatchTime.now().uptimeNanoseconds
        let timestampMs = Int64(truncatingIfNeeded: timestampNs / 1_000_000)
        let rawEvent = RawInputEvent(kind: kind, rawFlags: rawFlags, timestampMs: timestampMs)

        let outcome = lock.withLock { data -> (
            action: EventAction,
            ruleName: String?,
            onToggleMode: (@Sendable () -> Void)?,
            onRuleTriggered: (@Sendable (String) -> Void)?
        )? in
            guard data.mode != .disabled else {
                return nil
            }

            var effectiveSnapshot = data.snapshot
            if data.mode == .typingToggleOnly {
                effectiveSnapshot.appState = .typingInGame
            }

            let decision = data.engine.decide(rawEvent, snapshot: effectiveSnapshot)
            let toggleCB: (@Sendable () -> Void)?
            if case .triggerToggleMode = decision.action {
                toggleCB = data.onToggleMode
            } else {
                toggleCB = nil
            }
            return (
                action: decision.action,
                ruleName: decision.matchedRuleName,
                onToggleMode: toggleCB,
                onRuleTriggered: data.onRuleTriggered
            )
        }

        guard let outcome else {
            return Unmanaged.passUnretained(event)
        }

        switch outcome.action {
        case .passThrough:
            return Unmanaged.passUnretained(event)

        case .modifyFlags(let newFlags):
            if isNonLeftMouseEvent {
                return Unmanaged.passUnretained(event)
            }
            if isLeftMouseEvent || type == .keyDown || type == .keyUp {
                event.flags = CGEventFlags(rawValue: newFlags)
                if let ruleName = outcome.ruleName, let onRuleTriggered = outcome.onRuleTriggered {
                    DispatchQueue.main.async {
                        onRuleTriggered(ruleName)
                    }
                }
            }
            return Unmanaged.passUnretained(event)

        case .swallow:
            if isNonLeftMouseEvent {
                return Unmanaged.passUnretained(event)
            }
            if let ruleName = outcome.ruleName, let onRuleTriggered = outcome.onRuleTriggered {
                DispatchQueue.main.async {
                    onRuleTriggered(ruleName)
                }
            }
            return nil

        case .triggerToggleMode(let passThroughEvent):
            let toggleCB = outcome.onToggleMode
            let ruleName = outcome.ruleName
            let ruleCB = outcome.onRuleTriggered
            if toggleCB != nil || (ruleName != nil && ruleCB != nil) {
                DispatchQueue.main.async {
                    toggleCB?()
                    if let ruleName {
                        ruleCB?(ruleName)
                    }
                }
            }
            return passThroughEvent ? Unmanaged.passUnretained(event) : nil
        }
    }
}

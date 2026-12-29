import Foundation

public enum EventTapMode: Sendable, Equatable {
    case disabled
    case gamingFull
    case typingToggleOnly
}

public struct HUDMessage: Sendable, Equatable {
    public var title: String
    public var subtitle: String
    public var isTypingMode: Bool

    public init(title: String, subtitle: String, isTypingMode: Bool) {
        self.title = title
        self.subtitle = subtitle
        self.isTypingMode = isTypingMode
    }
}

public struct StateContext: Sendable, Equatable {
    public var config: AppConfig
    public var isAccessibilityTrusted: Bool
    public var currentInputSourceID: String?
    public var currentInputSourceIsASCIICapable: Bool
    public var englishInputSourceID: String?
    public var englishDisplayName: String?
    public var typingInputSourceID: String?
    public var typingDisplayName: String?
    public var nowMs: Int64

    public init(
        config: AppConfig,
        isAccessibilityTrusted: Bool,
        currentInputSourceID: String?,
        currentInputSourceIsASCIICapable: Bool,
        englishInputSourceID: String?,
        englishDisplayName: String?,
        typingInputSourceID: String?,
        typingDisplayName: String?,
        nowMs: Int64
    ) {
        self.config = config
        self.isAccessibilityTrusted = isAccessibilityTrusted
        self.currentInputSourceID = currentInputSourceID
        self.currentInputSourceIsASCIICapable = currentInputSourceIsASCIICapable
        self.englishInputSourceID = englishInputSourceID
        self.englishDisplayName = englishDisplayName
        self.typingInputSourceID = typingInputSourceID
        self.typingDisplayName = typingDisplayName
        self.nowMs = nowMs
    }
}

public enum StateEvent: Sendable, Equatable {
    case foregroundAppChanged(ProcessDescriptor, isSelf: Bool, isSelfSettingsWindow: Bool)
    case safeTogglePressed
    case inputSourceChangedExternally(String, isASCIICapable: Bool)
    case systemWillSleepOrLock
    case systemDidWake(currentForeground: ProcessDescriptor?)
    case masterSwitchChanged(Bool)
    case accessibilityTrustChanged(Bool)
    case configUpdated(AppConfig)
    case manualRestoreTracked
    case appWillTerminate
}

public enum StateSideEffect: Sendable, Equatable {
    case suspendSystemProtections(
        presets: PresetRules,
        customRules: [CustomShortcutRule],
        savedInputSourceID: String?
    )
    case restoreTrackedSystemProtections(restoreInputSourceID: String?)
    case switchInputSource(String)
    case setDriftGuardEnabled(Bool)
    case setEventTapMode(EventTapMode)
    case showHUD(HUDMessage)
    case logDiagnostic(category: String, message: String)
}

public struct StateMachine: Sendable {
    private static let driftGuardCooldownMs: Int64 = 300

    public private(set) var state: AppState
    public private(set) var activeGame: ProcessDescriptor?
    public private(set) var preGameInputSourceID: String?
    public private(set) var sessionTypingInputSourceID: String?

    private var lastDriftCorrectionMs: Int64?

    public init(initialState: AppState = .idle) {
        self.state = initialState
    }

    public mutating func handle(_ event: StateEvent, context: StateContext) -> [StateSideEffect] {
        switch event {
        case let .foregroundAppChanged(process, isSelf, isSelfSettingsWindow):
            return handleForegroundAppChanged(
                process,
                isSelf: isSelf,
                isSelfSettingsWindow: isSelfSettingsWindow,
                context: context
            )

        case .safeTogglePressed:
            return handleSafeTogglePressed(context: context)

        case let .inputSourceChangedExternally(newSourceID, _):
            return handleInputSourceChangedExternally(newSourceID, context: context)

        case .systemWillSleepOrLock:
            guard state == .gamingActive || state == .typingInGame else {
                return []
            }
            return exitToTargetState(.idle, reason: "System will sleep or lock", context: context)

        case let .systemDidWake(currentForeground):
            if shouldBePaused(config: context.config, isTrusted: context.isAccessibilityTrusted) {
                return state == .paused
                    ? []
                    : exitToTargetState(.paused, reason: "System woke while paused or untrusted", context: context)
            }
            if let foreground = currentForeground {
                return handleForegroundAppChanged(
                    foreground,
                    isSelf: false,
                    isSelfSettingsWindow: false,
                    context: context
                )
            }
            if state == .gamingActive || state == .typingInGame {
                return exitToTargetState(.idle, reason: "System woke with no foreground game", context: context)
            }
            if state == .paused {
                state = .idle
                return [.logDiagnostic(category: "state", message: "System woke; paused -> idle")]
            }
            return []

        case let .masterSwitchChanged(enabled):
            return handleMasterSwitchChanged(enabled, context: context)

        case let .accessibilityTrustChanged(trusted):
            return handleAccessibilityTrustChanged(trusted, context: context)

        case let .configUpdated(newConfig):
            return handleConfigUpdated(newConfig, context: context)

        case .manualRestoreTracked:
            let target: AppState = shouldBePaused(config: context.config, isTrusted: context.isAccessibilityTrusted)
                ? .paused
                : .idle
            return emitRestoreAndReset(
                targetState: target,
                reason: "Manual restore of tracked system protections"
            )

        case .appWillTerminate:
            return emitRestoreAndReset(
                targetState: .idle,
                reason: "App will terminate; restoring tracked system protections"
            )
        }
    }

    // MARK: - Event Handlers

    private mutating func handleForegroundAppChanged(
        _ process: ProcessDescriptor,
        isSelf: Bool,
        isSelfSettingsWindow: Bool,
        context: StateContext
    ) -> [StateSideEffect] {
        if isSelf {
            guard isSelfSettingsWindow else {
                return []
            }
            if state == .gamingActive || state == .typingInGame {
                return exitToTargetState(
                    .idle,
                    reason: "Settings window activated; leaving game mode",
                    context: context
                )
            }
            return []
        }

        if shouldBePaused(config: context.config, isTrusted: context.isAccessibilityTrusted) {
            if state != .paused {
                return exitToTargetState(.paused, reason: "Protection paused or Accessibility untrusted", context: context)
            }
            return []
        }

        let classification = GameProcessClassifier.classify(process, config: context.config)

        if classification.isGame {
            switch state {
            case .idle, .paused:
                return enterGamingActive(
                    game: process,
                    reason: classification.reason,
                    isGameToGameSwitch: false,
                    context: context
                )

            case .gamingActive:
                if activeGame?.pid == process.pid {
                    return []
                }
                return enterGamingActive(
                    game: process,
                    reason: classification.reason,
                    isGameToGameSwitch: true,
                    context: context
                )

            case .typingInGame:
                if activeGame?.pid == process.pid {
                    return []
                }
                rememberSessionTypingSourceIfNonASCII(context)
                return enterGamingActive(
                    game: process,
                    reason: classification.reason,
                    isGameToGameSwitch: true,
                    context: context
                )
            }
        }

        switch state {
        case .gamingActive, .typingInGame:
            return exitToTargetState(
                .idle,
                reason: "Foreground changed to non-game: \(process.localizedName)",
                context: context
            )
        case .paused:
            state = .idle
            return [.logDiagnostic(category: "state", message: "Transitioned paused -> idle")]
        case .idle:
            return []
        }
    }

    private mutating func handleSafeTogglePressed(context: StateContext) -> [StateSideEffect] {
        switch state {
        case .idle, .paused:
            return []

        case .gamingActive:
            state = .typingInGame
            lastDriftCorrectionMs = nil

            var effects: [StateSideEffect] = [
                .setDriftGuardEnabled(false),
                .restoreTrackedSystemProtections(restoreInputSourceID: nil),
            ]

            let typingTarget = sessionTypingInputSourceID
                ?? context.typingInputSourceID
                ?? context.config.preferredTypingInputSourceID

            if context.config.autoSwitchInputSource, let typingTarget {
                effects.append(.switchInputSource(typingTarget))
            }

            effects.append(.setEventTapMode(.typingToggleOnly))

            if context.config.showHUD {
                effects.append(.showHUD(makeTypingHUD(context: context, typingTargetID: typingTarget)))
            }

            effects.append(.logDiagnostic(category: "state", message: "Toggled gamingActive -> typingInGame"))
            return effects

        case .typingInGame:
            rememberSessionTypingSourceIfNonASCII(context)
            state = .gamingActive
            lastDriftCorrectionMs = nil

            var effects: [StateSideEffect] = [
                .suspendSystemProtections(
                    presets: context.config.presets,
                    customRules: context.config.customRules,
                    savedInputSourceID: preGameInputSourceID
                ),
            ]

            if context.config.autoSwitchInputSource, let englishID = context.englishInputSourceID {
                effects.append(.switchInputSource(englishID))
            }

            effects.append(.setDriftGuardEnabled(isDriftGuardWanted(config: context.config)))
            effects.append(.setEventTapMode(.gamingFull))

            if context.config.showHUD {
                effects.append(.showHUD(makeGamingHUD(context: context)))
            }

            effects.append(.logDiagnostic(category: "state", message: "Toggled typingInGame -> gamingActive"))
            return effects
        }
    }

    private mutating func handleInputSourceChangedExternally(
        _ newSourceID: String,
        context: StateContext
    ) -> [StateSideEffect] {
        guard state == .gamingActive,
              isDriftGuardWanted(config: context.config),
              let englishID = context.englishInputSourceID,
              newSourceID != englishID else {
            return []
        }

        if let lastMs = lastDriftCorrectionMs,
           context.nowMs >= lastMs,
           context.nowMs - lastMs < Self.driftGuardCooldownMs {
            return []
        }

        lastDriftCorrectionMs = context.nowMs
        return [
            .switchInputSource(englishID),
            .logDiagnostic(
                category: "inputSource",
                message: "Drift guard reverted input source \(newSourceID) -> \(englishID)"
            ),
        ]
    }

    private mutating func handleMasterSwitchChanged(
        _ enabled: Bool,
        context: StateContext
    ) -> [StateSideEffect] {
        if !enabled {
            if state == .paused {
                return []
            }
            if state == .gamingActive || state == .typingInGame {
                return exitToTargetState(.paused, reason: "Master switch disabled", context: context)
            }
            state = .paused
            return [.logDiagnostic(category: "state", message: "Master switch disabled; idle -> paused")]
        }

        guard context.isAccessibilityTrusted else {
            if state != .paused {
                return exitToTargetState(.paused, reason: "Master enabled but Accessibility untrusted", context: context)
            }
            return [.logDiagnostic(category: "state", message: "Master enabled but Accessibility permission missing")]
        }

        if state == .paused {
            state = .idle
            return [.logDiagnostic(category: "state", message: "Master switch enabled; paused -> idle")]
        }
        return []
    }

    private mutating func handleAccessibilityTrustChanged(
        _ trusted: Bool,
        context: StateContext
    ) -> [StateSideEffect] {
        if !trusted {
            if state == .paused {
                return []
            }
            if state == .gamingActive || state == .typingInGame {
                return exitToTargetState(.paused, reason: "Accessibility permission revoked", context: context)
            }
            state = .paused
            return [.logDiagnostic(category: "state", message: "Accessibility revoked; idle -> paused")]
        }

        if state == .paused, context.config.masterEnabled {
            state = .idle
            return [.logDiagnostic(category: "state", message: "Accessibility granted; paused -> idle")]
        }
        return []
    }

    private mutating func handleConfigUpdated(
        _ newConfig: AppConfig,
        context: StateContext
    ) -> [StateSideEffect] {
        if shouldBePaused(config: newConfig, isTrusted: context.isAccessibilityTrusted) {
            if state != .paused {
                return exitToTargetState(.paused, reason: "Config update paused protection", context: context)
            }
            return []
        }

        switch state {
        case .paused:
            state = .idle
            return [.logDiagnostic(category: "state", message: "Config update resumed paused -> idle")]

        case .idle:
            return []

        case .gamingActive:
            if let currentGame = activeGame,
               !GameProcessClassifier.classify(currentGame, config: newConfig).isGame {
                return exitToTargetState(
                    .idle,
                    reason: "Active game no longer matches updated rules: \(currentGame.localizedName)",
                    context: context
                )
            }
            if newConfig.autoSwitchInputSource, preGameInputSourceID == nil {
                preGameInputSourceID = context.currentInputSourceID
            }
            return [
                .setDriftGuardEnabled(isDriftGuardWanted(config: newConfig)),
                .logDiagnostic(category: "state", message: "Config updated while gamingActive"),
            ]

        case .typingInGame:
            if let currentGame = activeGame,
               !GameProcessClassifier.classify(currentGame, config: newConfig).isGame {
                return exitToTargetState(
                    .idle,
                    reason: "Active game no longer matches updated rules: \(currentGame.localizedName)",
                    context: context
                )
            }
            return []
        }
    }

    // MARK: - Transition Helpers

    private mutating func enterGamingActive(
        game: ProcessDescriptor,
        reason: MatchReason,
        isGameToGameSwitch: Bool,
        context: StateContext
    ) -> [StateSideEffect] {
        if !isGameToGameSwitch {
            preGameInputSourceID = context.config.autoSwitchInputSource ? context.currentInputSourceID : nil
            sessionTypingInputSourceID = nil
        }

        state = .gamingActive
        activeGame = game
        lastDriftCorrectionMs = nil

        var effects: [StateSideEffect] = [
            .suspendSystemProtections(
                presets: context.config.presets,
                customRules: context.config.customRules,
                savedInputSourceID: context.config.autoSwitchInputSource ? preGameInputSourceID : nil
            ),
        ]

        if context.config.autoSwitchInputSource, let englishID = context.englishInputSourceID {
            effects.append(.switchInputSource(englishID))
        }

        effects.append(.setDriftGuardEnabled(isDriftGuardWanted(config: context.config)))
        effects.append(.setEventTapMode(.gamingFull))

        if context.config.showHUD {
            effects.append(.showHUD(makeGamingHUD(context: context)))
        }

        effects.append(
            .logDiagnostic(
                category: "state",
                message: "Entered gamingActive for \(game.localizedName) (\(reason))"
            )
        )
        return effects
    }

    private mutating func exitToTargetState(
        _ target: AppState,
        reason: String,
        context _: StateContext
    ) -> [StateSideEffect] {
        emitRestoreAndReset(targetState: target, reason: reason)
    }

    private mutating func emitRestoreAndReset(
        targetState: AppState,
        reason: String
    ) -> [StateSideEffect] {
        let restoreID = preGameInputSourceID
        state = targetState
        activeGame = nil
        preGameInputSourceID = nil
        sessionTypingInputSourceID = nil
        lastDriftCorrectionMs = nil

        return [
            .setEventTapMode(.disabled),
            .setDriftGuardEnabled(false),
            .restoreTrackedSystemProtections(restoreInputSourceID: restoreID),
            .logDiagnostic(category: "state", message: reason),
        ]
    }

    private mutating func rememberSessionTypingSourceIfNonASCII(_ context: StateContext) {
        if !context.currentInputSourceIsASCIICapable,
           let currentID = context.currentInputSourceID {
            sessionTypingInputSourceID = currentID
        }
    }

    private func shouldBePaused(config: AppConfig, isTrusted: Bool) -> Bool {
        !config.masterEnabled || !isTrusted
    }

    private func isDriftGuardWanted(config: AppConfig) -> Bool {
        config.autoSwitchInputSource && config.presets.protectInputSourceSwitch
    }

    private func makeGamingHUD(context: StateContext) -> HUDMessage {
        if context.config.autoSwitchInputSource {
            let name = context.englishDisplayName ?? context.englishInputSourceID ?? "英文"
            return HUDMessage(title: "游戏态 · \(name)", subtitle: "防护已开启", isTypingMode: false)
        }
        return HUDMessage(title: "游戏态", subtitle: "防护已开启", isTypingMode: false)
    }

    private func makeTypingHUD(context: StateContext, typingTargetID: String?) -> HUDMessage {
        if context.config.autoSwitchInputSource {
            let name = context.typingDisplayName ?? typingTargetID ?? "拼音"
            return HUDMessage(title: "打字态 · \(name)", subtitle: "快捷键已恢复", isTypingMode: true)
        }
        return HUDMessage(title: "打字态", subtitle: "快捷键已恢复", isTypingMode: true)
    }
}

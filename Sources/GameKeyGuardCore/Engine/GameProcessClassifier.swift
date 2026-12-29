import Foundation

public struct ProcessDescriptor: Sendable, Equatable {
    public var pid: Int32
    public var bundleIdentifier: String?
    public var localizedName: String
    public var executablePath: String?
    public var bundlePath: String?
    public var categoryType: String?
    public var arguments: [String]
    public var windowTitle: String?

    public init(
        pid: Int32,
        bundleIdentifier: String? = nil,
        localizedName: String,
        executablePath: String? = nil,
        bundlePath: String? = nil,
        categoryType: String? = nil,
        arguments: [String] = [],
        windowTitle: String? = nil
    ) {
        self.pid = pid
        self.bundleIdentifier = bundleIdentifier
        self.localizedName = localizedName
        self.executablePath = executablePath
        self.bundlePath = bundlePath
        self.categoryType = categoryType
        self.arguments = arguments
        self.windowTitle = windowTitle
    }
}

public enum MatchReason: Sendable, Equatable {
    case denylisted(String)
    case allowlisted(String)
    case gameCategory
    case knownGamePath
    case minecraftJava
    case knownBundleID
    case excludedLauncher
    case notMatched
}

public struct ClassificationResult: Sendable, Equatable {
    public var isGame: Bool
    public var reason: MatchReason

    public init(isGame: Bool, reason: MatchReason) {
        self.isGame = isGame
        self.reason = reason
    }
}

public enum GameProcessClassifier {
    private static let genericHostNames: Set<String> = [
        "java",
        "wine",
        "wine64",
        "wine64-preloader",
        "python",
        "python3",
        "mono",
        "electron",
    ]

    private static let minecraftArgumentTokens: [String] = [
        "net.minecraft",
        "org.lwjgl",
        "net.fabricmc",
        "cpw.mods.bootstraplauncher",
        "net.neoforged",
        "org.quiltmc",
    ]

    private static let minecraftRuntimePathMarkers: [String] = [
        "/minecraft/runtime/",
        "/.minecraft/runtime/",
        "/java-runtime-",
    ]

    private static let excludedLauncherBundleIDs: Set<String> = [
        "com.valvesoftware.steam",
        "com.valvesoftware.steam.helper",
        "com.epicgames.epicgameslauncher",
        "org.prismlauncher.prismlauncher",
        "org.multimc.multimc5",
        "com.mojang.minecraftlauncher",
        "com.lunarclient.launcher",
        "com.modrinth.theseus",
        "org.hmcl.launcher",
        "com.codeweavers.crossover",
        "com.gog.galaxy",
        "com.ea.mac.origin",
        "com.ea.app",
        "net.battle.app",
        "com.riotgames.riotgames.riotclient",
    ]

    private static let excludedLauncherExactNames: Set<String> = [
        "steam",
        "steam_osx",
        "steamwebhelper",
        "epic games launcher",
        "epicgameslauncher",
        "prism launcher",
        "prismlauncher",
        "multimc",
        "minecraft launcher",
        "modrinth app",
        "crossover",
        "gog galaxy",
        "riot client",
    ]

    private static let knownGameBundleIDs: Set<String> = [
        "com.apple.chess",
        "com.aspyr.civ6",
        "com.blizzard.diablo3",
        "com.blizzard.hearthstone",
        "com.blizzard.starcraft2",
        "com.blizzard.worldofwarcraft",
        "com.capcom.re4",
        "com.capcom.re8",
        "com.cdprojektred.cyberpunk2077",
        "com.chucklefish.stardewvalley",
        "com.concerndape.stardewvalley",
        "com.epicgames.fortnite",
        "com.factorio.factorio",
        "com.feralinteractive.gridlegends",
        "com.feralinteractive.shadowofthetombraider",
        "com.feralinteractive.tombraider",
        "com.hoyoverse.genshinimpact",
        "com.klei.dontstarvetogether",
        "com.kojimaproductions.deathstranding",
        "com.kurogame.wutheringwaves",
        "com.larian.bg3",
        "com.mattmakesgames.celeste",
        "com.mihoyo.hkrpg",
        "com.mihoyo.yuanshen",
        "com.paradoxinteractive.ck3",
        "com.paradoxinteractive.stellaris",
        "com.relogic.terraria",
        "com.riotgames.league.of.legends",
        "com.riotgames.valorant",
        "com.roblox.robloxplayer",
        "com.robtop.geometrydash",
        "com.supergiantgames.hades",
        "com.supergiantgames.hades2",
        "com.teamcherry.hollowknight",
        "com.unity3d.factorio",
        "com.unknownworlds.subnautica",
        "com.valve.portal2",
        "com.valvesoftware.csgo",
        "com.valvesoftware.dota2",
    ]

    public static func classify(
        _ process: ProcessDescriptor,
        config: AppConfig,
        homeDirectory: String = NSHomeDirectory()
    ) -> ClassificationResult {
        if let rule = config.denylist.first(where: { matches($0, process: process, homeDirectory: homeDirectory) }) {
            return ClassificationResult(isGame: false, reason: .denylisted(rule.displayName))
        }

        if let rule = config.allowlist.first(where: { matches($0, process: process, homeDirectory: homeDirectory) }) {
            return ClassificationResult(isGame: true, reason: .allowlisted(rule.displayName))
        }

        if isExcludedLauncher(process) {
            return ClassificationResult(isGame: false, reason: .excludedLauncher)
        }

        let heuristics = config.heuristics

        if heuristics.matchAppStoreGameCategory, isGameCategory(process.categoryType) {
            return ClassificationResult(isGame: true, reason: .gameCategory)
        }

        if heuristics.matchKnownGamePaths, isInKnownGamePath(process, homeDirectory: homeDirectory) {
            return ClassificationResult(isGame: true, reason: .knownGamePath)
        }

        if heuristics.matchMinecraftJava, isMinecraftJava(process) {
            return ClassificationResult(isGame: true, reason: .minecraftJava)
        }

        if heuristics.matchKnownGameBundleIDs, isKnownGameBundleID(process.bundleIdentifier) {
            return ClassificationResult(isGame: true, reason: .knownBundleID)
        }

        return ClassificationResult(isGame: false, reason: .notMatched)
    }

    public static func isGenericHostProcess(_ process: ProcessDescriptor) -> Bool {
        if let execPath = process.executablePath, !execPath.isEmpty {
            let base = (execPath as NSString).lastPathComponent.lowercased()
            return genericHostNames.contains(base)
        }
        let localized = process.localizedName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return genericHostNames.contains(localized)
    }

    public static func buildSuggestedRule(for process: ProcessDescriptor) -> GameMatchRule {
        let trimmedName = process.localizedName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTitle = process.windowTitle?.trimmingCharacters(in: .whitespacesAndNewlines)

        if isGenericHostProcess(process) {
            let execPath = (process.executablePath?.isEmpty == false) ? process.executablePath! : process.localizedName
            let argumentKeywords = extractDiscriminatingArgumentTokens(from: process.arguments)
            let windowTitleKeywords: [String]
            if let trimmedTitle, !trimmedTitle.isEmpty {
                windowTitleKeywords = [trimmedTitle]
            } else {
                windowTitleKeywords = []
            }

            let displayName: String
            if !trimmedName.isEmpty, !genericHostNames.contains(trimmedName.lowercased()) {
                displayName = trimmedName
            } else if let trimmedTitle, !trimmedTitle.isEmpty {
                displayName = trimmedTitle
            } else {
                displayName = process.localizedName
            }

            return GameMatchRule(
                displayName: displayName,
                matcher: .executableAndTokens(
                    executablePath: execPath,
                    argumentKeywords: argumentKeywords,
                    windowTitleKeywords: windowTitleKeywords
                )
            )
        }

        if let bundleID = process.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
           !bundleID.isEmpty {
            return GameMatchRule(
                displayName: process.localizedName,
                matcher: .bundleIdentifier(bundleID)
            )
        }

        let execPath = (process.executablePath?.isEmpty == false) ? process.executablePath! : process.localizedName
        return GameMatchRule(
            displayName: process.localizedName,
            matcher: .executablePath(execPath)
        )
    }

    // MARK: - Rule Matching

    private static func matches(
        _ rule: GameMatchRule,
        process: ProcessDescriptor,
        homeDirectory: String
    ) -> Bool {
        switch rule.matcher {
        case let .bundleIdentifier(targetID):
            guard let bundleID = process.bundleIdentifier else {
                return false
            }
            return bundleID.caseInsensitiveCompare(targetID) == .orderedSame

        case let .executablePath(targetPath):
            guard let execPath = process.executablePath else {
                return false
            }
            return normalizePath(execPath, homeDirectory: homeDirectory)
                == normalizePath(targetPath, homeDirectory: homeDirectory)

        case let .executableAndTokens(targetPath, argumentKeywords, windowTitleKeywords):
            guard let execPath = process.executablePath,
                  normalizePath(execPath, homeDirectory: homeDirectory)
                  == normalizePath(targetPath, homeDirectory: homeDirectory) else {
                return false
            }

            let loweredArgs = process.arguments.joined(separator: " ").lowercased()
            let argsMatched = argumentKeywords.contains { keyword in
                let normalized = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return !normalized.isEmpty && loweredArgs.contains(normalized)
            }

            let loweredTitle = process.windowTitle?.lowercased() ?? ""
            let titleMatched = windowTitleKeywords.contains { keyword in
                let normalized = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return !normalized.isEmpty && loweredTitle.contains(normalized)
            }

            return argsMatched || titleMatched
        }
    }

    // MARK: - Excluded Launchers

    private static func isExcludedLauncher(_ process: ProcessDescriptor) -> Bool {
        if let bundleID = process.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           excludedLauncherBundleIDs.contains(bundleID) {
            return true
        }

        var candidateNames: [String] = []
        let localized = process.localizedName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !localized.isEmpty {
            candidateNames.append(localized)
        }

        if let bundlePath = process.bundlePath, !bundlePath.isEmpty {
            let bundleBase = (bundlePath as NSString).lastPathComponent.lowercased()
            if bundleBase.hasSuffix(".app") {
                candidateNames.append(String(bundleBase.dropLast(4)))
            } else if !bundleBase.isEmpty {
                candidateNames.append(bundleBase)
            }
        }

        if let execPath = process.executablePath, !execPath.isEmpty {
            let execBase = (execPath as NSString).lastPathComponent.lowercased()
            if !execBase.isEmpty {
                candidateNames.append(execBase)
            }
        }

        for name in candidateNames where isExcludedLauncherName(name) {
            return true
        }

        return false
    }

    private static func isExcludedLauncherName(_ name: String) -> Bool {
        if excludedLauncherExactNames.contains(name) {
            return true
        }
        if name == "hmcl" || name.hasPrefix("hmcl-") || name.hasPrefix("hmcl ") {
            return true
        }
        if name == "pcl"
            || name == "pcl2"
            || name.hasPrefix("pcl-")
            || name.hasPrefix("pcl2-")
            || name.hasPrefix("pcl2.")
            || name.hasPrefix("pcl2 ")
            || name.hasPrefix("plain craft launcher") {
            return true
        }
        return false
    }

    // MARK: - Heuristics

    private static func isGameCategory(_ categoryType: String?) -> Bool {
        guard let normalized = categoryType?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !normalized.isEmpty else {
            return false
        }
        return normalized == "public.app-category.games"
            || (normalized.hasPrefix("public.app-category.") && normalized.hasSuffix("-games"))
    }

    private static func isInKnownGamePath(_ process: ProcessDescriptor, homeDirectory: String) -> Bool {
        let normalizedHome = normalizePath(homeDirectory, homeDirectory: homeDirectory)
        let prefixes = [
            "\(normalizedHome)/library/application support/steam/steamapps/common/",
            "/users/shared/epic games/",
            "\(normalizedHome)/library/application support/epic/",
            "\(normalizedHome)/applications/crossover/",
        ]

        let candidates = [process.executablePath, process.bundlePath].compactMap { $0 }
        for rawPath in candidates where !rawPath.isEmpty {
            let normalized = normalizePath(rawPath, homeDirectory: homeDirectory)
            if prefixes.contains(where: { normalized.hasPrefix($0) }) {
                return true
            }
        }
        return false
    }

    private static func isMinecraftJava(_ process: ProcessDescriptor) -> Bool {
        let execLower = process.executablePath?.lowercased() ?? ""
        let execBase = (execLower as NSString).lastPathComponent
        let isJavaExecutable = execBase == "java"
            || (process.executablePath == nil
                && process.localizedName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "java")
        let isMinecraftRuntime = minecraftRuntimePathMarkers.contains { execLower.contains($0) }

        guard isJavaExecutable || isMinecraftRuntime else {
            return false
        }

        let loweredArgs = process.arguments.joined(separator: " ").lowercased()
        if minecraftArgumentTokens.contains(where: { loweredArgs.contains($0) }) {
            return true
        }

        if let title = process.windowTitle?.lowercased(), title.contains("minecraft") {
            return true
        }

        return false
    }

    private static func isKnownGameBundleID(_ bundleIdentifier: String?) -> Bool {
        guard let normalized = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !normalized.isEmpty else {
            return false
        }
        return knownGameBundleIDs.contains(normalized)
    }

    // MARK: - Helpers

    private static func extractDiscriminatingArgumentTokens(from arguments: [String]) -> [String] {
        let loweredArgs = arguments.joined(separator: " ").lowercased()
        let matchedMinecraft = minecraftArgumentTokens.filter { loweredArgs.contains($0) }
        if !matchedMinecraft.isEmpty {
            return matchedMinecraft
        }

        var fallback: [String] = []
        for argument in arguments.dropFirst() {
            let trimmed = argument.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("-") else {
                continue
            }
            let lower = trimmed.lowercased()
            if lower.hasSuffix(".exe") || lower.hasSuffix(".jar") || lower.hasSuffix(".py") {
                let fileName = (trimmed as NSString).lastPathComponent
                if !fileName.isEmpty, !fallback.contains(fileName) {
                    fallback.append(fileName)
                }
            }
        }
        return fallback
    }

    private static func normalizePath(_ rawPath: String, homeDirectory: String) -> String {
        let expanded: String
        if rawPath == "~" {
            expanded = homeDirectory
        } else if rawPath.hasPrefix("~/") {
            let strippedHome = homeDirectory.hasSuffix("/") ? String(homeDirectory.dropLast()) : homeDirectory
            expanded = strippedHome + String(rawPath.dropFirst())
        } else {
            expanded = rawPath
        }

        var standardized = URL(fileURLWithPath: expanded).standardizedFileURL.path
        while standardized.count > 1, standardized.hasSuffix("/") {
            standardized.removeLast()
        }
        return standardized.lowercased()
    }
}

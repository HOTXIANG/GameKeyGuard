import XCTest
@testable import GameKeyGuardCore

final class GameProcessClassifierTests: XCTestCase {
    private let fakeHome = "/Users/tester"

    func testDenylistOverridesAllowlistAndHeuristics() {
        let game = ProcessDescriptor(
            pid: 100,
            bundleIdentifier: "com.example.spacegame",
            localizedName: "Space Game",
            executablePath: "/Applications/SpaceGame.app/Contents/MacOS/SpaceGame",
            bundlePath: "/Applications/SpaceGame.app",
            categoryType: "public.app-category.games",
            arguments: [],
            windowTitle: nil
        )
        let rule = GameMatchRule(displayName: "Space Game", matcher: .bundleIdentifier("com.example.spacegame"))
        let config = AppConfig(allowlist: [rule], denylist: [rule])

        let result = GameProcessClassifier.classify(game, config: config, homeDirectory: fakeHome)
        XCTAssertFalse(result.isGame)
        XCTAssertEqual(result.reason, .denylisted("Space Game"))
    }

    func testAllowlistOverridesExcludedLauncherAndNotMatched() {
        let steam = ProcessDescriptor(
            pid: 101,
            bundleIdentifier: "com.valvesoftware.steam",
            localizedName: "Steam",
            executablePath: "/Applications/Steam.app/Contents/MacOS/steam_osx",
            bundlePath: "/Applications/Steam.app",
            categoryType: nil,
            arguments: [],
            windowTitle: nil
        )
        let allowRule = GameMatchRule(displayName: "Steam Override", matcher: .bundleIdentifier("com.valvesoftware.steam"))
        let config = AppConfig(allowlist: [allowRule])

        let steamResult = GameProcessClassifier.classify(steam, config: config, homeDirectory: fakeHome)
        XCTAssertTrue(steamResult.isGame)
        XCTAssertEqual(steamResult.reason, .allowlisted("Steam Override"))

        let customTool = ProcessDescriptor(
            pid: 102,
            bundleIdentifier: "com.example.editor",
            localizedName: "Editor",
            executablePath: "/Applications/Editor.app/Contents/MacOS/Editor",
            bundlePath: "/Applications/Editor.app",
            categoryType: nil,
            arguments: [],
            windowTitle: nil
        )
        let toolRule = GameMatchRule(displayName: "Editor Game", matcher: .executablePath("/Applications/Editor.app/Contents/MacOS/Editor"))
        let toolResult = GameProcessClassifier.classify(customTool, config: AppConfig(allowlist: [toolRule]), homeDirectory: fakeHome)
        XCTAssertTrue(toolResult.isGame)
        XCTAssertEqual(toolResult.reason, .allowlisted("Editor Game"))
    }

    func testMatchesAppStoreGameCategoryAndSubcategories() {
        let exact = ProcessDescriptor(
            pid: 200,
            bundleIdentifier: "com.example.chess2",
            localizedName: "Chess 2",
            executablePath: "/Applications/Chess2.app/Contents/MacOS/Chess2",
            bundlePath: "/Applications/Chess2.app",
            categoryType: "public.app-category.games"
        )
        let sub = ProcessDescriptor(
            pid: 201,
            bundleIdentifier: "com.example.shooter",
            localizedName: "Shooter",
            executablePath: "/Applications/Shooter.app/Contents/MacOS/Shooter",
            bundlePath: "/Applications/Shooter.app",
            categoryType: "public.app-category.action-games"
        )
        let nonGame = ProcessDescriptor(
            pid: 202,
            bundleIdentifier: "com.example.notes",
            localizedName: "Notes",
            executablePath: "/Applications/Notes.app/Contents/MacOS/Notes",
            bundlePath: "/Applications/Notes.app",
            categoryType: "public.app-category.productivity"
        )

        XCTAssertEqual(
            GameProcessClassifier.classify(exact, config: .default, homeDirectory: fakeHome),
            ClassificationResult(isGame: true, reason: .gameCategory)
        )
        XCTAssertEqual(
            GameProcessClassifier.classify(sub, config: .default, homeDirectory: fakeHome),
            ClassificationResult(isGame: true, reason: .gameCategory)
        )
        XCTAssertEqual(
            GameProcessClassifier.classify(nonGame, config: .default, homeDirectory: fakeHome),
            ClassificationResult(isGame: false, reason: .notMatched)
        )
    }

    func testMatchesKnownGameLibraryPathsAndExcludesLaunchers() {
        let steamGame = ProcessDescriptor(
            pid: 300,
            bundleIdentifier: "com.example.stardew",
            localizedName: "Stardew Valley",
            executablePath: "\(fakeHome)/Library/Application Support/Steam/steamapps/common/Stardew Valley/Contents/MacOS/StardewValley",
            bundlePath: "\(fakeHome)/Library/Application Support/Steam/steamapps/common/Stardew Valley/Stardew Valley.app"
        )
        let epicSharedGame = ProcessDescriptor(
            pid: 301,
            bundleIdentifier: "com.example.epicgame",
            localizedName: "Epic Game",
            executablePath: "/Users/Shared/Epic Games/SomeGame/SomeGame.app/Contents/MacOS/SomeGame",
            bundlePath: "/Users/Shared/Epic Games/SomeGame/SomeGame.app"
        )
        let epicHomeGame = ProcessDescriptor(
            pid: 302,
            bundleIdentifier: "com.example.epichome",
            localizedName: "Epic Home Game",
            executablePath: "\(fakeHome)/Library/Application Support/Epic/SomeGame/Game",
            bundlePath: nil
        )
        let crossOverGame = ProcessDescriptor(
            pid: 303,
            bundleIdentifier: nil,
            localizedName: "CrossOver Game",
            executablePath: "\(fakeHome)/Applications/CrossOver/Bottle/Game.app/Contents/MacOS/Game",
            bundlePath: "\(fakeHome)/Applications/CrossOver/Bottle/Game.app"
        )

        for game in [steamGame, epicSharedGame, epicHomeGame, crossOverGame] {
            XCTAssertEqual(
                GameProcessClassifier.classify(game, config: .default, homeDirectory: fakeHome),
                ClassificationResult(isGame: true, reason: .knownGamePath),
                "Expected knownGamePath for \(game.localizedName)"
            )
        }

        let launchers: [ProcessDescriptor] = [
            ProcessDescriptor(pid: 310, bundleIdentifier: "com.valvesoftware.steam", localizedName: "Steam", executablePath: "/Applications/Steam.app/Contents/MacOS/steam_osx", bundlePath: "/Applications/Steam.app", categoryType: "public.app-category.games"),
            ProcessDescriptor(pid: 311, bundleIdentifier: "com.epicgames.EpicGamesLauncher", localizedName: "Epic Games Launcher", executablePath: "/Applications/Epic Games Launcher.app/Contents/MacOS/EpicGamesLauncher", bundlePath: "/Applications/Epic Games Launcher.app", categoryType: "public.app-category.games"),
            ProcessDescriptor(pid: 312, bundleIdentifier: "org.prismlauncher.PrismLauncher", localizedName: "Prism Launcher", executablePath: "/Applications/Prism Launcher.app/Contents/MacOS/prismlauncher", bundlePath: "/Applications/Prism Launcher.app"),
            ProcessDescriptor(pid: 313, bundleIdentifier: nil, localizedName: "HMCL", executablePath: "/Applications/HMCL-3.5.9.jar", bundlePath: nil),
            ProcessDescriptor(pid: 314, bundleIdentifier: nil, localizedName: "PCL", executablePath: "/Applications/PCL2.exe", bundlePath: nil),
        ]

        for launcher in launchers {
            XCTAssertEqual(
                GameProcessClassifier.classify(launcher, config: .default, homeDirectory: fakeHome),
                ClassificationResult(isGame: false, reason: .excludedLauncher),
                "Expected excludedLauncher for \(launcher.localizedName)"
            )
        }
    }

    func testMinecraftJavaMatchedByArgsAndWindowTitleFallback() {
        let tokens = [
            "net.minecraft.client.main.Main",
            "org.lwjgl.glfw.GLFW",
            "net.fabricmc.loader.impl.launch.knot.KnotClient",
            "cpw.mods.bootstraplauncher.BootstrapLauncher",
        ]

        for token in tokens {
            let mc = ProcessDescriptor(
                pid: 400,
                bundleIdentifier: nil,
                localizedName: "java",
                executablePath: "/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home/bin/java",
                bundlePath: nil,
                arguments: ["/path/java", "-Xmx4G", token]
            )
            XCTAssertEqual(
                GameProcessClassifier.classify(mc, config: .default, homeDirectory: fakeHome),
                ClassificationResult(isGame: true, reason: .minecraftJava),
                "Expected minecraftJava for token \(token)"
            )
        }

        let titleFallback = ProcessDescriptor(
            pid: 401,
            bundleIdentifier: nil,
            localizedName: "java",
            executablePath: "/Users/tester/Library/Application Support/PrismLauncher/java/bin/java",
            bundlePath: nil,
            arguments: [],
            windowTitle: "Minecraft 1.21.4"
        )
        XCTAssertEqual(
            GameProcessClassifier.classify(titleFallback, config: .default, homeDirectory: fakeHome),
            ClassificationResult(isGame: true, reason: .minecraftJava)
        )

        let gradle = ProcessDescriptor(
            pid: 402,
            bundleIdentifier: nil,
            localizedName: "java",
            executablePath: "/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home/bin/java",
            bundlePath: nil,
            arguments: ["java", "org.gradle.launcher.daemon.bootstrap.GradleDaemon"],
            windowTitle: "Build Daemon"
        )
        let intelliJ = ProcessDescriptor(
            pid: 403,
            bundleIdentifier: "com.jetbrains.intellij",
            localizedName: "IntelliJ IDEA",
            executablePath: "/Applications/IntelliJ IDEA.app/Contents/MacOS/idea",
            bundlePath: "/Applications/IntelliJ IDEA.app",
            arguments: ["idea", "com.intellij.idea.Main"],
            windowTitle: "MyProject"
        )
        XCTAssertEqual(
            GameProcessClassifier.classify(gradle, config: .default, homeDirectory: fakeHome),
            ClassificationResult(isGame: false, reason: .notMatched)
        )
        XCTAssertEqual(
            GameProcessClassifier.classify(intelliJ, config: .default, homeDirectory: fakeHome),
            ClassificationResult(isGame: false, reason: .notMatched)
        )
    }

    func testKnownBundleIDTableMatchesWhenCategoryMissing() {
        let game = ProcessDescriptor(
            pid: 500,
            bundleIdentifier: "com.valvesoftware.dota2",
            localizedName: "Dota 2",
            executablePath: "/Custom/Path/Dota2.app/Contents/MacOS/dota2",
            bundlePath: "/Custom/Path/Dota2.app",
            categoryType: nil
        )
        XCTAssertEqual(
            GameProcessClassifier.classify(game, config: .default, homeDirectory: fakeHome),
            ClassificationResult(isGame: true, reason: .knownBundleID)
        )
    }

    func testHeuristicTogglesDisableCorrespondingRules() {
        let categoryGame = ProcessDescriptor(
            pid: 600,
            bundleIdentifier: "com.example.cat",
            localizedName: "Cat",
            categoryType: "public.app-category.games"
        )
        let pathGame = ProcessDescriptor(
            pid: 601,
            bundleIdentifier: "com.example.path",
            localizedName: "Path",
            executablePath: "\(fakeHome)/Library/Application Support/Steam/steamapps/common/Path/Game"
        )
        let mcGame = ProcessDescriptor(
            pid: 602,
            localizedName: "java",
            executablePath: "/usr/bin/java",
            arguments: ["java", "net.minecraft.client.main.Main"]
        )
        let bundleGame = ProcessDescriptor(
            pid: 603,
            bundleIdentifier: "com.valvesoftware.dota2",
            localizedName: "Dota 2"
        )

        let disabledAll = AppConfig(
            heuristics: HeuristicSettings(
                matchAppStoreGameCategory: false,
                matchKnownGamePaths: false,
                matchMinecraftJava: false,
                matchKnownGameBundleIDs: false
            )
        )

        for process in [categoryGame, pathGame, mcGame, bundleGame] {
            XCTAssertEqual(
                GameProcessClassifier.classify(process, config: disabledAll, homeDirectory: fakeHome),
                ClassificationResult(isGame: false, reason: .notMatched)
            )
        }
    }

    func testBuildSuggestedRuleUsesBundleIDForAppAndTokensForGenericHost() {
        let app = ProcessDescriptor(
            pid: 700,
            bundleIdentifier: "com.example.mygame",
            localizedName: "My Game",
            executablePath: "/Applications/MyGame.app/Contents/MacOS/MyGame",
            bundlePath: "/Applications/MyGame.app"
        )
        let appRule = GameProcessClassifier.buildSuggestedRule(for: app)
        XCTAssertEqual(appRule.displayName, "My Game")
        XCTAssertEqual(appRule.matcher, .bundleIdentifier("com.example.mygame"))

        let noBundleApp = ProcessDescriptor(
            pid: 701,
            bundleIdentifier: nil,
            localizedName: "Standalone",
            executablePath: "/Games/Standalone"
        )
        XCTAssertEqual(
            GameProcessClassifier.buildSuggestedRule(for: noBundleApp).matcher,
            .executablePath("/Games/Standalone")
        )

        let javaHost = ProcessDescriptor(
            pid: 702,
            bundleIdentifier: nil,
            localizedName: "java",
            executablePath: "/Library/Java/bin/java",
            arguments: ["java", "-Xmx4G", "net.minecraft.client.main.Main"],
            windowTitle: "Minecraft 1.21.4"
        )
        XCTAssertTrue(GameProcessClassifier.isGenericHostProcess(javaHost))
        let javaRule = GameProcessClassifier.buildSuggestedRule(for: javaHost)
        guard case let .executableAndTokens(execPath, argKeywords, titleKeywords) = javaRule.matcher else {
            return XCTFail("Expected executableAndTokens matcher for java host, got \(javaRule.matcher)")
        }
        XCTAssertEqual(execPath, "/Library/Java/bin/java")
        XCTAssertTrue(argKeywords.contains("net.minecraft"))
        XCTAssertTrue(titleKeywords.contains("Minecraft 1.21.4"))

        for host in ["wine", "wine64", "wine64-preloader", "python", "python3", "mono", "electron"] {
            let descriptor = ProcessDescriptor(pid: 710, localizedName: host, executablePath: "/usr/bin/\(host)")
            XCTAssertTrue(GameProcessClassifier.isGenericHostProcess(descriptor), "Expected \(host) to be generic host")
        }
    }

    func testExecutableAndTokensAllowlistRuleMatchesProperly() {
        let rule = GameMatchRule(
            displayName: "Custom Modpack",
            matcher: .executableAndTokens(
                executablePath: "/Library/Java/bin/java",
                argumentKeywords: ["custom.modpack"],
                windowTitleKeywords: ["My Modpack"]
            )
        )
        let config = AppConfig(allowlist: [rule])

        let matchingByArg = ProcessDescriptor(
            pid: 800,
            localizedName: "java",
            executablePath: "/Library/Java/bin/java",
            arguments: ["java", "-Dname=custom.modpack"]
        )
        let matchingByTitle = ProcessDescriptor(
            pid: 801,
            localizedName: "java",
            executablePath: "/Library/Java/bin/java",
            arguments: [],
            windowTitle: "My Modpack - Singleplayer"
        )
        let wrongExec = ProcessDescriptor(
            pid: 802,
            localizedName: "java",
            executablePath: "/Other/bin/java",
            arguments: ["java", "-Dname=custom.modpack"]
        )
        let unrelatedJava = ProcessDescriptor(
            pid: 803,
            localizedName: "java",
            executablePath: "/Library/Java/bin/java",
            arguments: ["java", "org.gradle.GradleMain"]
        )

        XCTAssertEqual(GameProcessClassifier.classify(matchingByArg, config: config, homeDirectory: fakeHome).reason, .allowlisted("Custom Modpack"))
        XCTAssertEqual(GameProcessClassifier.classify(matchingByTitle, config: config, homeDirectory: fakeHome).reason, .allowlisted("Custom Modpack"))
        XCTAssertFalse(GameProcessClassifier.classify(wrongExec, config: config, homeDirectory: fakeHome).isGame)
        XCTAssertFalse(GameProcessClassifier.classify(unrelatedJava, config: config, homeDirectory: fakeHome).isGame)
    }
}

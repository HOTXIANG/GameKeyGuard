import Foundation
import XCTest
@testable import GameKeyGuardCore

final class ProcessInspectorTests: XCTestCase {
    func testReadArgumentsReturnsCurrentProcessArgs() {
        let args = ProcessInspector.readArguments(pid: ProcessInfo.processInfo.processIdentifier)
        XCTAssertFalse(args.isEmpty)
        XCTAssertFalse(args[0].isEmpty)
    }

    func testReadArgumentsForInvalidPIDReturnsEmpty() {
        XCTAssertEqual(ProcessInspector.readArguments(pid: -1), [])
        XCTAssertEqual(ProcessInspector.readArguments(pid: 0), [])
    }

    func testReadWindowTitleForInvalidPIDReturnsNil() {
        XCTAssertNil(ProcessInspector.readWindowTitle(pid: -1))
        XCTAssertNil(ProcessInspector.readWindowTitle(pid: 0))
    }

    func testInspectPopulatesDescriptorWithoutWindowTitleWhenDisabled() {
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let descriptor = ProcessInspector.inspect(
            pid: currentPID,
            bundleIdentifier: "com.example.test",
            localizedName: "TestApp",
            executablePath: "/usr/bin/env",
            bundlePath: nil,
            categoryType: "public.app-category.games",
            includeWindowTitle: false
        )

        XCTAssertEqual(descriptor.pid, currentPID)
        XCTAssertEqual(descriptor.bundleIdentifier, "com.example.test")
        XCTAssertEqual(descriptor.localizedName, "TestApp")
        XCTAssertEqual(descriptor.executablePath, "/usr/bin/env")
        XCTAssertNil(descriptor.bundlePath)
        XCTAssertEqual(descriptor.categoryType, "public.app-category.games")
        XCTAssertFalse(descriptor.arguments.isEmpty)
        XCTAssertNil(descriptor.windowTitle)
    }

    func testExternalAppTrackerIgnoresSelfAndPreservesLastExternalGame() {
        var tracker = ExternalAppTracker(ownPID: 100, ownBundleID: "com.hotxiang.GameKeyGuard")

        let minecraft = ProcessDescriptor(
            pid: 500,
            bundleIdentifier: nil,
            localizedName: "java",
            executablePath: "/Library/Java/bin/java",
            arguments: ["java", "net.minecraft.client.main.Main"]
        )
        let first = tracker.recordActivation(minecraft)
        XCTAssertFalse(first.isSelf)
        XCTAssertEqual(first.effectiveExternal, minecraft)
        XCTAssertEqual(tracker.lastExternalApp, minecraft)

        let selfByPID = ProcessDescriptor(
            pid: 100,
            bundleIdentifier: "com.hotxiang.GameKeyGuard",
            localizedName: "GameKeyGuard"
        )
        let second = tracker.recordActivation(selfByPID)
        XCTAssertTrue(second.isSelf)
        XCTAssertEqual(second.effectiveExternal, minecraft)
        XCTAssertEqual(tracker.lastExternalApp, minecraft)

        let selfByBundleID = ProcessDescriptor(
            pid: 101,
            bundleIdentifier: "com.hotxiang.gamekeyguard",
            localizedName: "GameKeyGuard"
        )
        let third = tracker.recordActivation(selfByBundleID)
        XCTAssertTrue(third.isSelf)
        XCTAssertEqual(third.effectiveExternal, minecraft)
        XCTAssertEqual(tracker.lastExternalApp, minecraft)
    }

    func testExternalAppTrackerUpdatesOnNewExternalAppAndIgnoresSelfWhenNoPriorExternal() {
        var tracker = ExternalAppTracker(ownPID: 100, ownBundleID: nil)

        let selfEvent = ProcessDescriptor(pid: 100, bundleIdentifier: nil, localizedName: "GameKeyGuard")
        let initial = tracker.recordActivation(selfEvent)
        XCTAssertTrue(initial.isSelf)
        XCTAssertNil(initial.effectiveExternal)
        XCTAssertNil(tracker.lastExternalApp)

        let safari = ProcessDescriptor(pid: 200, bundleIdentifier: "com.apple.Safari", localizedName: "Safari")
        let next = tracker.recordActivation(safari)
        XCTAssertFalse(next.isSelf)
        XCTAssertEqual(next.effectiveExternal, safari)
        XCTAssertEqual(tracker.lastExternalApp, safari)
    }
}

import Darwin
import Foundation
import XCTest
@testable import GameKeyGuardCore

final class WatchdogIntegrationTests: XCTestCase {
    private func watchdogExecutableURL() throws -> URL {
        let productsDir = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let candidate = productsDir.appendingPathComponent("gamekeyguard-watchdog")
        if FileManager.default.isExecutableFile(atPath: candidate.path) {
            return candidate
        }
        throw NSError(
            domain: "WatchdogIntegrationTests",
            code: 1,
            userInfo: [
                NSLocalizedDescriptionKey: "Built gamekeyguard-watchdog not found at \(candidate.path). Run `swift build --product gamekeyguard-watchdog` first."
            ]
        )
    }

    private func waitForExit(_ process: Process, timeout: TimeInterval = 2.0) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }
        return !process.isRunning
    }

    func testCleanExitWithDeletedSnapshotDoesNotWriteMarker() throws {
        let executable = try watchdogExecutableURL()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gkg-watchdog-clean-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let snapshotURL = tempDir.appendingPathComponent("recovery-snapshot.json")
        let markerURL = tempDir.appendingPathComponent("marker.json")

        let pipe = Pipe()
        let watchdog = Process()
        watchdog.executableURL = executable
        watchdog.arguments = [
            "--snapshot", snapshotURL.path,
            "--dry-run-marker", markerURL.path
        ]
        watchdog.standardInput = pipe.fileHandleForReading
        try watchdog.run()
        try pipe.fileHandleForReading.close()
        defer {
            if watchdog.isRunning {
                watchdog.terminate()
            }
        }

        Thread.sleep(forTimeInterval: 0.15)
        XCTAssertTrue(watchdog.isRunning, "Watchdog should stay alive while stdin pipe is open")

        try pipe.fileHandleForWriting.close()
        XCTAssertTrue(waitForExit(watchdog, timeout: 2.0), "Watchdog should exit promptly on EOF")
        XCTAssertEqual(watchdog.terminationStatus, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: markerURL.path))
    }

    func testParentSIGKILLTriggersImmediateSnapshotRecoveryAndDeletesSnapshot() throws {
        let executable = try watchdogExecutableURL()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gkg-watchdog-kill-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let snapshotURL = tempDir.appendingPathComponent("recovery-snapshot.json")
        let markerURL = tempDir.appendingPathComponent("marker.json")
        let store = RecoverySnapshotStore(fileURL: snapshotURL)
        let snapshot = RecoverySnapshot(
            disabledHotKeyIDs: [60, 61],
            savedTISRomanSwitchState: 1,
            savedInputSourceID: "com.apple.inputmethod.SCIM.ITABC"
        )
        try store.saveAtomically(snapshot)

        let pipe = Pipe()

        // Simulated parent process holding the sole write end of the pipe via stdout.
        let parentHolder = Process()
        parentHolder.executableURL = URL(fileURLWithPath: "/bin/sleep")
        parentHolder.arguments = ["30"]
        parentHolder.standardOutput = pipe.fileHandleForWriting

        let watchdog = Process()
        watchdog.executableURL = executable
        watchdog.arguments = [
            "--snapshot", snapshotURL.path,
            "--dry-run-marker", markerURL.path
        ]
        watchdog.standardInput = pipe.fileHandleForReading

        try parentHolder.run()
        try watchdog.run()
        try pipe.fileHandleForReading.close()
        try pipe.fileHandleForWriting.close()
        defer {
            if parentHolder.isRunning {
                kill(parentHolder.processIdentifier, SIGKILL)
            }
            if watchdog.isRunning {
                watchdog.terminate()
            }
        }

        Thread.sleep(forTimeInterval: 0.2)
        XCTAssertTrue(watchdog.isRunning, "Watchdog must remain blocked while parent lives")
        XCTAssertFalse(FileManager.default.fileExists(atPath: markerURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: snapshotURL.path))

        XCTAssertEqual(kill(parentHolder.processIdentifier, SIGKILL), 0)
        XCTAssertTrue(waitForExit(parentHolder, timeout: 2.0))
        XCTAssertTrue(waitForExit(watchdog, timeout: 2.0), "Watchdog must exit promptly after parent SIGKILL")
        XCTAssertEqual(watchdog.terminationStatus, 0)

        let markerData = try Data(contentsOf: markerURL)
        let recovered = try JSONDecoder().decode(RecoverySnapshot.self, from: markerData)
        XCTAssertEqual(recovered.disabledHotKeyIDs, [60, 61])
        XCTAssertEqual(recovered.savedTISRomanSwitchState, 1)
        XCTAssertEqual(recovered.savedInputSourceID, "com.apple.inputmethod.SCIM.ITABC")
        XCTAssertFalse(FileManager.default.fileExists(atPath: snapshotURL.path))
    }
}

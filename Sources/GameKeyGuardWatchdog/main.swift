import Darwin
import Foundation
import GameKeyGuardCore

private struct WatchdogArguments {
    let snapshotURL: URL
    let dryRunMarkerURL: URL?

    static func parse(_ arguments: [String]) -> WatchdogArguments? {
        var snapshotPath: String?
        var dryRunMarkerPath: String?
        var index = 1

        while index < arguments.count {
            let argument = arguments[index]
            switch argument {
            case "--snapshot":
                guard index + 1 < arguments.count else { return nil }
                snapshotPath = arguments[index + 1]
                index += 2
            case "--dry-run-marker":
                guard index + 1 < arguments.count else { return nil }
                dryRunMarkerPath = arguments[index + 1]
                index += 2
            default:
                return nil
            }
        }

        guard let snapshotPath, !snapshotPath.isEmpty else {
            return nil
        }

        return WatchdogArguments(
            snapshotURL: URL(fileURLWithPath: snapshotPath),
            dryRunMarkerURL: dryRunMarkerPath.map { URL(fileURLWithPath: $0) }
        )
    }
}

private func waitForParentEOF() {
    var buffer = [UInt8](repeating: 0, count: 64)
    while true {
        let bytesRead = read(STDIN_FILENO, &buffer, buffer.count)
        if bytesRead > 0 {
            continue
        }
        if bytesRead == 0 {
            return
        }
        if errno == EINTR {
            continue
        }
        return
    }
}

guard let parsed = WatchdogArguments.parse(CommandLine.arguments) else {
    fputs(
        "Usage: gamekeyguard-watchdog --snapshot <path> [--dry-run-marker <path>]\n",
        stderr
    )
    exit(2)
}

waitForParentEOF()

let store = RecoverySnapshotStore(fileURL: parsed.snapshotURL)
if let markerURL = parsed.dryRunMarkerURL {
    if let snapshot = store.load() {
        do {
            let directory = markerURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(snapshot)
            try data.write(to: markerURL, options: .atomic)
            try store.deleteIfExists()
        } catch {
            fputs("gamekeyguard-watchdog dry-run failed: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
    exit(0)
}

let executor = RecoveryExecutor(
    hotKeyController: SymbolicHotKeyController(),
    romanSwitchController: TISRomanSwitchController(),
    inputSourceController: InputSourceController()
)
_ = executor.recoverIfSnapshotExists(store: store)
exit(0)

import Darwin
import Foundation

public final class WatchdogLauncher {
    private let snapshotURL: URL
    private var process: Process?
    private var stdinWriteHandle: FileHandle?

    public init(snapshotURL: URL) {
        self.snapshotURL = snapshotURL
    }

    deinit {
        shutdown()
    }

    public var isRunning: Bool {
        process?.isRunning ?? false
    }

    public func start(executableURL: URL? = nil) {
        if isRunning {
            return
        }
        shutdown()

        let resolvedURL = executableURL ?? Bundle.main.executableURL?
            .deletingLastPathComponent()
            .appendingPathComponent("gamekeyguard-watchdog")

        guard let resolvedURL, FileManager.default.isExecutableFile(atPath: resolvedURL.path) else {
            fputs(
                "[GameKeyGuard] Companion watchdog not found at \(resolvedURL?.path ?? "<nil>"); continuing without watchdog.\n",
                stderr
            )
            return
        }

        let pipe = Pipe()
        let child = Process()
        child.executableURL = resolvedURL
        child.arguments = ["--snapshot", snapshotURL.path]
        child.standardInput = pipe.fileHandleForReading

        do {
            try child.run()
            try? pipe.fileHandleForReading.close()
            self.process = child
            self.stdinWriteHandle = pipe.fileHandleForWriting
        } catch {
            try? pipe.fileHandleForReading.close()
            try? pipe.fileHandleForWriting.close()
            fputs(
                "[GameKeyGuard] Failed to launch gamekeyguard-watchdog: \(error.localizedDescription)\n",
                stderr
            )
        }
    }

    public func shutdown() {
        try? stdinWriteHandle?.close()
        stdinWriteHandle = nil
        process = nil
    }
}

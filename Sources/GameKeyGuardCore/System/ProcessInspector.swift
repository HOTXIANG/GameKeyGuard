import ApplicationServices
import Darwin
import Foundation

public enum ProcessInspector {
    public static func readArguments(pid: Int32) -> [String] {
        guard pid > 0 else {
            return []
        }

        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, u_int(mib.count), nil, &size, nil, 0) == 0,
              size >= MemoryLayout<Int32>.size else {
            return []
        }

        var buffer = [UInt8](repeating: 0, count: size)
        var attempts = 0
        while attempts < 3 {
            attempts += 1
            var currentSize = buffer.count
            let result = buffer.withUnsafeMutableBytes { rawBuffer -> Int32 in
                sysctl(&mib, u_int(mib.count), rawBuffer.baseAddress, &currentSize, nil, 0)
            }
            if result == 0 {
                return parseProcArgs2(buffer: buffer, byteCount: currentSize)
            }
            guard errno == ENOMEM else {
                return []
            }
            let nextSize = max(buffer.count * 2, 16_384)
            guard nextSize <= 16 * 1024 * 1024 else {
                return []
            }
            buffer = [UInt8](repeating: 0, count: nextSize)
        }

        return []
    }

    public static func readWindowTitle(pid: Int32, timeoutSeconds: Float = 0.15) -> String? {
        guard pid > 0, AXIsProcessTrusted() else {
            return nil
        }

        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, timeoutSeconds)

        if let focusedWindow = copyAXElementAttribute(
            from: appElement,
            attribute: kAXFocusedWindowAttribute as CFString
        ) {
            AXUIElementSetMessagingTimeout(focusedWindow, timeoutSeconds)
            if let title = readNonEmptyTitle(from: focusedWindow) {
                return title
            }
        }

        var windowsValue: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            appElement,
            kAXWindowsAttribute as CFString,
            &windowsValue
        )
        guard status == .success, let windows = windowsValue as? [AnyObject] else {
            return nil
        }

        for candidate in windows {
            guard CFGetTypeID(candidate) == AXUIElementGetTypeID() else {
                continue
            }
            let window = unsafeDowncast(candidate, to: AXUIElement.self)
            AXUIElementSetMessagingTimeout(window, timeoutSeconds)
            if let title = readNonEmptyTitle(from: window) {
                return title
            }
        }

        return nil
    }

    public static func inspect(
        pid: Int32,
        bundleIdentifier: String?,
        localizedName: String,
        executablePath: String?,
        bundlePath: String?,
        categoryType: String?,
        includeWindowTitle: Bool
    ) -> ProcessDescriptor {
        let arguments = readArguments(pid: pid)
        let windowTitle = includeWindowTitle ? readWindowTitle(pid: pid) : nil
        return ProcessDescriptor(
            pid: pid,
            bundleIdentifier: bundleIdentifier,
            localizedName: localizedName,
            executablePath: executablePath,
            bundlePath: bundlePath,
            categoryType: categoryType,
            arguments: arguments,
            windowTitle: windowTitle
        )
    }

    // MARK: - Helpers

    private static func parseProcArgs2(buffer: [UInt8], byteCount: Int) -> [String] {
        guard byteCount >= MemoryLayout<Int32>.size, byteCount <= buffer.count else {
            return []
        }

        var argc: Int32 = 0
        buffer.withUnsafeBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress else { return }
            memcpy(&argc, baseAddress, MemoryLayout<Int32>.size)
        }
        guard argc > 0 else {
            return []
        }

        var offset = MemoryLayout<Int32>.size

        // Skip exec_path C string.
        guard let execPathEnd = buffer[offset..<byteCount].firstIndex(of: 0) else {
            return []
        }
        offset = execPathEnd

        // Skip padding NUL bytes between exec_path and argv[0].
        while offset < byteCount, buffer[offset] == 0 {
            offset += 1
        }

        var arguments: [String] = []
        arguments.reserveCapacity(Int(min(argc, 64)))

        for _ in 0..<argc {
            guard offset < byteCount,
                  let argEnd = buffer[offset..<byteCount].firstIndex(of: 0) else {
                break
            }
            let slice = buffer[offset..<argEnd]
            arguments.append(String(decoding: slice, as: UTF8.self))
            offset = argEnd + 1
        }

        return arguments
    }

    private static func copyAXElementAttribute(
        from element: AXUIElement,
        attribute: CFString
    ) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    private static func readNonEmptyTitle(from window: AXUIElement) -> String? {
        var titleValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &titleValue) == .success,
              let rawTitle = titleValue as? String else {
            return nil
        }
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

public struct ExternalAppTracker: Sendable {
    public private(set) var lastExternalApp: ProcessDescriptor?

    private let ownPID: Int32
    private let ownBundleID: String?

    public init(ownPID: Int32, ownBundleID: String?) {
        self.ownPID = ownPID
        let trimmed = ownBundleID?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.ownBundleID = (trimmed?.isEmpty == false) ? trimmed : nil
    }

    public mutating func recordActivation(
        _ descriptor: ProcessDescriptor
    ) -> (isSelf: Bool, effectiveExternal: ProcessDescriptor?) {
        let matchesPID = descriptor.pid == ownPID
        let matchesBundleID: Bool
        if let ownBundleID, let bundleID = descriptor.bundleIdentifier {
            matchesBundleID = bundleID.caseInsensitiveCompare(ownBundleID) == .orderedSame
        } else {
            matchesBundleID = false
        }

        if matchesPID || matchesBundleID {
            return (isSelf: true, effectiveExternal: lastExternalApp)
        }

        lastExternalApp = descriptor
        return (isSelf: false, effectiveExternal: descriptor)
    }
}

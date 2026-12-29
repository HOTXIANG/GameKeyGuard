import Foundation

public struct InputSourceInfo: Sendable, Equatable {
    public let id: String
    public let localizedName: String
    public let isASCIICapable: Bool
    public let isSelectCapable: Bool

    public init(
        id: String,
        localizedName: String,
        isASCIICapable: Bool,
        isSelectCapable: Bool
    ) {
        self.id = id
        self.localizedName = localizedName
        self.isASCIICapable = isASCIICapable
        self.isSelectCapable = isSelectCapable
    }
}

public protocol SymbolicHotKeyBackend: AnyObject {
    var isAvailable: Bool { get }
    func isEnabled(_ id: Int) -> Bool
    func setEnabled(_ id: Int, _ enabled: Bool) -> Bool
    func getValue(_ id: Int) -> (keyCode: UInt16, modifiers: UInt32)?
}

public protocol TISRomanSwitchBackend: AnyObject {
    func readState() -> Int
    func writeState(_ value: Int) -> Bool
}

public protocol InputSourceBackend: AnyObject {
    func availableKeyboardInputSources() -> [InputSourceInfo]
    func currentInputSourceID() -> String?
    func selectInputSource(id: String) -> Bool
}

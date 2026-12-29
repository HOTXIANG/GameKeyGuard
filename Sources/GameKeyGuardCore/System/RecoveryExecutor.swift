import Foundation

public struct RecoveryReport: Sendable, Equatable {
    public let restoredHotKeyIDs: [Int]
    public let restoredTISRomanSwitchState: Int?
    public let restoredInputSourceID: String?

    public init(
        restoredHotKeyIDs: [Int],
        restoredTISRomanSwitchState: Int?,
        restoredInputSourceID: String?
    ) {
        self.restoredHotKeyIDs = restoredHotKeyIDs
        self.restoredTISRomanSwitchState = restoredTISRomanSwitchState
        self.restoredInputSourceID = restoredInputSourceID
    }
}

public final class RecoveryExecutor {
    private let hotKeyController: SymbolicHotKeyController
    private let romanSwitchController: TISRomanSwitchController
    private let inputSourceController: InputSourceController

    public init(
        hotKeyController: SymbolicHotKeyController,
        romanSwitchController: TISRomanSwitchController,
        inputSourceController: InputSourceController
    ) {
        self.hotKeyController = hotKeyController
        self.romanSwitchController = romanSwitchController
        self.inputSourceController = inputSourceController
    }

    public func recoverIfSnapshotExists(store: RecoverySnapshotStore) -> RecoveryReport? {
        guard let snapshot = store.load() else {
            return nil
        }

        let sortedIDs = Array(Set(snapshot.disabledHotKeyIDs)).sorted()
        var restoredHotKeyIDs: [Int] = []
        if !sortedIDs.isEmpty && !hotKeyController.isDegraded {
            hotKeyController.restore(ids: sortedIDs)
            restoredHotKeyIDs = sortedIDs
        }

        var restoredRomanSwitchState: Int?
        if snapshot.savedTISRomanSwitchState == 1 {
            romanSwitchController.restoreIfNeeded(savedState: 1)
            restoredRomanSwitchState = 1
        }

        var restoredInputSourceID: String?
        if let savedInputSourceID = snapshot.savedInputSourceID {
            let isSelectable = inputSourceController.availableKeyboardInputSources()
                .contains(where: { $0.id == savedInputSourceID && $0.isSelectCapable })
            if isSelectable && inputSourceController.selectInputSource(
                id: savedInputSourceID,
                retryCJKV: true,
                afterDelay: nil
            ) {
                restoredInputSourceID = savedInputSourceID
            }
        }

        try? store.deleteIfExists()

        return RecoveryReport(
            restoredHotKeyIDs: restoredHotKeyIDs,
            restoredTISRomanSwitchState: restoredRomanSwitchState,
            restoredInputSourceID: restoredInputSourceID
        )
    }
}

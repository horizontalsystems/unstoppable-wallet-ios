import Foundation
import Testing
@testable import WalletCore

struct ActivityTabTests {
    private static let allOperations: [Swap.Operation] = [.swap, .splitSwap, .privateSend, .crossPay]

    @Test func everyOperationBelongsToExactlyOneTab() {
        for operation in Self.allOperations {
            let tabs = ActivityTab.allCases.filter { $0.operations?.contains(operation) == true }
            #expect(tabs.count == 1, "\(operation)")
        }
    }

    @Test func crossPayAndSplitSwapsAreListedWithSwaps() {
        #expect(ActivityTab.swap.operations?.contains(.crossPay) == true)
        #expect(ActivityTab.swap.operations?.contains(.splitSwap) == true)
    }

    @Test func transferTabListsOnChainTransactions() {
        #expect(ActivityTab.transfer.operations == nil)
    }

    @Test func noCrossPayTab() {
        #expect(!ActivityTab.allCases.map(\.rawValue).contains("cross_pay"))
    }
}

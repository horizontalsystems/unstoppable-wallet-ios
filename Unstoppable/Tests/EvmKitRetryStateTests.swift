import MarketKit
import Testing
@testable import WalletCore

struct EvmKitRetryStateTests {
    @Test func eachChainHasItsOwnBoundedRetries() {
        var state = AdapterManager.EvmKitRetryState()
        state.recordFailure(blockchainType: .ethereum)
        state.recordFailure(blockchainType: .binanceSmartChain)

        #expect(state.nextDelay(blockchainType: .ethereum) == 2)
        #expect(state.nextDelay(blockchainType: .ethereum) == 5)
        #expect(state.nextDelay(blockchainType: .ethereum) == 15)
        #expect(state.nextDelay(blockchainType: .ethereum) == nil)

        #expect(state.nextDelay(blockchainType: .binanceSmartChain) == 2)

        state.reset(blockchainType: .ethereum)
        #expect(state.failedBlockchainTypes == [.binanceSmartChain])
        #expect(state.nextDelay(blockchainType: .ethereum) == 2)
        #expect(state.nextDelay(blockchainType: .binanceSmartChain) == 5)

        state.reset()
        #expect(state.failedBlockchainTypes.isEmpty)
        #expect(state.nextDelay(blockchainType: .binanceSmartChain) == 2)
    }
}

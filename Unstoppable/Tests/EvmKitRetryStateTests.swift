import MarketKit
import Testing
@testable import WalletCore

struct EvmKitRetryStateTests {
    @Test func retriesOfAChainAreBounded() {
        var state = AdapterManager.EvmKitRetryState()
        state.recordFailure(blockchainType: .ethereum)

        #expect(state.takeNextDelay(blockchainType: .ethereum) == 2)
        #expect(state.takeNextDelay(blockchainType: .ethereum) == 5)
        #expect(state.takeNextDelay(blockchainType: .ethereum) == 15)
        #expect(state.takeNextDelay(blockchainType: .ethereum) == nil)
    }

    @Test func chainsAreIndependent() {
        var state = AdapterManager.EvmKitRetryState()
        state.recordFailure(blockchainType: .ethereum)
        state.recordFailure(blockchainType: .binanceSmartChain)

        for _ in 0 ..< 3 {
            _ = state.takeNextDelay(blockchainType: .ethereum)
        }

        #expect(state.takeNextDelay(blockchainType: .ethereum) == nil)
        #expect(state.takeNextDelay(blockchainType: .binanceSmartChain) == 2)
    }

    @Test func resetsGiveAttemptsBack() {
        var state = AdapterManager.EvmKitRetryState()
        state.recordFailure(blockchainType: .ethereum)
        state.recordFailure(blockchainType: .binanceSmartChain)
        _ = state.takeNextDelay(blockchainType: .ethereum)
        _ = state.takeNextDelay(blockchainType: .binanceSmartChain)

        state.reset(blockchainType: .ethereum)
        #expect(state.failedBlockchainTypes == [.binanceSmartChain])
        #expect(state.takeNextDelay(blockchainType: .ethereum) == 2)
        #expect(state.takeNextDelay(blockchainType: .binanceSmartChain) == 5)

        state.reset()
        #expect(state.failedBlockchainTypes.isEmpty)
        #expect(state.takeNextDelay(blockchainType: .binanceSmartChain) == 2)
    }
}

import Combine
import EvmKit
import Foundation
import MarketKit
import Testing
@testable import Unstoppable
@testable import WalletCore

@Suite(.serialized)
struct MultiSwapTokenSelectViewModelTests {
    @Test @MainActor
    func walletWithoutBalanceAdapterDoesNotDisplayZeroBalance() async throws {
        try #require(Core.instance != nil)

        let btcToken = try #require(
            try Core.shared.marketKit.token(query: TokenQuery(blockchainType: .bitcoin, tokenType: .derived(derivation: .bip84)))
        )

        let account = try makeWatchAccount(name: "Test Watch Missing Adapter")
        let wallet = Wallet(token: btcToken, account: account)

        try await withTemporaryAccount(account, wallets: [wallet]) {
            try await waitUntil {
                Core.shared.walletManager.activeWallets.contains(wallet)
            }

            #expect(Core.shared.adapterManager.balanceAdapter(for: wallet) == nil)

            let viewModel = MultiSwapTokenSelectViewModel(token: nil)
            try await waitUntil {
                viewModel.yourTokens.contains { $0.token == btcToken }
            }

            let item = try #require(viewModel.yourTokens.first { $0.token == btcToken })
            #expect(item.balance == nil)
            #expect(item.fiatBalance == nil)
        }
    }

    @Test @MainActor
    func walletWithInitializedAdapterAndZeroBalanceDisplaysZero() async throws {
        try #require(Core.instance != nil)

        let ethToken = try #require(
            try Core.shared.marketKit.token(query: TokenQuery(blockchainType: .ethereum, tokenType: .native))
        )

        let account = try makeWatchAccount(name: "Test Watch Zero Balance")
        let wallet = Wallet(token: ethToken, account: account)

        try await withTemporaryAccount(account, wallets: [wallet]) {
            try await waitUntil {
                Core.shared.walletManager.activeWallets.contains(wallet)
                    && Core.shared.adapterManager.balanceAdapter(for: wallet) != nil
            }

            let adapter = try #require(Core.shared.adapterManager.balanceAdapter(for: wallet))
            #expect(adapter.balanceData.available == 0)

            let viewModel = MultiSwapTokenSelectViewModel(token: nil)
            try await waitUntil {
                viewModel.yourTokens.contains { $0.token == ethToken && $0.balance != nil }
            }

            let item = try #require(viewModel.yourTokens.first { $0.token == ethToken })
            #expect(item.balance == AppValue(token: ethToken, value: 0).formattedShort())
        }
    }

    @Test @MainActor
    func adapterBecomingAvailableRefreshesSections() async throws {
        try #require(Core.instance != nil)

        let ethToken = try #require(
            try Core.shared.marketKit.token(query: TokenQuery(blockchainType: .ethereum, tokenType: .native))
        )

        let account = try makeWatchAccount(name: "Test Watch Adapter Refresh")
        let wallet = Wallet(token: ethToken, account: account)

        try await withTemporaryAccount(account, wallets: [wallet]) {
            try await waitUntil {
                Core.shared.walletManager.activeWallets.contains(wallet)
                    && Core.shared.adapterManager.balanceAdapter(for: wallet) != nil
            }

            await detachAdaptersAndWait()
            #expect(Core.shared.adapterManager.balanceAdapter(for: wallet) == nil)

            let viewModel = MultiSwapTokenSelectViewModel(token: nil)
            try await waitUntil {
                viewModel.yourTokens.contains { $0.token == ethToken }
            }

            let initialItem = try #require(viewModel.yourTokens.first { $0.token == ethToken })
            #expect(initialItem.balance == nil)
            #expect(initialItem.fiatBalance == nil)

            Core.shared.adapterManager.initMissingAdapters()

            try await waitUntil {
                viewModel.yourTokens.first { $0.token == ethToken }?.balance != nil
            }

            let refreshedItem = try #require(viewModel.yourTokens.first { $0.token == ethToken })
            #expect(Core.shared.adapterManager.balanceAdapter(for: wallet) != nil)
            #expect(refreshedItem.balance == AppValue(token: ethToken, value: 0).formattedShort())
        }
    }

    @Test @MainActor
    func adapterBecomingAvailableWhileSearchingRefreshesSearchResults() async throws {
        try #require(Core.instance != nil)

        let ethToken = try #require(
            try Core.shared.marketKit.token(query: TokenQuery(blockchainType: .ethereum, tokenType: .native))
        )

        let account = try makeWatchAccount(name: "Test Watch Search Refresh")
        let wallet = Wallet(token: ethToken, account: account)

        try await withTemporaryAccount(account, wallets: [wallet]) {
            try await waitUntil {
                Core.shared.walletManager.activeWallets.contains(wallet)
                    && Core.shared.adapterManager.balanceAdapter(for: wallet) != nil
            }

            await detachAdaptersAndWait()
            #expect(Core.shared.adapterManager.balanceAdapter(for: wallet) == nil)

            let viewModel = MultiSwapTokenSelectViewModel(token: nil)
            viewModel.searchText = ethToken.coin.code

            try await waitUntil {
                viewModel.searchResults.contains { $0.token == ethToken }
            }

            let initialItem = try #require(viewModel.searchResults.first { $0.token == ethToken })
            #expect(initialItem.balance == nil)
            #expect(initialItem.fiatBalance == nil)

            Core.shared.adapterManager.initMissingAdapters()

            try await waitUntil {
                viewModel.searchResults.first { $0.token == ethToken }?.balance != nil
            }

            let refreshedItem = try #require(viewModel.searchResults.first { $0.token == ethToken })
            #expect(Core.shared.adapterManager.balanceAdapter(for: wallet) != nil)
            #expect(refreshedItem.balance == AppValue(token: ethToken, value: 0).formattedShort())
        }
    }
}

private extension MultiSwapTokenSelectViewModelTests {
    func makeWatchAccount(name: String) throws -> Account {
        let address = try EvmKit.Address(hex: "0x0000000000000000000000000000000000000001")
        return Core.shared.accountFactory.watchAccount(type: .evmAddress(address: address), name: name)
    }

    @MainActor
    func withTemporaryAccount(_ account: Account, wallets: [Wallet], body: () async throws -> Void) async throws {
        let previousActiveAccountId = Core.shared.accountManager.activeAccount?.id
        Core.shared.accountManager.save(account: account)
        Core.shared.walletManager.save(wallets: wallets)

        let cleanup = {
            Core.shared.walletManager.delete(wallets: wallets)
            Core.shared.accountManager.delete(account: account)

            if let previousActiveAccountId, Core.shared.accountManager.account(id: previousActiveAccountId) != nil {
                Core.shared.accountManager.set(activeAccountId: previousActiveAccountId)
            }
        }

        do {
            try await body()
        } catch {
            cleanup()
            throw error
        }

        cleanup()
    }

    @MainActor
    func detachAdaptersAndWait() async {
        await withCheckedContinuation { continuation in
            Core.shared.adapterManager.detachAdapters {
                continuation.resume()
            }
        }
    }

    @MainActor
    func waitUntil(timeoutSeconds: TimeInterval = 10, condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while !condition() {
            if Date() >= deadline {
                Issue.record("Timed out waiting for condition")
                throw CancellationError()
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
    }
}

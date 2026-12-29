import Testing
import WalletConnectSign
@testable import WalletCore

/// In the serialized suite that owns the defaults the managers write.
extension SecureStorageUnavailableTests {
    /// Without the kit the swap of a request would go unrecognized and unverified.
    @Test func evmTransactionWithoutAKitIsRefused() throws {
        let core = try #require(Core.instance)

        try Self.withPreservedDefaults {
            let env = try Env()
            let accountManager = try env.accountManager(passcodeManager: env.passcodeManager())
            let parser = WCEvmTransactionParser(evmBlockchainManager: core.evmBlockchainManager, coinManager: core.coinManager, accountManager: accountManager)
            let transaction = ["from": WCTestFixtures.address, "to": WCTestFixtures.address, "data": "0x", "value": "0x00"]
            let request = try WCTestFixtures.request(params: AnyCodable(any: [transaction]))

            try #require(accountManager.activeAccount == nil)
            #expect(throws: WCEvmTransactionParser.ParsingError.walletNotReady) { try parser.parse(request: request) }

            // an account the EVM chains have no kit for
            try accountManager.save(accounts: [SigningFixture.account(type: .tonAddress(address: "address"))])
            try #require(accountManager.activeAccount != nil)
            #expect(throws: WCEvmTransactionParser.ParsingError.walletNotReady) { try parser.parse(request: request) }
        }
    }
}

import BigInt
import Combine
import Foundation
import GRDB
import HdWalletKit
import HsCryptoKit
import MarketKit
import Testing
import ThorChainKit
@testable import WalletCore
@testable import WalletThorChain

struct ThorChainKitManagerTests {
    @Test func unsupportedAccountFailsBeforeFactoryAccess() {
        let manager = Self.manager(endpointProvider: FailingThorChainEndpointProvider())
        let account = Account(
            id: "unsupported",
            level: 0,
            name: "Unsupported",
            type: .tonAddress(address: "unsupported"),
            origin: .created,
            backedUp: false,
            fileBackedUp: false
        )

        do {
            _ = try manager.thorChainKitWrapper(account: account)
            Issue.record("unsupported account was accepted")
        } catch {
            #expect((error as? AdapterError) == .unsupportedAccount)
        }
    }

    @Test func sameAccountUsesOneStartedWrapper() throws {
        let account = try Self.account(id: "same-account")
        let manager = try Self.manager(accounts: [account])

        let first = try manager.thorChainKitWrapper(account: account)
        let second = try manager.thorChainKitWrapper(account: account)

        #expect(first === second)
        #expect(try first.thorChainKit.address == manager.address(account: account))
    }

    @Test func mnemonicDerivationMatchesFrozenVector() throws {
        let entropy = Crypto.sha256(Data("THR-104-S1-06-test-seed-v1".utf8))
        let account = try Self.account(id: "vector-account", entropy: entropy)
        let manager = try Self.manager(accounts: [account])

        let wrapper = try manager.thorChainKitWrapper(account: account)

        #expect(wrapper.thorChainKit.address.raw == "thor1le9eykyndunax8k24w8fykd8ndx35w2h27c008")
    }

    @Test func addressTakesOnlyThorChainAccountsOnMainnet() throws {
        let manager = Self.manager()
        let expected = try ThorChainKit.Address(Self.thorVector, network: .mainnet)
        let watch = Self.watchAccount(id: "address-watch", type: .thorChainAddress(address: Self.thorVector))
        let unsupported = Self.watchAccount(id: "address-boundary", type: .tonAddress(address: "unsupported"))

        #expect(try manager.address(account: watch) == expected)

        do {
            _ = try manager.address(account: unsupported)
            Issue.record("unsupported account was resolved")
        } catch {
            #expect((error as? AdapterError) == .unsupportedAccount)
        }
    }

    @Test func changedAccountIdentityReplacesCachedWrapper() throws {
        let firstAccount = try Self.account(id: "first-account")
        let secondAccount = try Self.account(id: "second-account")
        let keys = try ThorChainSigningEnvironment(accounts: [firstAccount, secondAccount])
        // the same id with another phrase, whose stored key differs
        let changedAccount = try Self.account(id: firstAccount.id)
        let changedKeys = try ThorChainSigningEnvironment(accounts: [changedAccount])
        let manager = ThorChainKitManager(endpointProvider: StaticThorChainEndpointProvider(), appLabel: Self.appLabel) { account, key in
            try (account === changedAccount ? changedKeys : keys).signingKey(account: account, key: key)
        }

        let first = try manager.thorChainKitWrapper(account: firstAccount)
        let second = try manager.thorChainKitWrapper(account: secondAccount)
        let changed = try manager.thorChainKitWrapper(account: changedAccount)

        #expect(first !== second)
        #expect(second !== changed)
    }

    @Test func concurrentSameAccountConstructionReturnsOneWrapper() throws {
        let account = try Self.account(id: "concurrent-account")
        let manager = try Self.manager(accounts: [account])
        let group = DispatchGroup()
        let lock = NSLock()
        var wrappers = [ThorChainKitWrapper]()

        for _ in 0 ..< 16 {
            group.enter()
            DispatchQueue.global().async {
                if let wrapper = try? manager.thorChainKitWrapper(account: account) {
                    lock.lock()
                    wrappers.append(wrapper)
                    lock.unlock()
                }
                group.leave()
            }
        }
        #expect(group.wait(timeout: .now() + 10) == .success)

        let identities = Set(wrappers.map(ObjectIdentifier.init))
        #expect(identities.count == 1)
    }

    @Test func endpointAndMnemonicFailuresFailClosedBeforeFactory() throws {
        let account = try Self.account(id: "endpoint-account")
        let endpointManager = try Self.manager(endpointProvider: StaticThorChainEndpointProvider(host: "unapproved.example"), accounts: [account])

        do {
            _ = try endpointManager.thorChainKitWrapper(account: account)
            Issue.record("unapproved endpoint was accepted")
        } catch {
            #expect((error as? ThorChainKitManagerError) == .unapprovedEndpointHost("unapproved.example"))
        }

        let mnemonicManager = Self.manager(endpointProvider: FailingThorChainEndpointProvider())
        let noSeed = Account(
            id: "no-seed",
            level: 0,
            name: "No seed",
            type: .mnemonic(words: [], salt: "", bip39Compliant: true),
            origin: .created,
            backedUp: false,
            fileBackedUp: false
        )

        do {
            _ = try mnemonicManager.thorChainKitWrapper(account: noSeed)
            Issue.record("missing mnemonic seed was accepted")
        } catch {
            #expect((error as? AdapterError) == .unsupportedAccount)
        }
    }

    @Test func selectedEndpointFamilyReplacesCachedWrapper() throws {
        let endpointManager = try Self.endpointManager(endpointProvider: TwoFamilyThorChainEndpointProvider())
        let account = try Self.account(id: "endpoint-selection")
        let keys = try ThorChainSigningEnvironment(accounts: [account])
        let manager = ThorChainKitManager(endpointManager: endpointManager, appLabel: Self.appLabel, signingKeyProvider: keys.signingKeyProvider)

        let first = try manager.thorChainKitWrapper(account: account)
        let endpointFamilies = try endpointManager.endpointFamilies()
        try endpointManager.setCurrent(endpointFamily: endpointFamilies[1])
        let second = try manager.thorChainKitWrapper(account: account)

        #expect(first !== second)
    }

    @Test func changedAutoSelectReplacesCachedWrapper() throws {
        let endpointManager = try Self.endpointManager(endpointProvider: TwoFamilyThorChainEndpointProvider())
        let account = try Self.account(id: "endpoint-auto-select")
        let keys = try ThorChainSigningEnvironment(accounts: [account])
        let manager = ThorChainKitManager(endpointManager: endpointManager, appLabel: Self.appLabel, signingKeyProvider: keys.signingKeyProvider)
        let firstFamily = try endpointManager.endpointFamilies()[0]

        try endpointManager.saveSelection(autoSelectEnabled: false, endpointFamily: firstFamily)
        let manual = try manager.thorChainKitWrapper(account: account)
        try endpointManager.saveSelection(autoSelectEnabled: true, endpointFamily: firstFamily)
        let automatic = try manager.thorChainKitWrapper(account: account)

        #expect(manual !== automatic)
    }

    @Test func thorWatchAccountStartsWithoutSigner() throws {
        let manager = Self.manager()
        let account = Self.watchAccount(id: "thor-watch", type: .thorChainAddress(address: Self.thorVector))

        let wrapper = try manager.thorChainKitWrapper(account: account)

        #expect(wrapper.thorChainKit.address.raw == Self.thorVector)
        #expect(!Self.hasSigner(wrapper))
    }

    @Test func mayaWatchAccountStartsOnMaya() throws {
        let manager = Self.manager(network: .mayaMainnet)
        let account = Self.watchAccount(id: "maya-watch", type: .mayaChainAddress(address: Self.mayaVector))

        let wrapper = try manager.thorChainKitWrapper(account: account)

        #expect(wrapper.thorChainKit.address.raw == Self.mayaVector)
        #expect(!Self.hasSigner(wrapper))
    }

    /// a watched address belongs to one network; the other manager cannot derive it and stops before touching endpoints
    @Test func watchAccountOfOtherNetworkFailsBeforeFactoryAccess() {
        let accounts = [
            (Self.manager(endpointProvider: FailingThorChainEndpointProvider(), network: .mayaMainnet), Self.watchAccount(id: "thor-in-maya", type: .thorChainAddress(address: Self.thorVector))),
            (Self.manager(endpointProvider: FailingThorChainEndpointProvider()), Self.watchAccount(id: "maya-in-thor", type: .mayaChainAddress(address: Self.mayaVector))),
        ]

        for (manager, account) in accounts {
            do {
                _ = try manager.thorChainKitWrapper(account: account)
                Issue.record("\(account.id) was accepted")
            } catch {
                #expect((error as? AdapterError) == .unsupportedAccount)
            }
        }
    }

    @Test func mnemonicAndWatchOfSameAddressAreSeparateWrappers() throws {
        let entropy = Crypto.sha256(Data("THR-104-S1-06-test-seed-v1".utf8))
        let mnemonic = try Self.account(id: "vector-mnemonic", entropy: entropy)
        let manager = try Self.manager(accounts: [mnemonic])
        let watch = Self.watchAccount(id: "vector-watch", type: .thorChainAddress(address: Self.thorVector))

        let mnemonicWrapper = try manager.thorChainKitWrapper(account: mnemonic)
        let watchWrapper = try manager.thorChainKitWrapper(account: watch)

        #expect(mnemonicWrapper !== watchWrapper)
        #expect(mnemonicWrapper.thorChainKit.address == watchWrapper.thorChainKit.address)
        #expect(Self.hasSigner(mnemonicWrapper))
        #expect(!Self.hasSigner(watchWrapper))
    }

    private static let appLabel = "io.horizontalsystems.tests"
    private static let thorVector = "thor1le9eykyndunax8k24w8fykd8ndx35w2h27c008"
    /// the same key under the Maya hrp
    private static let mayaVector = "maya1le9eykyndunax8k24w8fykd8ndx35w2h2fxreh"

    /// SendQuote has no public initializer, so a send cannot be driven offline; the stored signer is read instead
    private static func hasSigner(_ wrapper: ThorChainKitWrapper) -> Bool {
        Mirror(reflecting: wrapper).children.first { $0.label == "signer" }?.value is ThorChainSignerAdapter
    }

    /// For accounts without a signer: their keys must not be asked for.
    private static func manager(endpointProvider: IThorChainEndpointConfigurationProvider = StaticThorChainEndpointProvider(), network: ThorChainKit.Network = .mainnet) -> ThorChainKitManager {
        ThorChainKitManager(endpointProvider: endpointProvider, appLabel: appLabel, network: network) { _, _ in
            fatalError("signing key must not be asked for")
        }
    }

    private static func manager(endpointProvider: IThorChainEndpointConfigurationProvider = StaticThorChainEndpointProvider(), accounts: [Account]) throws -> ThorChainKitManager {
        let keys = try ThorChainSigningEnvironment(accounts: accounts)
        return ThorChainKitManager(endpointProvider: endpointProvider, appLabel: appLabel, signingKeyProvider: keys.signingKeyProvider)
    }

    private static func watchAccount(id: String, type: AccountType) -> Account {
        Account(id: id, level: 0, name: id, type: type, origin: .restored, backedUp: true, fileBackedUp: false)
    }

    private static func account(id: String, entropy: Data? = nil) throws -> Account {
        let words = if let entropy {
            Mnemonic.generate(entropy: entropy, language: .english)
        } else {
            try Mnemonic.generate(wordCount: .twelve, language: .english)
        }

        return Account(
            id: id,
            level: 0,
            name: id,
            type: .mnemonic(words: words, salt: "", bip39Compliant: true),
            origin: .created,
            backedUp: false,
            fileBackedUp: false
        )
    }

    private static func endpointManager(endpointProvider: IThorChainEndpointConfigurationProvider) throws -> ThorChainEndpointManager {
        let databaseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("thorchain-kit-manager-tests-\(UUID().uuidString).sqlite")
        let dbPool = try DatabasePool(path: databaseURL.path)

        try dbPool.write { db in
            try db.create(table: BlockchainSettingRecord.databaseTableName) { table in
                table.column(BlockchainSettingRecord.Columns.blockchainUid.name, .text).notNull()
                table.column(BlockchainSettingRecord.Columns.key.name, .text).notNull()
                table.column(BlockchainSettingRecord.Columns.value.name, .text).notNull()
                table.primaryKey([BlockchainSettingRecord.Columns.blockchainUid.name, BlockchainSettingRecord.Columns.key.name], onConflict: .replace)
            }
        }

        let recordStorage = try BlockchainSettingRecordStorage(dbPool: dbPool)
        let settingsStorage = BlockchainSettingsStorage(storage: recordStorage)
        return ThorChainEndpointManager(blockchainSettingsStorage: settingsStorage, endpointProvider: endpointProvider)
    }
}

private struct StaticThorChainEndpointProvider: IThorChainEndpointConfigurationProvider {
    let host: String

    init(host: String = "thornode.ninerealms.com") {
        self.host = host
    }

    func configuration() throws -> ThorChainEndpointConfiguration {
        let family = try ThorChainKit.EndpointFamilyDescriptor(
            id: "test-mainnet",
            cosmosRestURL: URL(string: "https://\(host)")!,
            cometBftURL: URL(string: "https://\(host)")!
        )
        return try ThorChainEndpointConfiguration(
            value: ThorChainKit.EndpointConfiguration(families: [family]),
            approvedMainnetHosts: ["thornode.ninerealms.com"]
        )
    }
}

private struct FailingThorChainEndpointProvider: IThorChainEndpointConfigurationProvider {
    func configuration() throws -> ThorChainEndpointConfiguration {
        fatalError("provider must not be consulted")
    }
}

private struct TwoFamilyThorChainEndpointProvider: IThorChainEndpointConfigurationProvider {
    func configuration() throws -> ThorChainEndpointConfiguration {
        let first = try ThorChainKit.EndpointFamilyDescriptor(
            id: "first",
            cosmosRestURL: URL(string: "https://first-rest.example")!,
            cometBftURL: URL(string: "https://first-rpc.example")!
        )
        let second = try ThorChainKit.EndpointFamilyDescriptor(
            id: "second",
            cosmosRestURL: URL(string: "https://second-rest.example")!,
            cometBftURL: URL(string: "https://second-rpc.example")!
        )
        return try ThorChainEndpointConfiguration(
            value: ThorChainKit.EndpointConfiguration(families: [first, second]),
            approvedMainnetHosts: ["first-rest.example", "first-rpc.example", "second-rest.example", "second-rpc.example"]
        )
    }
}

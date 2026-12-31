import BitcoinCashKit
import BitcoinCore
import BitcoinKit
import DashKit
import ECashKit
import Foundation
import HdWalletKit
import LitecoinKit
import MarketKit
import Testing
@testable import WalletBitcoin
import WalletCore

struct BitcoinKitKeysTests {
    private static let zpub = "zpub6rFR7y4Q2AijBEqTUquhVz398htDFrtymD9xYYfG1m4wAcvPhXNfE3EfH1r1ADqtfSdVCToUG868RvUUkgDKf31mGDtKsAYz2oz2AGutZYs"

    /// The published addresses of the test mnemonic, by purpose.
    private static let firstAddresses: [(Purpose, String)] = [
        (.bip44, "1LqBGSKuX5yYUonjxT5qGfpUsXKYYWeabA"),
        (.bip49, "37VucYSaXLCAsxYyAPfbSi9eh4iEcbShgf"),
        (.bip84, "bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu"),
        (.bip86, "bc1p5cyxnuxmeuwuvkwfem96lqzszd02n6xdcjrs20cac6yqjjwudpxqkedrcr"),
    ]

    /// A mistake here would open the database of a multi-account wallet as that of a single account.
    @Test func modePerAccountType() throws {
        for accountType in try [BitcoinSigningFixture.mnemonic, BitcoinSigningFixture.masterKeyAccount(purpose: .bip84)] {
            guard case .source = try BitcoinSigningEnvironment(accountType: accountType).kitKeys(purpose: .bip84) else {
                Issue.record("Expected a kit with a public key source")
                continue
            }

            let keys = try #require(BitcoinAccountKeys.make(accountType: accountType, purpose: .bip84, coinType: 0))
            #expect(keys.mode == .hdAccounts)
            for account: UInt32 in [0, 1, 10] {
                #expect(keys.accountKey(account: account) == CoreKeyRefs.bitcoinAccountKey(accountType: accountType, purpose: .bip84, coinType: 0, account: account))
            }
        }

        let accountKeyType = try BitcoinSigningFixture.accountKeyAccount(purpose: .bip84, account: 2)
        guard case let .accountKey(publicKey, _) = try BitcoinSigningEnvironment(accountType: accountKeyType).kitKeys(purpose: .bip84) else {
            Issue.record("Expected a kit of a single account")
            return
        }
        #expect(try publicKey.raw == BitcoinSigningFixture.wallet(purpose: .bip84).privateKey(account: 2).publicKey().raw)
        #expect(BitcoinAccountKeys.make(accountType: accountKeyType, purpose: .bip84, coinType: 0)?.mode == .singleAccount)

        let watchKey = try HDExtendedKey(extendedKey: Self.zpub)
        guard case let .watchKey(key) = try BitcoinSigningEnvironment(accountType: .hdExtendedKey(key: watchKey)).kitKeys(purpose: .bip84) else {
            Issue.record("Expected a watch kit of an extended key")
            return
        }
        #expect(key == watchKey)

        let watchAddress = AccountType.btcAddress(address: "address", blockchainType: .bitcoin, tokenType: .derived(derivation: .bip84))
        guard case .watchAddress("address", .derived(derivation: .bip84)) = try BitcoinSigningEnvironment(accountType: watchAddress).kitKeys(purpose: .bip84) else {
            Issue.record("Expected a watch kit of an address")
            return
        }

        let bip32Key = try BitcoinSigningFixture.wallet(purpose: .bip84).masterKey.derived(at: 84, hardened: true)
        let unsupported: [AccountType] = [
            .hdExtendedKey(key: .private(key: bip32Key)),
            .passkeyOwned(credentialID: Data([1])),
            .evmPrivateKey(data: Data(repeating: 0x11, count: 32)),
        ]
        for accountType in unsupported {
            #expect(throws: AdapterError.unsupportedAccount) { try BitcoinSigningEnvironment(accountType: accountType).kitKeys(purpose: .bip84) }
        }
    }

    /// The kit cannot check that the keys belong to the coin type of its network.
    @Test func coinTypePerCoin() {
        #expect(BitcoinAdapter.coinType == BitcoinKit.MainNet().coinType)
        #expect(CoreKeyRefs.bitcoinCoinTypes(blockchainType: .bitcoin) == [BitcoinAdapter.coinType])

        // the adapter takes the coin type of the kit, by the address type of the token
        #expect(BitcoinCashKit.MainNet(coinType: .type0).coinType == 0)
        #expect(BitcoinCashKit.MainNet(coinType: .type145).coinType == 145)
        #expect(CoreKeyRefs.bitcoinCoinTypes(blockchainType: .bitcoinCash) == [BitcoinCashKit.CoinType.type145.rawValue, BitcoinCashKit.CoinType.type0.rawValue])

        #expect(LitecoinAdapter.coinType == LitecoinKit.MainNet().coinType)
        #expect(CoreKeyRefs.bitcoinCoinTypes(blockchainType: .litecoin) == [LitecoinAdapter.coinType])

        #expect(DashAdapter.coinType == DashKit.MainNet().coinType)
        #expect(CoreKeyRefs.bitcoinCoinTypes(blockchainType: .dash) == [DashAdapter.coinType])

        #expect(ECashAdapter.coinType == ECashKit.MainNet().coinType)
        #expect(CoreKeyRefs.bitcoinCoinTypes(blockchainType: .ecash) == [ECashAdapter.coinType])
    }

    @Test(arguments: firstAddresses)
    func firstAddressParity(purpose: Purpose, address: String) throws {
        // what the app derived before, from the seed
        let seed = try #require(BitcoinSigningFixture.mnemonic.mnemonicSeed)
        #expect(try BitcoinKit.Kit.firstAddress(seed: seed, purpose: purpose).stringValue == address)

        for keys in try signingKitKeys(purpose: purpose, coinType: BitcoinAdapter.coinType, blockchainType: .bitcoin) {
            #expect(try BitcoinAdapter.firstAddress(keys: keys, purpose: purpose) == address)
        }
    }

    @Test(arguments: [
        (BitcoinCashKit.CoinType.type0, "bitcoincash:qrvcdmgpk73zyfd8pmdl9wnuld36zh9n4gms8s0u59"),
        (.type145, "bitcoincash:qqyx49mu0kkn9ftfj6hje6g2wfer34yfnq5tahq3q6"),
    ])
    func bitcoinCashFirstAddressParity(coinType: BitcoinCashKit.CoinType, address: String) throws {
        let seed = try #require(BitcoinSigningFixture.mnemonic.mnemonicSeed)
        #expect(try BitcoinCashKit.Kit.firstAddress(seed: seed, networkType: .mainNet(coinType: coinType)).stringValue == address)

        for keys in try signingKitKeys(purpose: .bip44, coinType: coinType.rawValue, blockchainType: .bitcoinCash) {
            #expect(try BitcoinCashAdapter.firstAddress(keys: keys, coinType: coinType) == address)
        }
    }

    @Test(arguments: [
        (Purpose.bip44, "LUWPbpM43E2p7ZSh8cyTBEkvpHmr3cB8Ez"),
        (.bip49, "M7wtsL7wSHDBJVMWWhtQfTMSYYkyooAAXM"),
        (.bip84, "ltc1qjmxnz78nmc8nq77wuxh25n2es7rzm5c2rkk4wh"),
        (.bip86, "ltc1puht8rk95c53q3u9w3pf9h3jfcutcrl9lxc7rqsdthjrse4k6sn7q9tuqm9"),
    ])
    func litecoinFirstAddressParity(purpose: Purpose, address: String) throws {
        let seed = try #require(BitcoinSigningFixture.mnemonic.mnemonicSeed)
        #expect(try LitecoinKit.Kit.firstAddress(seed: seed, purpose: purpose, networkType: .mainNet).stringValue == address)

        for keys in try signingKitKeys(purpose: purpose, coinType: LitecoinAdapter.coinType, blockchainType: .litecoin) {
            #expect(try LitecoinAdapter.firstAddress(keys: keys, purpose: purpose) == address)
        }
    }

    @Test func dashFirstAddressParity() throws {
        let address = "XoJA8qE3N2Y3jMLEtZ3vcN42qseZ8LvFf5"
        let seed = try #require(BitcoinSigningFixture.mnemonic.mnemonicSeed)
        #expect(try DashKit.Kit.firstAddress(seed: seed, networkType: .mainNet).stringValue == address)

        for keys in try signingKitKeys(purpose: .bip44, coinType: DashAdapter.coinType, blockchainType: .dash) {
            #expect(try DashAdapter.firstAddress(keys: keys) == address)
        }
    }

    @Test func eCashFirstAddressParity() throws {
        let address = "ecash:qpluxjhhlxfjwsymf9nmctvsdrwzwygadsh2pq0ang"
        // the seed-based call of this kit is deprecated; its master private key takes the same path
        let masterKey = try HDExtendedKey.private(key: BitcoinSigningFixture.wallet(purpose: .bip44).masterKey)
        #expect(try ECashKit.Kit.firstAddress(extendedKey: masterKey, networkType: .mainNet).stringValue == address)

        for keys in try signingKitKeys(purpose: .bip44, coinType: ECashAdapter.coinType, blockchainType: .ecash) {
            #expect(try ECashAdapter.firstAddress(keys: keys) == address)
        }
    }

    /// A wallet of an earlier version keeps its database and its receive address. The kits are never started.
    @Test func existingDatabaseIsReopened() throws {
        let env = try BitcoinSigningEnvironment(accountType: BitcoinSigningFixture.mnemonic)
        let walletId = env.account.id
        let files = try WalletDatabaseFiles(walletId: walletId)
        defer { files.removeAll() }

        // what the seed initializer of the kit creates
        let masterKey = try HDExtendedKey.private(key: BitcoinSigningFixture.wallet(purpose: .bip84).masterKey)
        let oldAddress = try BitcoinKit.Kit(extendedKey: masterKey, purpose: .bip84, walletId: walletId, logger: nil).receiveAddress()
        let oldDatabases = try files.databases()
        #expect(oldDatabases.count == 1)
        #expect(oldDatabases.first?.hasSuffix("bip84-api") == true)

        guard case let .source(source, inputSigner) = try env.kitKeys(purpose: .bip84) else {
            Issue.record("Expected a kit with a public key source")
            return
        }

        let kit = try BitcoinKit.Kit(publicKeySource: source, inputSigner: inputSigner, purpose: .bip84, walletId: walletId, logger: nil)
        #expect(oldAddress == "bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu")
        #expect(kit.receiveAddress() == oldAddress)
        #expect(!kit.watchAccount)
        #expect(try files.databases() == oldDatabases)
    }

    /// The same for Bitcoin Cash, whose database name carries the coin type.
    @Test func existingBitcoinCashDatabaseIsReopened() throws {
        let env = try BitcoinSigningEnvironment(accountType: BitcoinSigningFixture.mnemonic)
        let walletId = env.account.id
        let files = try WalletDatabaseFiles(walletId: walletId)
        defer { files.removeAll() }

        // what the seed initializer of the kit creates
        let coinType = BitcoinCashKit.CoinType.type145
        let masterKey = try HDExtendedKey.private(key: BitcoinSigningFixture.wallet(purpose: .bip44, coinType: coinType.rawValue).masterKey)
        let oldAddress = try BitcoinCashKit.Kit(extendedKey: masterKey, walletId: walletId, networkType: .mainNet(coinType: coinType), logger: nil).receiveAddress()
        let oldDatabases = try files.databases()
        #expect(oldDatabases.count == 1)
        #expect(oldDatabases.first?.hasSuffix("mainNet-145-api") == true)

        guard case let .source(source, inputSigner) = try env.kitKeys(purpose: .bip44, coinType: coinType.rawValue, blockchainType: .bitcoinCash) else {
            Issue.record("Expected a kit with a public key source")
            return
        }

        let kit = try BitcoinCashKit.Kit(publicKeySource: source, inputSigner: inputSigner, walletId: walletId, networkType: .mainNet(coinType: coinType), logger: nil)
        #expect(oldAddress == "bitcoincash:qqyx49mu0kkn9ftfj6hje6g2wfer34yfnq5tahq3q6")
        #expect(kit.receiveAddress() == oldAddress)
        #expect(!kit.watchAccount)
        #expect(try files.databases() == oldDatabases)
    }

    /// The kit keys of the three account types that sign: a mnemonic, a master private key and an account-level one.
    private func signingKitKeys(purpose: Purpose, coinType: UInt32, blockchainType: BlockchainType) throws -> [BitcoinKitKeys] {
        try [
            BitcoinSigningFixture.mnemonic,
            BitcoinSigningFixture.masterKeyAccount(purpose: purpose, coinType: coinType),
            BitcoinSigningFixture.accountKeyAccount(purpose: purpose, coinType: coinType, account: 0),
        ].map { try BitcoinSigningEnvironment(accountType: $0).kitKeys(purpose: purpose, coinType: coinType, blockchainType: blockchainType) }
    }
}

/// What the kits keep on disk for one wallet. Every file name carries the wallet id.
private struct WalletDatabaseFiles {
    private let walletId: String
    private let directory: URL

    init(walletId: String) throws {
        self.walletId = walletId
        directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    }

    /// The databases under any name, without their -wal and -shm companions.
    func databases() throws -> [String] {
        try paths().filter { !$0.hasSuffix("-wal") && !$0.hasSuffix("-shm") }.sorted()
    }

    /// Removes the files of this wallet only, the -wal and -shm companions included.
    func removeAll() {
        for path in (try? paths()) ?? [] {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(path))
        }
    }

    private func paths() throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: directory.path).filter { $0.contains(walletId) }
    }
}

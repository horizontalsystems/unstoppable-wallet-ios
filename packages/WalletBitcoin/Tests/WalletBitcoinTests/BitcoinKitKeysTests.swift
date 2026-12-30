import BitcoinCore
import BitcoinKit
import Foundation
import HdWalletKit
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
    }

    @Test(arguments: firstAddresses)
    func firstAddressParity(purpose: Purpose, address: String) throws {
        // what the app derived before, from the seed
        let seed = try #require(BitcoinSigningFixture.mnemonic.mnemonicSeed)
        #expect(try BitcoinKit.Kit.firstAddress(seed: seed, purpose: purpose).stringValue == address)

        let accountTypes = try [
            BitcoinSigningFixture.mnemonic,
            BitcoinSigningFixture.masterKeyAccount(purpose: purpose),
            BitcoinSigningFixture.accountKeyAccount(purpose: purpose, account: 0),
        ]

        for accountType in accountTypes {
            let keys = try BitcoinSigningEnvironment(accountType: accountType).kitKeys(purpose: purpose)
            #expect(try BitcoinAdapter.firstAddress(keys: keys, purpose: purpose) == address)
        }
    }

    /// A wallet of an earlier version keeps its database and its receive address. The kits are never started.
    @Test func existingDatabaseIsReopened() throws {
        let env = try BitcoinSigningEnvironment(accountType: BitcoinSigningFixture.mnemonic)
        let walletId = env.account.id
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let files = { try FileManager.default.subpathsOfDirectory(atPath: directory.path).filter { $0.contains(walletId) && $0.hasSuffix("bip84-api") } }
        defer {
            // only the files of this wallet, the database's -wal and -shm included
            let paths = (try? FileManager.default.subpathsOfDirectory(atPath: directory.path)) ?? []
            for path in paths where path.contains(walletId) {
                try? FileManager.default.removeItem(at: directory.appendingPathComponent(path))
            }
        }

        // what the seed initializer of the kit creates
        let masterKey = try HDExtendedKey.private(key: BitcoinSigningFixture.wallet(purpose: .bip84).masterKey)
        let oldAddress = try BitcoinKit.Kit(extendedKey: masterKey, purpose: .bip84, walletId: walletId, logger: nil).receiveAddress()
        let oldFiles = try files()
        #expect(!oldFiles.isEmpty)

        guard case let .source(source, inputSigner) = try env.kitKeys(purpose: .bip84) else {
            Issue.record("Expected a kit with a public key source")
            return
        }

        let kit = try BitcoinKit.Kit(publicKeySource: source, inputSigner: inputSigner, purpose: .bip84, walletId: walletId, logger: nil)
        #expect(oldAddress == "bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu")
        #expect(kit.receiveAddress() == oldAddress)
        #expect(!kit.watchAccount)
        #expect(try files() == oldFiles)
    }
}

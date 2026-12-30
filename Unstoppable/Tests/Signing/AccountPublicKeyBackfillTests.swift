import CryptoKit
import EvmKit
import Foundation
import GRDB
import HdWalletKit
import MarketKit
import os
import Testing
import TronKit
@testable import WalletCore

struct AccountPublicKeyBackfillTests {
    private static let mnemonic = AccountType.mnemonic(words: SigningFixture.words, salt: "salt", bip39Compliant: true)

    @Test func storesTheKeysOfDirectDerivation() throws {
        let account = SigningFixture.account(type: Self.mnemonic)
        let (manager, storage) = try SigningFixture.publicKeyManager()
        manager.backfillIfNeeded(accounts: [account])

        let seed = try #require(account.type.mnemonicSeed)
        let evm = try SigningKey.compressed(EvmKit.Signer.privateKey(seed: seed, chain: .ethereum))
        let tron = try SigningKey.compressed(TronKit.Signer.privateKey(seed: seed))
        #expect(manager.publicKey(account: account, key: CoreKeyRefs.evm(coinType: 60)) == evm)
        #expect(manager.publicKey(account: account, key: CoreKeyRefs.tron) == tron)

        for index in [0, 9] {
            let expected = try HDWallet(seed: seed, coinType: 2, xPrivKey: HDExtendedKeyVersion.xprv.rawValue, purpose: .bip84).privateKey(account: index).publicKey()
            let key = KeyRef.derived(curve: .secp256k1, path: CoreKeyRefs.bitcoinAccountPath(purpose: .bip84, coinType: 2, account: UInt32(index)))
            let stored = try #require(manager.extendedPublicKey(account: account, key: key))
            #expect(stored.extended() == expected.extended())
            #expect(try stored.derived(at: 1).raw == expected.derived(at: 1).raw)
        }

        // the fingerprint, 2 EVM coin types, Tron, and 10 accounts of BTC x4, LTC x4, BCH 145, XEC and DASH (BCH 0 is BTC BIP44)
        #expect(try storage.records(accountId: account.id).count == 1 + 2 + 1 + 110)
    }

    /// The JSON of a reference is the lookup key of its row: a kit that asks with another one would not find the stored key.
    @Test func bitcoinAccountKeyMatchesTheRequests() throws {
        let wallet = try HDWallet(seed: #require(Self.mnemonic.mnemonicSeed), coinType: 0, xPrivKey: HDExtendedKeyVersion.zprv.rawValue, purpose: .bip84)
        let master = AccountType.hdExtendedKey(key: .private(key: wallet.masterKey))
        let account = try AccountType.hdExtendedKey(key: .private(key: wallet.privateKey(account: 2)))
        let path = { CoreKeyRefs.bitcoinAccountPath(purpose: .bip84, coinType: 0, account: $0) }

        let expected: [(AccountType, (UInt32) -> KeyRef)] = [
            (Self.mnemonic, { .derived(curve: .secp256k1, path: path($0)) }),
            (master, { KeyRef(curve: .secp256k1, source: .extendedKeyChild(path: path($0))) }),
            (account, { _ in CoreKeyRefs.secp256k1AccountKey }),
        ]

        for (accountType, reference) in expected {
            let requests = CoreKeyRefs.publicKeyRequests(accountType: accountType, blockchainTypes: [.bitcoin])
            let purposes: [Purpose] = accountType.mnemonicSeed == nil ? [.bip84] : CoreKeyRefs.bitcoinPurposes(blockchainType: .bitcoin)
            var keys = [KeyRef]()

            for purpose in purposes {
                for index in 0 ..< CoreKeyRefs.bitcoinAccountCount {
                    let key = try #require(CoreKeyRefs.bitcoinAccountKey(accountType: accountType, purpose: purpose, coinType: 0, account: index))
                    if purpose == .bip84 {
                        #expect(key == reference(index))
                    }
                    if !keys.contains(key) {
                        keys.append(key)
                    }
                }
            }

            #expect(requests == keys.map { PublicKeyRequest(key: $0, kind: .extendedPublicKey) })
        }

        // a zprv does not open BIP44, and a watched key signs nothing
        #expect(CoreKeyRefs.bitcoinAccountKey(accountType: master, purpose: .bip44, coinType: 0, account: 0) == nil)
        #expect(CoreKeyRefs.bitcoinAccountKey(accountType: .hdExtendedKey(key: .public(key: wallet.masterKey.publicKey())), purpose: .bip84, coinType: 0, account: 0) == nil)
    }

    @Test func secondRunDerivesNothing() throws {
        let account = SigningFixture.account(type: Self.mnemonic)
        let (manager, storage) = try SigningFixture.publicKeyManager()
        manager.backfillIfNeeded(accounts: [account])

        // a marked row would be put back by a new derivation, a missing one is
        let marker = Data([1])
        let tron = PublicKeyRequest(key: CoreKeyRefs.tron, kind: .publicKey)
        try manager.store(accountId: account.id, requests: [tron], values: [marker])
        let count = try storage.records(accountId: account.id).count

        manager.backfillIfNeeded(accounts: [account])
        #expect(manager.publicKey(account: account, key: CoreKeyRefs.tron) == marker)
        #expect(try storage.records(accountId: account.id).count == count)
    }

    @Test func fingerprintIsTheUniqueId() throws {
        let key = Data(repeating: 1, count: 32)
        let types: [AccountType] = [
            Self.mnemonic, .mnemonic(words: SigningFixture.accentedWords, salt: "", bip39Compliant: false), .evmPrivateKey(data: key), .trcPrivateKey(data: key),
            .stellarSecretKey(secretSeed: "S"), .moneroMnemonic(words: SigningFixture.words, passphrase: "p"),
        ]
        let (manager, _) = try SigningFixture.publicKeyManager()

        for type in types {
            let account = SigningFixture.account(type: type)
            manager.backfillIfNeeded(accounts: [account])
            #expect(manager.fingerprint(account: account) == type.uniqueId())
        }

        let account = SigningFixture.account(type: Self.mnemonic)
        manager.backfillIfNeeded(accounts: [account])
        let description = SigningFixture.words.joined(separator: " ") + "@salt"
        #expect(manager.fingerprint(account: account) == Data(SHA512.hash(data: Data(description.utf8))))
    }

    /// An invalid key saved by an earlier version keeps neither the fingerprint nor the other accounts out.
    @Test func invalidKeyDoesNotStopTheBackfill() throws {
        let invalid = SigningFixture.account(type: .trcPrivateKey(data: Data(repeating: 0, count: 32)))
        let valid = SigningFixture.account(type: .evmPrivateKey(data: Data(repeating: 1, count: 32)))
        let (manager, _) = try SigningFixture.publicKeyManager()
        manager.backfillIfNeeded(accounts: [invalid, valid])

        #expect(manager.fingerprint(account: invalid) != nil)
        #expect(manager.publicKey(account: invalid, key: CoreKeyRefs.secp256k1AccountKey) == nil)
        #expect(manager.publicKey(account: valid, key: CoreKeyRefs.secp256k1AccountKey) != nil)
    }

    /// The checksum of an xprv says nothing about its key, and libsecp256k1 aborts the process on the public key of 0 or of a
    /// number from the curve order up.
    @Test func invalidExtendedKeyDoesNotStopTheBackfill() throws {
        let order = Data([UInt8](repeating: 0xFF, count: 15) + [0xFE, 0xBA, 0xAE, 0xDC, 0xE6, 0xAF, 0x48, 0xA0, 0x3B, 0xBF, 0xD2, 0x5E, 0x8C, 0xD0, 0x36, 0x41, 0x41])
        var invalid = [Account]()

        for privateKey in [Data(repeating: 0, count: 32), order, Data(repeating: 0xFF, count: 32)] {
            for depth: UInt8 in [0, 3] {
                let hdKey = HDPrivateKey(privateKey: privateKey, chainCode: Data(repeating: 1, count: 32), version: HDExtendedKeyVersion.xprv.rawValue, depth: depth)
                // as a user enters it
                let key = try HDExtendedKey(extendedKey: hdKey.extended())
                invalid.append(SigningFixture.account(type: .hdExtendedKey(key: key)))
            }
        }

        let valid = SigningFixture.account(type: .evmPrivateKey(data: Data(repeating: 1, count: 32)))
        let (manager, storage) = try SigningFixture.publicKeyManager()
        manager.backfillIfNeeded(accounts: invalid + [valid])

        for account in invalid {
            #expect(try storage.records(accountId: account.id).count == 1)
            #expect(manager.fingerprint(account: account) == account.type.uniqueId())
        }
        #expect(manager.publicKey(account: valid, key: CoreKeyRefs.secp256k1AccountKey) != nil)
    }

    @Test func orphanRowsAreDeleted() throws {
        let database = try DatabaseQueue()
        let accounts = (1 ... 2).map { SigningFixture.account(type: .evmPrivateKey(data: Data(repeating: $0, count: 32))) }
        let (manager, storage) = try SigningFixture.publicKeyManager(database: database)
        manager.backfillIfNeeded(accounts: accounts)

        // the account records cannot be read: nothing is deleted
        manager.deleteOrphans()
        #expect(try accounts.allSatisfy { try !storage.records(accountId: $0.id).isEmpty })

        try database.write { db in
            try db.create(table: AccountRecord.databaseTableName) { $0.column(AccountRecord.Columns.id.name, .text).notNull().primaryKey() }
            try db.execute(sql: "INSERT INTO \(AccountRecord.databaseTableName) VALUES (?)", arguments: [accounts[0].id])
        }
        manager.deleteOrphans()
        #expect(try !storage.records(accountId: accounts[0].id).isEmpty)
        #expect(try storage.records(accountId: accounts[1].id).isEmpty)
    }

    @Test func nothingIsStoredWithoutASecretOrAnAccount() throws {
        let watch = SigningFixture.account(type: .tonAddress(address: "address"))
        let passkey = SigningFixture.account(type: .passkeyOwned(credentialID: Data([1])))
        let deleted = SigningFixture.account(type: Self.mnemonic)
        let (manager, storage) = try SigningFixture.publicKeyManager(accountExists: { $0 != deleted.id })
        manager.backfillIfNeeded(accounts: [watch, passkey, deleted])

        for account in [watch, passkey, deleted] {
            #expect(try storage.records(accountId: account.id).isEmpty)
        }
    }

    /// While the accounts wait to be wiped nothing is stored, also when the wait begins during the derivation.
    @Test func nothingIsStoredWhileBlocked() throws {
        let account = SigningFixture.account(type: .evmPrivateKey(data: Data(repeating: 1, count: 32)))
        let request = PublicKeyRequest(key: CoreKeyRefs.secp256k1AccountKey, kind: .publicKey)
        let isBlocked = OSAllocatedUnfairLock(initialState: true)
        let blocksDuringDerivation = OSAllocatedUnfairLock(initialState: true)
        let (manager, storage) = try SigningFixture.publicKeyManager(
            requests: { _ in
                if blocksDuringDerivation.withLock({ $0 }) {
                    isBlocked.withLock { $0 = true }
                }
                return [request]
            },
            isBlocked: { isBlocked.withLock { $0 } }
        )

        manager.backfillIfNeeded(accounts: [account])
        #expect(try storage.records(accountId: account.id).isEmpty)

        isBlocked.withLock { $0 = false }
        manager.backfillIfNeeded(accounts: [account])
        #expect(isBlocked.withLock { $0 })
        #expect(try storage.records(accountId: account.id).isEmpty)

        // a caller that can try again learns that nothing was stored
        #expect(throws: AccountSignerError.secretUnavailable) {
            try manager.store(accountId: account.id, requests: [request], values: [Data([1])])
        }
        #expect(try storage.records(accountId: account.id).isEmpty)

        blocksDuringDerivation.withLock { $0 = false }
        isBlocked.withLock { $0 = false }
        manager.backfillIfNeeded(accounts: [account])
        #expect(manager.fingerprint(account: account) != nil)
        #expect(manager.publicKey(account: account, key: request.key) != nil)
    }

    private enum SigningKey {
        static func compressed(_ privateKey: Data) throws -> Data {
            HDPrivateKey(privateKey: privateKey, chainCode: Data(), version: HDExtendedKeyVersion.xprv.rawValue).publicKey().raw
        }
    }
}

/// In the serialized suite that owns the defaults the managers write.
extension SecureStorageUnavailableTests {
    @Test func publicKeysFollowTheAccounts() throws {
        try Self.withPreservedDefaults {
            let env = try Env()
            let accountManager = try env.accountManager(passcodeManager: env.passcodeManager())
            let (publicKeyManager, storage) = try SigningFixture.publicKeyManager(accountExists: { [weak accountManager] id in accountManager?.allRecordIds.contains(id) ?? false })
            accountManager.publicKeyManager = publicKeyManager

            let accounts = (1 ... 3).map { SigningFixture.account(type: .evmPrivateKey(data: Data(repeating: $0, count: 32))) }
            try accountManager.save(accounts: accounts)
            for account in accounts {
                #expect(publicKeyManager.publicKey(account: account, key: CoreKeyRefs.secp256k1AccountKey) != nil)
            }

            accountManager.delete(account: accounts[0])
            #expect(try storage.records(accountId: accounts[0].id).isEmpty)
            #expect(try !storage.records(accountId: accounts[1].id).isEmpty)

            try accountManager.clear()
            #expect(try accounts.allSatisfy { try storage.records(accountId: $0.id).isEmpty })

            // a backfill that was still running does not bring the keys back
            publicKeyManager.backfillIfNeeded(accounts: accounts)
            #expect(try accounts.allSatisfy { try storage.records(accountId: $0.id).isEmpty })
        }
    }
}

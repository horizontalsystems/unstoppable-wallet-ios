import Foundation
import HdWalletKit

/// Reads the items `AccountStorage` wrote, at call time. It writes nothing and keeps nothing.
///
/// The strings and data the keychain returns are released after the call but not wiped: they are copies owned by
/// Security.framework and by the Swift runtime.
///
/// `@unchecked Sendable`: both storages are immutable references to thread-safe stores.
final class KeychainSecretSource: ISecretSource, @unchecked Sendable {
    private let keychainStorage: KeychainStorage
    private let recordStorage: AccountRecordStorage

    let requiresUserInteraction = false

    init(keychainStorage: KeychainStorage, recordStorage: AccountRecordStorage) {
        self.keychainStorage = keychainStorage
        self.recordStorage = recordStorage
    }

    func withSecret<T: Sendable>(
        accountId: String,
        purpose _: SecretPurpose,
        initiation _: SecretInitiation,
        _ body: (borrowing AccountSecret) throws -> T
    ) async throws -> T {
        try body(secret(accountId: accountId))
    }

    private func secret(accountId: String) throws -> AccountSecret {
        guard let record = try? recordStorage.record(id: accountId), let typeName = AccountStorage.TypeName(rawValue: record.type) else {
            throw AccountSignerError.secretUnavailable
        }

        func data(_ keyName: AccountStorage.KeyName) throws -> Data {
            let key = AccountStorage.secureKey(id: accountId, typeName: typeName, keyName: keyName)

            do {
                guard let data = try keychainStorage.readData(for: key) else {
                    throw AccountSignerError.secretUnavailable
                }
                return data
            } catch is KeychainReadError {
                throw AccountSignerError.secretUnavailable
            }
        }

        func string(_ keyName: AccountStorage.KeyName) throws -> String {
            guard let string = try String(data: data(keyName), encoding: .utf8) else {
                throw AccountSignerError.secretUnavailable
            }
            return string
        }

        func words() throws -> [String] {
            try string(.words).split(separator: ",").map { String($0) }
        }

        switch typeName {
        case .mnemonic:
            let words = try words()
            let salt = try string(.salt)
            let bip39Compliant = record.bip39Compliant ?? AccountStorage.bip39Compliant(words: words, salt: salt)
            return .mnemonic(words: words, salt: salt, bip39Compliant: bip39Compliant)
        case .evmPrivateKey:
            return try .evmPrivateKey(data: data(.data))
        case .trcPrivateKey:
            return try .trcPrivateKey(data: data(.data))
        case .stellarSecretKey:
            return try .stellarSecretKey(secretSeed: string(.data))
        case .hdExtendedKey:
            guard let key = try? HDExtendedKey.deserialize(data: data(.data)), case .private = key else {
                throw AccountSignerError.secretUnavailable
            }
            return .hdExtendedKey(key: key)
        case .moneroMnemonic:
            return try .moneroMnemonic(words: words(), passphrase: string(.salt))
        case .passkeyOwned, .evmAddress, .tronAddress, .tonAddress, .solanaAddress, .stellarAccount, .xrpAddress, .nearAddress, .thorChainAddress,
             .mayaChainAddress, .btcAddress, .moneroWatchAccount, .zcashViewingKey:
            throw AccountSignerError.secretUnavailable
        }
    }
}

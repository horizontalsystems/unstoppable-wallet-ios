import Foundation
import KeychainAccess
import Testing
@testable import WalletCore

/// The source reads what `AccountStorage` wrote.
struct KeychainSecretSourceTests {
    private let env: SecureStorageUnavailableTests.Env
    private let source: KeychainSecretSource

    init() throws {
        env = try SecureStorageUnavailableTests.Env()
        source = KeychainSecretSource(keychainStorage: env.keychain, recordStorage: env.recordStorage)
    }

    @Test func readsStoredSecrets() async throws {
        let mnemonic = SigningFixture.account(type: .mnemonic(words: SigningFixture.accentedWords, salt: "p\u{E1}ss, phrase", bip39Compliant: false))
        let privateKey = Data(repeating: 7, count: 32)
        let raw = SigningFixture.account(type: .evmPrivateKey(data: privateKey))
        try env.accountStorage.save(accounts: [mnemonic, raw])

        try await read(mnemonic) { secret in
            guard case let .mnemonic(words, salt, bip39Compliant) = copy secret else {
                Issue.record("not a mnemonic")
                return
            }
            #expect(words == SigningFixture.accentedWords)
            #expect(salt == "p\u{E1}ss, phrase")
            #expect(!bip39Compliant)
        }

        try await read(raw) { secret in
            guard case let .evmPrivateKey(data) = copy secret else {
                Issue.record("not an EVM private key")
                return
            }
            #expect(data == privateKey)
        }
    }

    @Test func unreadableSecretIsUnavailable() async throws {
        let account = SigningFixture.account(type: .evmPrivateKey(data: Data(repeating: 7, count: 32)))
        await #expect(throws: AccountSignerError.secretUnavailable) { try await read(account) { _ in } }

        try env.accountStorage.save(account: account)
        env.backend.readError = KeychainAccess.Status.interactionNotAllowed
        await #expect(throws: AccountSignerError.secretUnavailable) { try await read(account) { _ in } }

        env.backend.readError = nil
        try await read(account) { _ in }

        try env.backend.removeAll()
        await #expect(throws: AccountSignerError.secretUnavailable) { try await read(account) { _ in } }
    }

    private func read(_ account: Account, _ body: (borrowing AccountSecret) throws -> Void) async throws {
        try await source.withSecret(accountId: account.id, purpose: .export(.backup), initiation: .user, body)
    }
}

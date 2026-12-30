import CryptoKit
import Foundation
import NearKit
import Testing
@testable import WalletCore
@testable import WalletNear

/// The signer adapter of NearKit signs with the key the kit derived from the seed itself.
struct NearSignerAdapterTests {
    private static let words = Array(repeating: "abandon", count: 11) + ["about"]
    /// Composed characters: the standard and the non-standard seed of these words differ.
    private static let accentedWords = Array(repeating: "\u{E1}baco", count: 12)

    private static let accountTypes: [AccountType] = [
        .mnemonic(words: words, salt: "", bip39Compliant: true),
        .mnemonic(words: words, salt: "TREZOR", bip39Compliant: true),
        .mnemonic(words: accentedWords, salt: "", bip39Compliant: true),
        .mnemonic(words: accentedWords, salt: "", bip39Compliant: false),
    ]

    /// What NearKit asks to sign: a SHA-256, here of a NEP-413 message.
    private static func hash() throws -> Data {
        try MessagePayload(message: "Sign in", nonce: Data(repeating: 7, count: 32), recipient: "app.near").hash()
    }

    @Test(arguments: accountTypes)
    func publicKeyAndAddressMatchTheKit(accountType: AccountType) throws {
        let adapter = try NearSigningEnvironment(accountType: accountType).adapter()

        #expect(try adapter.publicKey == Self.kitPublicKey(accountType).data)
        #expect(try NearKit.Signer.address(publicKey: adapter.publicKey) == Self.kitPublicKey(accountType).implicitAccountId)
    }

    /// The implicit account of the test mnemonic in the near-api-js vectors of NearKit.
    @Test func addressOfTheTestMnemonic() throws {
        let adapter = try NearSigningEnvironment(accountType: Self.accountTypes[0]).adapter()

        #expect(try NearKit.Signer.address(publicKey: adapter.publicKey) == "5510e2b44cae6eb807e3e0e45d579dda058c274abcba15e5cb84636f5d1ee412")
    }

    /// Ed25519 signatures of CryptoKit are randomized, so they are verified with the key the kit derives.
    @Test(arguments: accountTypes)
    func signaturesVerifyForTheKeyOfTheKit(accountType: AccountType) async throws {
        let adapter = try NearSigningEnvironment(accountType: accountType).adapter()
        let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: Self.kitPublicKey(accountType).data)
        let hash = try Self.hash()

        let signature = try await adapter.sign(message: hash)

        #expect(signature.count == 64)
        #expect(publicKey.isValidSignature(signature, for: hash))
    }

    @Test func keyOfTheAccount() {
        #expect(NearKeyRefs.account == KeyRef(curve: .ed25519, source: .derived(path: [0x8000_002C, 0x8000_018D, 0x8000_0000], seed: .accountDefault)))

        let plugin = NearPlugin(fastNearApiKey: nil)
        #expect(plugin.publicKeyRequests(account: Self.account(Self.accountTypes[0])) == [PublicKeyRequest(key: NearKeyRefs.account, kind: .publicKey)])

        let others: [AccountType] = [
            .nearAddress(address: "alice.near"),
            .evmPrivateKey(data: Data(repeating: 0x11, count: 32)),
            .stellarSecretKey(secretSeed: "S"),
            .passkeyOwned(credentialID: Data([1])),
        ]
        for accountType in others {
            #expect(NearKeyRefs.key(accountType: accountType) == nil)
            #expect(plugin.publicKeyRequests(account: Self.account(accountType)).isEmpty)
        }
    }

    /// Whoever changes the stored public key chooses the address the app shows. Nothing is signed for it, whether the adapter
    /// was created before the change or after it.
    @Test func tamperedPublicKeyIsRefused() async throws {
        let env = try NearSigningEnvironment(accountType: Self.accountTypes[0])
        let foreign = try Self.kitPublicKey(Self.accountTypes[1]).data
        let hash = try Self.hash()

        let before = try env.adapter()
        try env.replaceStoredPublicKey(with: foreign)
        let after = try env.adapter()

        #expect(after.publicKey == foreign)

        for adapter in [before, after] {
            await #expect(throws: AccountSignerError.publicKeyMismatch) { try await adapter.sign(message: hash) }
        }
    }

    /// Nothing is derived from the account while its public key is missing: the key is read from the signer, once.
    @Test func missingPublicKeyIsLoaded() async throws {
        let env = try NearSigningEnvironment(accountType: Self.accountTypes[0], isBackfilled: false)

        await confirmation { stored in
            let (stream, continuation) = AsyncStream.makeStream(of: Void.self)

            #expect(throws: AccountSigningKeys.KeyError.notStored) {
                try env.signingKey {
                    stored()
                    continuation.finish()
                }
            }

            for await _ in stream {}
        }

        #expect(try env.adapter().publicKey == Self.kitPublicKey(Self.accountTypes[0]).data)
    }

    @Test func watchAccountHasNoSigner() throws {
        let env = try NearSigningEnvironment(accountType: .nearAddress(address: "alice.near"))

        #expect(env.signerProvider.signer(for: env.account) == nil)
        #expect(throws: AccountSigningKeys.KeyError.noSigner) { try env.signingKey() }
    }

    private static func kitPublicKey(_ accountType: AccountType) throws -> NearKit.PublicKey {
        try NearKit.Signer.publicKey(seed: #require(accountType.mnemonicSeed))
    }

    private static func account(_ type: AccountType) -> Account {
        Account(id: "a", level: 0, name: "Test", type: type, origin: .restored, backedUp: true, fileBackedUp: false)
    }
}

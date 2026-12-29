import CryptoKit
import Foundation
import SolanaKit
import Testing
@testable import WalletCore
@testable import WalletSolana

/// The signer adapter of SolanaKit signs with the key the kit derived from the seed itself.
struct SolanaSignerAdapterTests {
    private static let words = Array(repeating: "abandon", count: 11) + ["about"]
    /// Composed characters: the standard and the non-standard seed of these words differ.
    private static let accentedWords = Array(repeating: "\u{E1}baco", count: 12)

    private static let accountTypes: [AccountType] = [
        .mnemonic(words: words, salt: "", bip39Compliant: true),
        .mnemonic(words: words, salt: "TREZOR", bip39Compliant: true),
        .mnemonic(words: accentedWords, salt: "", bip39Compliant: true),
        .mnemonic(words: accentedWords, salt: "", bip39Compliant: false),
    ]

    private static let messages = [Data("Sign in".utf8), Data([0x80, 0x01, 0x00, 0x01]), Data(repeating: 0xAB, count: 300)]

    @Test(arguments: accountTypes)
    func publicKeyAndAddressMatchTheKit(accountType: AccountType) throws {
        let adapter = try SolanaSigningEnvironment(accountType: accountType).adapter()
        let old = try Self.oldSigner(accountType)

        #expect(adapter.publicKey == old.publicKey)
        #expect(try SolanaKit.Signer.address(publicKey: adapter.publicKey) == old.address)
    }

    /// The published address of the test mnemonic.
    @Test func addressOfTheTestMnemonic() throws {
        let adapter = try SolanaSigningEnvironment(accountType: Self.accountTypes[0]).adapter()

        #expect(try SolanaKit.Signer.address(publicKey: adapter.publicKey).base58 == "HAgk14JpMQLgt6rVgv7cBQFJWFto5Dqxi472uT3DKpqk")
    }

    /// Ed25519 signatures of CryptoKit are randomized, so they are verified with the key of the kit's own signer.
    @Test(arguments: accountTypes)
    func signaturesVerifyForTheKeyOfTheKit(accountType: AccountType) async throws {
        let adapter = try SolanaSigningEnvironment(accountType: accountType).adapter()
        let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: Self.oldSigner(accountType).publicKey)

        for message in Self.messages {
            let signature = try await adapter.sign(message: message)

            #expect(signature.count == 64)
            #expect(publicKey.isValidSignature(signature, for: message))
        }
    }

    /// The kit checks the signature of an off-chain message against the public key of the adapter.
    @Test func kitAcceptsTheSignatureOfAMessage() async throws {
        let adapter = try SolanaSigningEnvironment(accountType: Self.accountTypes[0]).adapter(purpose: .message)
        let message = Data("Sign in to Solana dApp".utf8)

        let signature = try await SolanaKit.Kit.sign(message: message, signer: adapter)

        #expect(try Curve25519.Signing.PublicKey(rawRepresentation: adapter.publicKey).isValidSignature(signature, for: message))
    }

    @Test func keyOfTheAccount() {
        #expect(SolanaKeyRefs.account == KeyRef(curve: .ed25519, source: .derived(path: [0x8000_002C, 0x8000_01F5, 0x8000_0000, 0x8000_0000], seed: .accountDefault)))

        let plugin = SolanaPlugin(alchemyApiKeys: [], jupiterApiKey: nil)
        let mnemonic = Account(id: "a", level: 0, name: "Test", type: Self.accountTypes[0], origin: .restored, backedUp: true, fileBackedUp: false)
        #expect(plugin.publicKeyRequests(account: mnemonic) == [PublicKeyRequest(key: SolanaKeyRefs.account, kind: .publicKey)])

        let others: [AccountType] = [
            .solanaAddress(address: SolanaRawSigningFixtures.ours),
            .evmPrivateKey(data: Data(repeating: 0x11, count: 32)),
            .stellarSecretKey(secretSeed: "S"),
            .passkeyOwned(credentialID: Data([1])),
        ]
        for accountType in others {
            let account = Account(id: "b", level: 0, name: "Test", type: accountType, origin: .restored, backedUp: true, fileBackedUp: false)

            #expect(SolanaKeyRefs.key(accountType: accountType) == nil)
            #expect(plugin.publicKeyRequests(account: account).isEmpty)
        }
    }

    /// Whoever changes the stored public key chooses the address the app shows. Nothing is signed for it, whether the adapter
    /// was created before the change or after it.
    @Test func tamperedPublicKeyIsRefused() async throws {
        let env = try SolanaSigningEnvironment(accountType: Self.accountTypes[0])
        let foreign = try SolanaKit.Signer.instance(seed: SolanaRawSigningFixtures.foreignSeed).publicKey

        let before = try env.adapter()
        try env.replaceStoredPublicKey(with: foreign)
        let after = try env.adapter()

        #expect(after.publicKey == foreign)

        for adapter in [before, after] {
            await #expect(throws: AccountSignerError.publicKeyMismatch) { try await adapter.sign(message: Self.messages[0]) }
        }
    }

    /// Nothing is derived from the account while its public key is missing: the key is read from the signer, once.
    @Test func missingPublicKeyIsLoaded() async throws {
        let env = try SolanaSigningEnvironment(accountType: Self.accountTypes[0], isBackfilled: false)

        try await confirmation { stored in
            let (stream, continuation) = AsyncStream.makeStream(of: Void.self)

            #expect(throws: AccountSigningKeys.KeyError.notStored) {
                try env.signingKey {
                    stored()
                    continuation.finish()
                }
            }

            for await _ in stream {}
        }

        #expect(try env.adapter().publicKey == Self.oldSigner(Self.accountTypes[0]).publicKey)
    }

    @Test func watchAccountHasNoSigner() throws {
        let env = try SolanaSigningEnvironment(accountType: .solanaAddress(address: SolanaRawSigningFixtures.ours))

        #expect(env.signerProvider.signer(for: env.account) == nil)
        #expect(throws: AccountSigningKeys.KeyError.noSigner) { try env.signingKey() }
    }

    private static func oldSigner(_ accountType: AccountType) throws -> SolanaKit.Signer {
        try SolanaKit.Signer.instance(seed: #require(accountType.mnemonicSeed))
    }
}

import Foundation
import Testing
@testable import WalletCore
@testable import WalletXrp
import XrpKit

/// The signer adapter of XrpKit signs with the key the kit derived from the seed itself.
struct XrpSignerAdapterTests {
    private static let words = Array(repeating: "abandon", count: 11) + ["about"]
    /// Composed characters: the standard and the non-standard seed of these words differ.
    private static let accentedWords = Array(repeating: "\u{E1}baco", count: 12)

    private static let accountTypes: [AccountType] = [
        .mnemonic(words: words, salt: "", bip39Compliant: true),
        .mnemonic(words: words, salt: "TREZOR", bip39Compliant: true),
        .mnemonic(words: accentedWords, salt: "", bip39Compliant: true),
        .mnemonic(words: accentedWords, salt: "", bip39Compliant: false),
    ]

    /// XrpKit asks to sign a 32-byte SHA-512Half.
    private static let digest = Data(repeating: 7, count: 32)

    @Test(arguments: accountTypes)
    func publicKeyAndAddressMatchTheKit(accountType: AccountType) throws {
        let adapter = try XrpSigningEnvironment(accountType: accountType).adapter()

        #expect(try adapter.publicKey == Self.kitSigner(accountType).publicKey)
        #expect(try XrpKit.Signer.address(publicKey: adapter.publicKey) == XrpKit.Signer.address(seed: #require(accountType.mnemonicSeed)))
    }

    /// The first XRP address of the test mnemonic, as other wallets derive it.
    @Test func addressOfTheTestMnemonic() throws {
        let adapter = try XrpSigningEnvironment(accountType: Self.accountTypes[0]).adapter()

        #expect(try XrpKit.Signer.address(publicKey: adapter.publicKey) == "rHsMGQEkVNJmpGWs8XUBoTBiAAbwxZN5v3")
    }

    /// ECDSA nonces are deterministic (RFC 6979), so the signature is the one the kit made itself.
    @Test(arguments: accountTypes)
    func signaturesMatchTheKit(accountType: AccountType) async throws {
        let adapter = try XrpSigningEnvironment(accountType: accountType).adapter()

        let signature = try await adapter.sign(digest: Self.digest)

        #expect(signature.count == 64)
        #expect(try await signature == Self.kitSigner(accountType).sign(digest: Self.digest))
    }

    @Test func keyOfTheAccount() {
        #expect(XrpKeyRefs.account == KeyRef(curve: .secp256k1, source: .derived(path: [0x8000_002C, 0x8000_0090, 0x8000_0000, 0, 0], seed: .accountDefault)))

        let plugin = XrpPlugin()
        #expect(plugin.publicKeyRequests(account: Self.account(Self.accountTypes[0])) == [PublicKeyRequest(key: XrpKeyRefs.account, kind: .publicKey)])

        let others: [AccountType] = [
            .xrpAddress(address: "rHb9CJAWyB4rj91VRWn96DkukG4bwdtyTh"),
            .evmPrivateKey(data: Data(repeating: 0x11, count: 32)),
            .stellarSecretKey(secretSeed: "S"),
            .passkeyOwned(credentialID: Data([1])),
        ]
        for accountType in others {
            #expect(XrpKeyRefs.key(accountType: accountType) == nil)
            #expect(plugin.publicKeyRequests(account: Self.account(accountType)).isEmpty)
        }
    }

    /// Whoever changes the stored public key chooses the address the app shows. Nothing is signed for it, whether the adapter
    /// was created before the change or after it.
    @Test func tamperedPublicKeyIsRefused() async throws {
        let env = try XrpSigningEnvironment(accountType: Self.accountTypes[0])
        let foreign = try Self.kitSigner(Self.accountTypes[1]).publicKey

        let before = try env.adapter()
        try env.replaceStoredPublicKey(with: foreign)
        let after = try env.adapter()

        #expect(after.publicKey == foreign)

        for adapter in [before, after] {
            await #expect(throws: AccountSignerError.publicKeyMismatch) { try await adapter.sign(digest: Self.digest) }
        }
    }

    /// Nothing is derived from the account while its public key is missing: the key is read from the signer, once.
    @Test func missingPublicKeyIsLoaded() async throws {
        let env = try XrpSigningEnvironment(accountType: Self.accountTypes[0], isBackfilled: false)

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

        #expect(try env.adapter().publicKey == Self.kitSigner(Self.accountTypes[0]).publicKey)
    }

    @Test func watchAccountHasNoSigner() throws {
        let env = try XrpSigningEnvironment(accountType: .xrpAddress(address: "rHb9CJAWyB4rj91VRWn96DkukG4bwdtyTh"))

        #expect(env.signerProvider.signer(for: env.account) == nil)
        #expect(throws: AccountSigningKeys.KeyError.noSigner) { try env.signingKey() }
    }

    /// The errors the send screen knows pass unchanged; any other one can carry the account id and is replaced.
    @Test func signerFailures() async throws {
        await #expect(throws: AccountSignerError.secretUnavailable) {
            try await Self.failingAdapter(AccountSignerError.secretUnavailable).sign(digest: Self.digest)
        }
        await #expect(throws: CancellationError.self) {
            try await Self.failingAdapter(CancellationError()).sign(digest: Self.digest)
        }
        await #expect(throws: XrpSignerAdapter.SigningError.signingFailed) {
            try await Self.failingAdapter(URLError(.unknown)).sign(digest: Self.digest)
        }
    }

    private static func kitSigner(_ accountType: AccountType) throws -> XrpKit.Signer {
        try XrpKit.Signer.instance(seed: #require(accountType.mnemonicSeed))
    }

    private static func failingAdapter(_ error: Error) -> XrpSignerAdapter {
        let signingKey = SigningKey(signer: FailingAccountSigner(error: error), key: XrpKeyRefs.account, publicKey: Data(repeating: 2, count: 33), accountId: "a", blockchainUid: "xrp")
        return XrpSignerAdapter(signingKey: signingKey, purpose: .transaction)
    }

    private static func account(_ type: AccountType) -> Account {
        Account(id: "a", level: 0, name: "Test", type: type, origin: .restored, backedUp: true, fileBackedUp: false)
    }
}

extension XrpSignerAdapterTests {
    private struct FailingAccountSigner: IAccountSigner {
        let error: Error
        let capabilities = SignerCapabilities(requiresUserInteraction: false)

        func publicKeys(for _: [PublicKeyRequest], context _: SigningContext, initiation _: SecretInitiation) async throws -> [Data] {
            fatalError("not read in these tests")
        }

        func sign(_: [SigningRequest], context _: SigningContext) async throws -> [Data] {
            throw error
        }
    }
}

import Foundation
import HsCryptoKit
import Testing
import ThorChainKit
@testable import WalletCore
@testable import WalletThorChain

/// The signer adapter of ThorChainKit signs with the key the kit derived from the seed itself.
struct ThorChainSignerAdapterTests {
    private static let words = Array(repeating: "abandon", count: 11) + ["about"]
    /// Composed characters: the standard and the non-standard seed of these words differ.
    private static let accentedWords = Array(repeating: "\u{E1}baco", count: 12)

    private static let accountTypes: [AccountType] = [
        .mnemonic(words: words, salt: "", bip39Compliant: true),
        .mnemonic(words: words, salt: "TREZOR", bip39Compliant: true),
        .mnemonic(words: accentedWords, salt: "", bip39Compliant: true),
        .mnemonic(words: accentedWords, salt: "", bip39Compliant: false),
    ]

    private static let digests = (0 ..< 16).map { Crypto.sha256(Data([UInt8($0)])) }

    @Test(arguments: accountTypes)
    func publicKeyAndAddressesMatchTheKit(accountType: AccountType) throws {
        let account = Self.account(accountType)
        let env = try ThorChainSigningEnvironment(accounts: [account])
        let seed = try #require(accountType.mnemonicSeed)

        #expect(try env.adapter(account: account).compressedPublicKey == Self.kitSigner(accountType).compressedPublicKey)

        for network in [ThorChainKit.Network.mainnet, .mayaMainnet] {
            let manager = ThorChainKitManager(
                endpointProvider: ThorChainEndpointConfigurationProvider(), appLabel: "tests", network: network, signingKeyProvider: env.signingKeyProvider
            )
            #expect(try manager.address(account: account) == ThorChainKit.Signer.address(seed: seed, network: network))
        }
    }

    /// Deterministic, so the bytes are compared: 64 bytes with a low `s`, as the kit's own signer makes them.
    @Test(arguments: accountTypes)
    func signaturesMatchTheKit(accountType: AccountType) async throws {
        let account = Self.account(accountType)
        let adapter = try ThorChainSigningEnvironment(accounts: [account]).adapter(account: account)
        let kitSigner = try Self.kitSigner(accountType)

        for digest in Self.digests {
            let signature = try await adapter.sign(digest: digest)

            #expect(signature.count == 64)
            #expect(try await signature == kitSigner.sign(digest: digest))
        }
    }

    @Test func keyOfTheAccount() {
        #expect(ThorChainKeyRefs.account == KeyRef(curve: .secp256k1, source: .derived(path: [0x8000_002C, 0x8000_03A3, 0x8000_0000, 0, 0], seed: .accountDefault)))

        let plugin = ThorChainPlugin()
        #expect(plugin.publicKeyRequests(account: Self.account(Self.accountTypes[0])) == [PublicKeyRequest(key: ThorChainKeyRefs.account, kind: .publicKey)])

        let others: [AccountType] = [
            .thorChainAddress(address: "thor1le9eykyndunax8k24w8fykd8ndx35w2h27c008"),
            .mayaChainAddress(address: "maya1le9eykyndunax8k24w8fykd8ndx35w2h2fxreh"),
            .evmPrivateKey(data: Data(repeating: 0x11, count: 32)),
            .passkeyOwned(credentialID: Data([1])),
            // its key is known to everyone
            .mnemonic(words: [], salt: "", bip39Compliant: true),
            .mnemonic(words: [], salt: "", bip39Compliant: false),
        ]
        for accountType in others {
            #expect(ThorChainKeyRefs.key(accountType: accountType) == nil)
            #expect(plugin.publicKeyRequests(account: Self.account(accountType)).isEmpty)
        }
    }

    /// Whoever changes the stored public key chooses the address the app shows. Nothing is signed for it, whether the adapter
    /// was created before the change or after it.
    @Test func tamperedPublicKeyIsRefused() async throws {
        let account = Self.account(Self.accountTypes[0])
        let env = try ThorChainSigningEnvironment(accounts: [account])
        let foreign = try Self.kitSigner(Self.accountTypes[1]).compressedPublicKey

        let before = try env.adapter(account: account)
        try env.replaceStoredPublicKey(account: account, with: foreign)
        let after = try env.adapter(account: account)

        #expect(after.compressedPublicKey == foreign)

        for adapter in [before, after] {
            await #expect(throws: AccountSignerError.publicKeyMismatch) { try await adapter.sign(digest: Self.digests[0]) }
        }
    }

    /// Nothing is derived from the account while its public key is missing: the key is read from the signer, once.
    @Test func missingPublicKeyIsLoaded() async throws {
        let account = Self.account(Self.accountTypes[0])
        let env = try ThorChainSigningEnvironment(accounts: [account], isBackfilled: false)

        await confirmation { stored in
            let (stream, continuation) = AsyncStream.makeStream(of: Void.self)

            #expect(throws: AccountSigningKeys.KeyError.notStored) {
                try env.signingKey(account: account) {
                    stored()
                    continuation.finish()
                }
            }

            for await _ in stream {}
        }

        #expect(try env.adapter(account: account).compressedPublicKey == Self.kitSigner(Self.accountTypes[0]).compressedPublicKey)
    }

    @Test func errorsOfTheSignerCarryNoUnderlyingError() async {
        await #expect(throws: CancellationError.self) { try await Self.failingAdapter(CancellationError()).sign(digest: Self.digests[0]) }
        await #expect(throws: AccountSignerError.secretUnavailable) { try await Self.failingAdapter(AccountSignerError.secretUnavailable).sign(digest: Self.digests[0]) }
        await #expect(throws: ThorChainSignerAdapter.SigningError.signingFailed) { try await Self.failingAdapter(URLError(.unknown)).sign(digest: Self.digests[0]) }
    }

    private static func failingAdapter(_ error: Error) -> ThorChainSignerAdapter {
        ThorChainSignerAdapter(
            signingKey: SigningKey(signer: FailingSigner(error: error), key: ThorChainKeyRefs.account, publicKey: Data(), accountId: "a", blockchainUid: "thorchain"),
            purpose: .transaction
        )
    }

    private static func kitSigner(_ accountType: AccountType) throws -> ThorChainKit.Signer {
        try ThorChainKit.Signer.instance(seed: #require(accountType.mnemonicSeed))
    }

    private static func account(_ type: AccountType) -> Account {
        Account(id: "a", level: 0, name: "Test", type: type, origin: .restored, backedUp: true, fileBackedUp: false)
    }
}

private struct FailingSigner: IAccountSigner {
    let error: Error
    let capabilities = SignerCapabilities(requiresUserInteraction: false)

    func publicKeys(for _: [PublicKeyRequest], context _: SigningContext, initiation _: SecretInitiation) async throws -> [Data] {
        throw error
    }

    func sign(_: [SigningRequest], context _: SigningContext) async throws -> [Data] {
        throw error
    }
}

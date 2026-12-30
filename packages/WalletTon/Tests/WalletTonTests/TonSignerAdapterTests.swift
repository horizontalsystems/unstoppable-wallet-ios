import CryptoKit
import Foundation
import HdWalletKit
import Testing
import TonKit
import TonSwift
import TweetNacl
@testable import WalletCore
@testable import WalletTon

/// The signer adapter of TonKit signs with the key the package derived from the seed itself before the account signer.
struct TonSignerAdapterTests {
    private static let words = Array(repeating: "abandon", count: 11) + ["about"]
    /// Composed characters: the standard and the non-standard seed of these words differ.
    private static let accentedWords = Array(repeating: "\u{E1}baco", count: 12)

    private static let accountTypes: [AccountType] = [
        .mnemonic(words: words, salt: "", bip39Compliant: true),
        .mnemonic(words: words, salt: "TREZOR", bip39Compliant: true),
        .mnemonic(words: accentedWords, salt: "", bip39Compliant: true),
        .mnemonic(words: accentedWords, salt: "", bip39Compliant: false),
    ]

    /// What a TON wallet signs, for a transfer to the wallet itself.
    private static func transfer(contract: WalletContract) throws -> WalletTransfer {
        let message = try MessageRelaxed.internal(to: contract.address(), value: 1_000_000, bounce: false, textPayload: "memo")

        return try contract.createTransfer(
            args: WalletTransferData(seqno: 7, messages: [message], sendMode: .walletDefault(), timeout: 1_000_300),
            messageType: .ext
        )
    }

    @Test(arguments: accountTypes)
    func publicKeyAndAddressMatchTheOldPath(accountType: AccountType) throws {
        let adapter = try TonSigningEnvironment(accountType: accountType).adapter()
        let old = try Self.oldKeyPair(accountType)

        #expect(adapter.publicKey == old.publicKey)
        #expect(try TonKit.Kit.address(publicKey: adapter.publicKey) == TonKitManager.contract(publicKey: old.publicKey).address())
    }

    /// The V4R2 wallet of the test mnemonic at m/44'/607'/0', computed outside the app and the kit.
    @Test func addressOfTheTestMnemonic() throws {
        let adapter = try TonSigningEnvironment(accountType: Self.accountTypes[0]).adapter()
        let address = try TonKitManager.contract(publicKey: adapter.publicKey).address()

        #expect(adapter.publicKey.map { String(format: "%02x", $0) }.joined() == "7952e94118f34607c75e23258dd9220d66ccac5a3ee074125c25068e8107bfbf")
        #expect(address.toRaw() == "0:335996ba9cce6625ebfdd7019ced50927c1a08b1846a289a55efc37c01d77df9")
        #expect(address.toString(testOnly: false, bounceable: false) == "UQAzWZa6nM5mJev91wGc7VCSfBoIsYRqKJpV78N8Add9-RKY")
    }

    /// Ed25519 signatures of CryptoKit are randomized, so the signature is not compared with the old one: both are verified
    /// with the same key over the same bytes.
    @Test(arguments: accountTypes)
    func signaturesVerifyForTheOldKey(accountType: AccountType) async throws {
        let adapter = try TonSigningEnvironment(accountType: accountType).adapter()
        let old = try Self.oldKeyPair(accountType)
        let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: old.publicKey)
        let transfer = try Self.transfer(contract: TonKitManager.contract(publicKey: adapter.publicKey))
        let hash = try transfer.signingMessage.endCell().hash()

        let signature = try await adapter.sign(message: hash)
        let oldSignature = try transfer.signMessage(signer: WalletTransferSecretKeySigner(secretKey: old.secretKey))

        #expect(signature.count == 64)
        #expect(publicKey.isValidSignature(signature, for: hash))
        #expect(publicKey.isValidSignature(oldSignature, for: hash))
    }

    @Test func keyOfTheAccount() {
        #expect(TonKeyRefs.account == KeyRef(curve: .ed25519, source: .derived(path: [0x8000_002C, 0x8000_025F, 0x8000_0000], seed: .accountDefault)))

        let plugin = TonPlugin()
        #expect(plugin.publicKeyRequests(account: Self.account(Self.accountTypes[0])) == [PublicKeyRequest(key: TonKeyRefs.account, kind: .publicKey)])

        let others: [AccountType] = [
            .tonAddress(address: "0:335996ba9cce6625ebfdd7019ced50927c1a08b1846a289a55efc37c01d77df9"),
            .evmPrivateKey(data: Data(repeating: 0x11, count: 32)),
            .stellarSecretKey(secretSeed: "S"),
            .passkeyOwned(credentialID: Data([1])),
        ]
        for accountType in others {
            #expect(TonKeyRefs.key(accountType: accountType) == nil)
            #expect(plugin.publicKeyRequests(account: Self.account(accountType)).isEmpty)
        }
    }

    /// Whoever changes the stored public key chooses the address the app shows. Nothing is signed for it, whether the adapter
    /// was created before the change or after it.
    @Test func tamperedPublicKeyIsRefused() async throws {
        let env = try TonSigningEnvironment(accountType: Self.accountTypes[0])
        let foreign = try Self.oldKeyPair(Self.accountTypes[1]).publicKey
        let hash = Data(repeating: 0xAB, count: 32)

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
        let env = try TonSigningEnvironment(accountType: Self.accountTypes[0], isBackfilled: false)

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

        #expect(try env.adapter().publicKey == Self.oldKeyPair(Self.accountTypes[0]).publicKey)
    }

    @Test func watchAccountHasNoSigner() throws {
        let env = try TonSigningEnvironment(accountType: .tonAddress(address: "0:335996ba9cce6625ebfdd7019ced50927c1a08b1846a289a55efc37c01d77df9"))

        #expect(env.signerProvider.signer(for: env.account) == nil)
        #expect(throws: AccountSigningKeys.KeyError.noSigner) { try env.signingKey() }
    }

    /// As `TonKitManager` derived the key pair before the account signer.
    private static func oldKeyPair(_ accountType: AccountType) throws -> (publicKey: Data, secretKey: Data) {
        let hdWallet = try HDWallet(seed: #require(accountType.mnemonicSeed), coinType: 607, xPrivKey: 0, curve: .ed25519)
        return try TweetNacl.NaclSign.KeyPair.keyPair(fromSeed: Data(hdWallet.privateKey(account: 0).raw))
    }

    private static func account(_ type: AccountType) -> WalletCore.Account {
        WalletCore.Account(id: "a", level: 0, name: "Test", type: type, origin: .restored, backedUp: true, fileBackedUp: false)
    }
}

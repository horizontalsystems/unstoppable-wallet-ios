import Foundation
import StellarKit
import stellarsdk
import Testing
@testable import WalletCore
@testable import WalletStellar

/// The signer adapter of StellarKit signs with the key the Stellar SDK derived from the secret itself.
struct StellarSignerAdapterTests {
    private static let words = Array(repeating: "abandon", count: 11) + ["about"]
    /// Composed characters: the standard and the non-standard seed of these words differ. Stellar always uses the standard one.
    private static let accentedWords = Array(repeating: "\u{E1}baco", count: 12)
    /// SEP-5 test 1: the words, and the secret seed and the account id of their first account.
    private static let sep5Words = "illness spike retreat truth genius clock brain pass fit cave bargain toe".split(separator: " ").map(String.init)
    private static let sep5SecretSeed = "SBGWSG6BTNCKCOB3DIFBGCVMUPQFYPA2G4O34RMTB343OYPXU5DJDVMN"
    private static let sep5AccountId = "GDRXE2BQUC3AZNPVFSCEZ76NJ3WWL25FYFK6RGZGIEKWE4SOOHSUJUJ6"

    private static let accountTypes: [AccountType] = [
        .mnemonic(words: words, salt: "", bip39Compliant: true),
        .mnemonic(words: words, salt: "TREZOR", bip39Compliant: true),
        .mnemonic(words: accentedWords, salt: "", bip39Compliant: true),
        .mnemonic(words: accentedWords, salt: "", bip39Compliant: false),
        .mnemonic(words: accentedWords, salt: "p\u{E1}ss", bip39Compliant: false),
        .stellarSecretKey(secretSeed: sep5SecretSeed),
    ]

    private static let hash = Data((0 ..< 32).map { UInt8($0) })

    @Test(arguments: accountTypes)
    func publicKeyAndAccountIdMatchTheSdk(accountType: AccountType) throws {
        let adapter = try StellarSigningEnvironment(accountType: accountType).adapter()
        let old = try Self.oldKeyPair(accountType)

        #expect(adapter.publicKey == Data(old.publicKey.bytes))
        #expect(try StellarKit.Kit.accountId(publicKey: adapter.publicKey) == old.accountId)
    }

    @Test(arguments: [AccountType.mnemonic(words: sep5Words, salt: "", bip39Compliant: true), .stellarSecretKey(secretSeed: sep5SecretSeed)])
    func accountIdOfTheSep5Vector(accountType: AccountType) throws {
        let adapter = try StellarSigningEnvironment(accountType: accountType).adapter()

        #expect(try StellarKit.Kit.accountId(publicKey: adapter.publicKey) == Self.sep5AccountId)
    }

    /// Ed25519 signatures of CryptoKit are randomized, so they are verified with the key of the SDK.
    @Test(arguments: accountTypes)
    func signaturesVerifyForTheKeyOfTheSdk(accountType: AccountType) async throws {
        let adapter = try StellarSigningEnvironment(accountType: accountType).adapter()

        let signature = try await adapter.sign(hash: Self.hash)

        #expect(signature.count == 64)
        #expect(try Self.oldKeyPair(accountType).verify(signature: [UInt8](signature), message: [UInt8](Self.hash)))
    }

    /// The kit adds the signature of the adapter to a server-built or dApp envelope.
    @Test func kitSignsAnEnvelopeWithTheAdapter() async throws {
        let adapter = try StellarSigningEnvironment(accountType: Self.accountTypes[0]).adapter(purpose: .walletConnect)

        let signedXdr = try await StellarKit.Kit.sign(transactionEnvelope: WCStellarFixtures.envelope().xdr, signer: adapter)

        let transaction = try stellarsdk.Transaction(envelopeXdr: signedXdr)
        let hash = try transaction.getTransactionHashData(network: .public)
        let signatures = transaction.transactionXDR.signatures
        #expect(signatures.count == 1)
        let signature = try #require(signatures.first)
        #expect(signature.hint.wrapped == Data(adapter.publicKey.suffix(4)))
        #expect(try Self.oldKeyPair(Self.accountTypes[0]).verify(signature: [UInt8](signature.signature), message: [UInt8](hash)))
    }

    @Test func keyOfTheAccount() {
        #expect(StellarKeyRefs.mnemonicAccount == KeyRef(curve: .ed25519, source: .derived(path: [0x8000_002C, 0x8000_0094, 0x8000_0000], seed: .bip39Standard)))
        #expect(StellarKeyRefs.secretKeyAccount == KeyRef(curve: .ed25519, source: .accountKey))

        let plugin = StellarPlugin()
        #expect(plugin.publicKeyRequests(account: Self.account(Self.accountTypes[0])) == [PublicKeyRequest(key: StellarKeyRefs.mnemonicAccount, kind: .publicKey)])
        #expect(plugin.publicKeyRequests(account: Self.account(.stellarSecretKey(secretSeed: Self.sep5SecretSeed))) == [PublicKeyRequest(key: StellarKeyRefs.secretKeyAccount, kind: .publicKey)])

        let others: [AccountType] = [
            .stellarAccount(accountId: Self.sep5AccountId),
            .evmPrivateKey(data: Data(repeating: 0x11, count: 32)),
            .passkeyOwned(credentialID: Data([1])),
        ]
        for accountType in others {
            #expect(StellarKeyRefs.key(accountType: accountType) == nil)
            #expect(plugin.publicKeyRequests(account: Self.account(accountType)).isEmpty)
        }
    }

    /// Whoever changes the stored public key chooses the address the app shows. Nothing is signed for it, whether the adapter
    /// was created before the change or after it.
    @Test func tamperedPublicKeyIsRefused() async throws {
        let env = try StellarSigningEnvironment(accountType: Self.accountTypes[0])
        let foreign = try Data(Self.oldKeyPair(Self.accountTypes[1]).publicKey.bytes)

        let before = try env.adapter()
        try env.replaceStoredPublicKey(with: foreign)
        let after = try env.adapter()

        #expect(after.publicKey == foreign)

        for adapter in [before, after] {
            await #expect(throws: AccountSignerError.publicKeyMismatch) { try await adapter.sign(hash: Self.hash) }
        }
    }

    /// Errors of the signer and a cancellation pass; any other error is dropped, since its text can carry the account id.
    @Test func otherSignerErrorsAreReplaced() async {
        await #expect(throws: AccountSignerError.secretUnavailable) { try await Self.failingAdapter(AccountSignerError.secretUnavailable).sign(hash: Self.hash) }
        await #expect(throws: CancellationError.self) { try await Self.failingAdapter(CancellationError()).sign(hash: Self.hash) }
        await #expect(throws: StellarSignerAdapter.SigningError.signingFailed) { try await Self.failingAdapter(URLError(.unknown)).sign(hash: Self.hash) }
    }

    /// A WalletConnect request that expires while the signer works: the check runs once the signature is there, and the kit
    /// rethrows its error with nothing returned to broadcast.
    @Test func expiredRequestStopsTheKitAfterTheSignature() async throws {
        let signer = RecordingSigner()
        let checked = WCStellarCheckedSigner(signer: signer) {
            if signer.isFinished {
                throw WCRequest.RequestError.expired
            }
        }

        await #expect(throws: WCRequest.RequestError.expired) {
            try await StellarKit.Kit.sign(transactionEnvelope: WCStellarFixtures.envelope().xdr, signer: checked)
        }
        #expect(signer.isFinished)
    }
}

extension StellarSignerAdapterTests {
    private static func oldKeyPair(_ accountType: AccountType) throws -> KeyPair {
        let secret = try #require(AccountSecret(accountType: accountType))
        return try KeyPair(secretSeed: #require(StellarKitManager.secretSeed(secret: secret)))
    }

    private static func account(_ type: AccountType) -> WalletCore.Account {
        WalletCore.Account(id: "a", level: 0, name: "Test", type: type, origin: .restored, backedUp: true, fileBackedUp: false)
    }

    private static func failingAdapter(_ error: any Error) -> StellarSignerAdapter {
        let signingKey = SigningKey(signer: FailingAccountSigner(error: error), key: StellarKeyRefs.mnemonicAccount, publicKey: Data(repeating: 1, count: 32), accountId: "a", blockchainUid: "stellar")
        return StellarSignerAdapter(signingKey: signingKey, purpose: .transaction)
    }

    private struct FailingAccountSigner: IAccountSigner {
        let error: any Error
        let capabilities = SignerCapabilities(requiresUserInteraction: false)

        func publicKeys(for _: [PublicKeyRequest], context _: SigningContext, initiation _: SecretInitiation) async throws -> [Data] {
            fatalError("not read in these tests")
        }

        func sign(_: [SigningRequest], context _: SigningContext) async throws -> [Data] {
            throw error
        }
    }

    /// Records that it signed.
    private final class RecordingSigner: StellarKit.ISigner, @unchecked Sendable {
        private let lock = NSLock()
        private var finished = false

        var isFinished: Bool {
            lock.withLock { finished }
        }

        let publicKey = Data(repeating: 1, count: 32)

        func sign(hash _: Data) async throws -> Data {
            lock.withLock { finished = true }
            return Data(repeating: 2, count: 64)
        }
    }
}

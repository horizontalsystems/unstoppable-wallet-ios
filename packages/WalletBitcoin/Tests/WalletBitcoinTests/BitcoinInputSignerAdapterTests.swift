@testable import BitcoinCore
import Foundation
import HdWalletKit
import HsCryptoKit
import Testing
@testable import WalletBitcoin
import WalletCore

/// The signer adapter signs the inputs as a kit that holds the seed does. The signatures are checked with the validator that
/// BitcoinCore applies to them before it stores a transaction: it refuses a wrong length, a high `s` and a wrong key.
struct BitcoinInputSignerAdapterTests {
    /// The inputs of one transaction: accounts 0 and 1, receive and change.
    private static let paths: [(account: Int, chain: HDWallet.Chain, index: Int)] = [(0, .external, 0), (1, .internal, 7), (0, .internal, 3), (1, .external, 12)]

    private static func digest(_ index: Int) -> Data {
        Crypto.sha256(Data([UInt8(index)]))
    }

    private static func requests(purpose: Purpose) throws -> [InputSigningRequest] {
        let wallet = try BitcoinSigningFixture.wallet(purpose: purpose)

        return try paths.enumerated().map { index, path in
            try request(
                key: wallet.privateKey(account: path.account, index: path.index, chain: path.chain),
                account: path.account, chain: path.chain, index: path.index, digest: digest(index), purpose: purpose
            )
        }
    }

    private static func request(key: HDPrivateKey, account: Int, chain: HDWallet.Chain, index: Int, digest: Data, purpose: Purpose) -> InputSigningRequest {
        InputSigningRequest(
            publicKey: key.publicKey().raw, account: account, index: index, external: chain == .external, digest: digest,
            scheme: purpose == .bip86 ? .schnorrTaprootKeyPath : .ecdsa
        )
    }

    private static func isAccepted(_ signature: Data, request: InputSigningRequest) -> Bool {
        switch request.scheme {
        case .ecdsa:
            return InputSignatureValidator.derEncodedEcdsaSignature(compact: signature, digest: request.digest, publicKey: request.publicKey) != nil
        case .schnorrTaprootKeyPath:
            return InputSignatureValidator.isValidTaprootKeyPathSignature(signature, digest: request.digest, publicKey: request.publicKey)
        }
    }

    @Test(arguments: [Purpose.bip44, .bip49, .bip84])
    func ecdsaSignaturesVerify(purpose: Purpose) async throws {
        let wallet = try BitcoinSigningFixture.wallet(purpose: purpose)
        let requests = try Self.requests(purpose: purpose)
        let signatures = try await BitcoinSigningEnvironment(accountType: BitcoinSigningFixture.mnemonic).inputSigner(purpose: purpose).sign(requests)

        try #require(signatures.count == requests.count)
        for (index, path) in Self.paths.enumerated() {
            let privateKey = try wallet.privateKey(account: path.account, index: path.index, chain: path.chain).raw

            #expect(try signatures[index] == Crypto.sign(data: requests[index].digest, privateKey: privateKey, compact: true))
            #expect(Self.isAccepted(signatures[index], request: requests[index]))
        }
    }

    @Test func taprootSignatureVerifies() async throws {
        let requests = try Self.requests(purpose: .bip86)
        let signatures = try await BitcoinSigningEnvironment(accountType: BitcoinSigningFixture.mnemonic).inputSigner(purpose: .bip86).sign(requests)

        try #require(signatures.count == requests.count)
        for (signature, request) in zip(signatures, requests) {
            #expect(Self.isAccepted(signature, request: request))
        }
    }

    @Test func oneSecretReadPerTransaction() async throws {
        let env = try BitcoinSigningEnvironment(accountType: BitcoinSigningFixture.mnemonic)
        let requests = try Self.requests(purpose: .bip84)
        let signer = try env.inputSigner(purpose: .bip84)

        #expect(env.secretSource.readCount == 0)
        let signatures = try await signer.sign(requests)
        #expect(env.secretSource.readCount == 1)

        // each signature belongs to the request at its place
        try #require(signatures.count == requests.count)
        for (index, request) in requests.enumerated() {
            #expect(signatures.indices.filter { Self.isAccepted(signatures[$0], request: request) } == [index])
        }

        #expect(try await signer.sign([]).isEmpty)
        #expect(env.secretSource.readCount == 1)
    }

    @Test(arguments: [Purpose.bip84, .bip86])
    func masterKeyAccount(purpose: Purpose) async throws {
        let requests = try Self.requests(purpose: purpose)
        // the xprv of a BIP86 account opens BIP44 too
        let signatures = try await BitcoinSigningEnvironment(accountType: BitcoinSigningFixture.masterKeyAccount(purpose: purpose)).inputSigner(purpose: purpose).sign(requests)

        try #require(signatures.count == requests.count)
        for (signature, request) in zip(signatures, requests) {
            #expect(Self.isAccepted(signature, request: request))
        }
    }

    /// The kit of an account-level key reports account 0, here for a key exported from account 2.
    @Test func accountKeyAccount() async throws {
        let wallet = try BitcoinSigningFixture.wallet(purpose: .bip84)
        let requests = try [(HDWallet.Chain.external, 0), (.internal, 5)].enumerated().map { position, path in
            try Self.request(
                key: wallet.privateKey(account: 2, index: path.1, chain: path.0),
                account: 0, chain: path.0, index: path.1, digest: Self.digest(position), purpose: .bip84
            )
        }
        let accountType = try BitcoinSigningFixture.accountKeyAccount(purpose: .bip84, account: 2)
        let signatures = try await BitcoinSigningEnvironment(accountType: accountType).inputSigner(purpose: .bip84).sign(requests)

        try #require(signatures.count == requests.count)
        for (signature, request) in zip(signatures, requests) {
            #expect(Self.isAccepted(signature, request: request))
        }
    }

    @Test func foreignPublicKeyIsRefused() async throws {
        let signer = try BitcoinSigningEnvironment(accountType: BitcoinSigningFixture.mnemonic).inputSigner(purpose: .bip84)
        var requests = try Self.requests(purpose: .bip84)
        let last = requests.removeLast()
        requests.append(InputSigningRequest(
            publicKey: requests[0].publicKey, account: last.account, index: last.index, external: last.external, digest: last.digest, scheme: last.scheme
        ))

        await #expect(throws: AccountSignerError.publicKeyMismatch) { try await signer.sign(requests) }
    }

    /// Whoever changes the stored account key chooses the addresses the app shows. Nothing is signed for them.
    @Test func tamperedAccountKeyIsRefused() async throws {
        let env = try BitcoinSigningEnvironment(accountType: BitcoinSigningFixture.mnemonic)
        let foreign = try BitcoinSigningFixture.wallet(purpose: .bip84, coinType: 2).privateKey(account: 0).publicKey()
        let keys = try #require(BitcoinAccountKeys.make(accountType: env.account.type, purpose: .bip84, coinType: 0))
        try env.replaceStoredExtendedPublicKey(key: keys.accountKey(account: 0), with: foreign)

        guard case let .source(source, signer) = try env.kitKeys(purpose: .bip84) else {
            Issue.record("Expected a kit with a public key source")
            return
        }

        let publicKey = try #require(source.accountPublicKey(account: 0)).derived(at: 0).derived(at: 0).raw
        #expect(try publicKey == foreign.derived(at: 0).derived(at: 0).raw)

        let request = InputSigningRequest(publicKey: publicKey, account: 0, index: 0, external: true, digest: Self.digest(0), scheme: .ecdsa)
        await #expect(throws: AccountSignerError.publicKeyMismatch) { try await signer.sign([request]) }
    }

    @Test func otherErrorsAreWrapped() async throws {
        let request = try #require(Self.requests(purpose: .bip84).first)

        await #expect(throws: BitcoinInputSignerAdapter.SigningError.signingFailed) { try await Self.adapter(error: ForeignError()).sign([request]) }
        await #expect(throws: AccountSignerError.secretUnavailable) { try await Self.adapter(error: AccountSignerError.secretUnavailable).sign([request]) }
        await #expect(throws: CancellationError.self) { try await Self.adapter(error: CancellationError()).sign([request]) }
    }

    private static func adapter(error: any Error) throws -> BitcoinInputSignerAdapter {
        let keys = try #require(BitcoinAccountKeys.make(accountType: BitcoinSigningFixture.mnemonic, purpose: .bip84, coinType: 0))
        return BitcoinInputSignerAdapter(signer: FailingSigner(error: error), keys: keys, accountId: "account", blockchainUid: "bitcoin")
    }
}

private struct ForeignError: Error {}

private struct FailingSigner: IAccountSigner {
    let error: any Error
    let capabilities = SignerCapabilities(requiresUserInteraction: false)

    func publicKeys(for _: [PublicKeyRequest], context _: SigningContext, initiation _: SecretInitiation) async throws -> [Data] {
        throw error
    }

    func sign(_: [SigningRequest], context _: SigningContext) async throws -> [Data] {
        throw error
    }
}

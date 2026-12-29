import BigInt
import EvmKit
import Foundation
import HsCryptoKit
import HsExtensions
import MarketKit
import Testing
import TronKit
@testable import WalletCore

/// The signer adapters of the EVM and Tron kits produce what the kits produced from the secret itself.
struct KitSignerAdapterTests {
    private static let digests = (0 ..< 16).map { Crypto.sha256(Data([UInt8($0)])) }

    private static let mnemonics: [AccountType] = [
        .mnemonic(words: SigningFixture.words, salt: "", bip39Compliant: true),
        .mnemonic(words: SigningFixture.words, salt: "TREZOR", bip39Compliant: true),
    ]

    private static let evmAccountTypes = mnemonics + [.evmPrivateKey(data: Data(repeating: 0x11, count: 32))]
    private static let tronAccountTypes = mnemonics + [.trcPrivateKey(data: Data(repeating: 0x22, count: 32))]

    // MARK: EVM

    @Test(arguments: evmAccountTypes)
    func evmSignaturesMatchTheSigner(accountType: AccountType) async throws {
        let env = try Environment(accountType: accountType)
        let signer = try ExternalSigner(chain: .ethereum, signer: env.evmAdapter())
        let old = try Self.oldEvmSigner(accountType)
        let to = try EvmKit.Address(hex: "0x" + String(repeating: "35", count: 20))

        for gasPrice in [GasPrice.legacy(gasPrice: 20_000_000_000), .eip1559(maxFeePerGas: 30_000_000_000, maxPriorityFeePerGas: 1_000_000_000)] {
            let transaction = try await signer.signedTransaction(address: to, value: BigUInt(10).power(18), transactionInput: Data([0xAB]), gasPrice: gasPrice, gasLimit: 21000, nonce: 9)
            #expect(try transaction == old.signedTransaction(address: to, value: BigUInt(10).power(18), transactionInput: Data([0xAB]), gasPrice: gasPrice, gasLimit: 21000, nonce: 9))
        }

        let message = Data("Sign in".utf8)
        #expect(try await signer.signed(message: message) == old.signed(message: message))
        #expect(try await signer.signed(message: Self.digests[0], isLegacy: true) == old.signed(message: Self.digests[0], isLegacy: true))

        let typedData = try JSONDecoder().decode(EIP712TypedData.self, from: Data(WCEvmSignMessageParserTests.typedDataJson.utf8))
        #expect(try await signer.sign(eip712TypedData: typedData) == old.sign(eip712TypedData: typedData))
    }

    /// The address of a kit comes from the same public key.
    @Test func addressesOfTheStoredKeys() throws {
        let env = try Environment(accountType: Self.mnemonics[0])

        // the published address of the test mnemonic
        #expect(try EvmKit.Signer.address(publicKey: env.evmAdapter().publicKey).eip55 == "0x9858EfFD232B4033E47d90003D41EC34EcaEda94")
        let seed = try #require(Self.mnemonics[0].mnemonicSeed)
        #expect(try TronKit.Signer.address(publicKey: env.tronAdapter().publicKey) == TronKit.Signer.address(seed: seed))
    }

    // MARK: Tron

    @Test(arguments: tronAccountTypes)
    func tronSignaturesMatchTheSigner(accountType: AccountType) async throws {
        let adapter = try Environment(accountType: accountType).tronAdapter()
        let old = try Self.oldTronSigner(accountType)

        #expect(adapter.publicKey == old.publicKey)

        // the kit asks for a signature of the SHA-256 of the raw transaction
        for digest in Self.digests {
            #expect(try await adapter.sign(digest: digest) == old.sign(digest: digest))
        }
    }

    // MARK: both

    /// `r | s | recovery id`, a low `s` and a recovery id of 0 or 1.
    @Test func signatureForm() async throws {
        let halfOrder = try #require("7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0".hs.hexData)
        let env = try Environment(accountType: Self.mnemonics[0])
        let evm = try env.evmAdapter()
        let tron = try env.tronAdapter()

        for digest in Self.digests {
            for (signature, publicKey) in try await [(evm.sign(digest: digest), evm.publicKey), (tron.sign(digest: digest), tron.publicKey)] {
                let bytes = [UInt8](signature)
                try #require(bytes.count == 65)
                #expect(bytes[64] <= 1)
                #expect(!halfOrder.lexicographicallyPrecedes(bytes[32 ..< 64]))
                #expect(Crypto.ellipticPublicKey(signature: signature, of: digest, compressed: true) == publicKey)
            }
        }
    }

    /// Whoever changes the stored public key chooses the address the app shows. Nothing is signed for it, whether the kit was
    /// created before the change or after it.
    @Test func tamperedPublicKeyIsRefused() async throws {
        let env = try Environment(accountType: Self.mnemonics[0])
        let foreign = Crypto.publicKey(privateKey: Data(repeating: 0x33, count: 32), compressed: true)
        let digest = Self.digests[0]

        let evmBefore = try env.evmAdapter()
        let tronBefore = try env.tronAdapter()
        try env.replace(key: CoreKeyRefs.evm(coinType: 60), publicKey: foreign)
        try env.replace(key: CoreKeyRefs.tron, publicKey: foreign)
        let evmAfter = try env.evmAdapter()
        let tronAfter = try env.tronAdapter()

        #expect(evmAfter.publicKey == foreign)
        #expect(tronAfter.publicKey == foreign)

        for adapter in [evmBefore, evmAfter] {
            let signer = try ExternalSigner(chain: .ethereum, signer: adapter)
            await #expect(throws: AccountSignerError.publicKeyMismatch) { try await signer.signed(message: digest) }
        }
        for adapter in [tronBefore, tronAfter] {
            await #expect(throws: AccountSignerError.publicKeyMismatch) { try await adapter.sign(digest: digest) }
        }
    }

    @Test func accountsWithoutASecretHaveNoSigner() throws {
        let accountTypes: [AccountType] = try [
            .evmAddress(address: EvmKit.Address(hex: "0x" + String(repeating: "35", count: 20))),
            .tronAddress(address: TronKit.Address(raw: Data([0x41] + Array(repeating: 0x35, count: 20)))),
            .passkeyOwned(credentialID: Data([1])),
        ]

        for accountType in accountTypes {
            let env = try Environment(accountType: accountType)

            #expect(env.signerProvider.signer(for: env.account) == nil)
            #expect(CoreKeyRefs.evm(accountType: accountType, coinType: 60) == nil)
            #expect(CoreKeyRefs.tron(accountType: accountType) == nil)
            #expect(throws: AccountSigningKeys.KeyError.noSigner) { try env.signingKey(CoreKeyRefs.tron) }
        }
    }
}

extension KitSignerAdapterTests {
    /// An account whose public keys are stored, as after the backfill.
    struct Environment {
        let account: Account
        let signerProvider: SignerProvider
        private let publicKeyManager: AccountPublicKeyManager
        private let signingKeys: AccountSigningKeys

        init(accountType: AccountType) throws {
            account = SigningFixture.account(type: accountType)
            (publicKeyManager, _) = try SigningFixture.publicKeyManager()
            publicKeyManager.backfillIfNeeded(accounts: [account])

            let secret = AccountSecret(accountType: accountType) ?? .evmPrivateKey(data: Data())
            let reader = SecretReader(source: InMemorySecretSource(secret: secret), pendingRequestStore: PendingSecretRequestStore(), isBlocked: { false })
            signerProvider = SignerProvider(secretReader: reader, publicKeyManager: publicKeyManager)
            signingKeys = AccountSigningKeys(signerProvider: signerProvider, publicKeyManager: publicKeyManager)
        }

        func signingKey(_ key: KeyRef) throws -> SigningKey {
            try signingKeys.signingKey(account: account, key: key, blockchainUid: "test", onStored: {})
        }

        func evmAdapter() throws -> EvmSignerAdapter {
            let key = try #require(CoreKeyRefs.evm(accountType: account.type, coinType: Chain.ethereum.coinType))
            return try EvmSignerAdapter(signingKey: signingKey(key), purpose: .transaction)
        }

        func tronAdapter() throws -> TronSignerAdapter {
            let key = try #require(CoreKeyRefs.tron(accountType: account.type))
            return try TronSignerAdapter(signingKey: signingKey(key))
        }

        func replace(key: KeyRef, publicKey: Data) throws {
            try publicKeyManager.store(accountId: account.id, requests: [PublicKeyRequest(key: key, kind: .publicKey)], values: [publicKey])
        }
    }

    private static func oldEvmSigner(_ accountType: AccountType) throws -> EvmKit.Signer {
        if case let .evmPrivateKey(data) = accountType {
            return try EvmKit.Signer.instance(privateKey: data, chain: .ethereum)
        }
        return try EvmKit.Signer.instance(seed: #require(accountType.mnemonicSeed), chain: .ethereum)
    }

    private static func oldTronSigner(_ accountType: AccountType) throws -> TronKit.Signer {
        if case let .trcPrivateKey(data) = accountType {
            return try TronKit.Signer.instance(privateKey: data)
        }
        return try TronKit.Signer.instance(seed: #require(accountType.mnemonicSeed))
    }
}

import CryptoKit
import EvmKit
import Foundation
import HdWalletKit
import HsCryptoKit
import HsExtensions
import MarketKit
import Testing
import TronKit
@testable import WalletCore

/// The signer derives the keys and makes the signatures the kits make today.
struct SoftwareAccountSignerTests {
    private static let digest = Data((0 ..< 32).map { UInt8($0 + 1) })

    private static let mnemonics: [AccountType] = [
        .mnemonic(words: SigningFixture.words, salt: "", bip39Compliant: true),
        .mnemonic(words: SigningFixture.words, salt: "TREZOR", bip39Compliant: true),
        .mnemonic(words: SigningFixture.accentedWords, salt: "", bip39Compliant: true),
        .mnemonic(words: SigningFixture.accentedWords, salt: "p\u{E1}ss", bip39Compliant: false),
    ]

    private let accountId = "account"

    private func signer(_ accountType: AccountType) throws -> (SoftwareAccountSigner, InMemorySecretSource) {
        let source = try InMemorySecretSource(secret: #require(AccountSecret(accountType: accountType)))
        let reader = SecretReader(source: source, pendingRequestStore: PendingSecretRequestStore(), isBlocked: { false })
        return (SoftwareAccountSigner(accountId: accountId, secretReader: reader, storedPublicKey: { _, _ in nil }, storeServedPublicKeys: { _, _, _ in }), source)
    }

    private var context: SigningContext {
        SigningContext(accountId: accountId, blockchainUid: nil, purpose: .transaction)
    }

    private func publicKey(_ accountType: AccountType, _ key: KeyRef) async throws -> Data {
        try #require(await signer(accountType).0.publicKeys(for: [PublicKeyRequest(key: key, kind: .publicKey)], context: context).first)
    }

    private func sign(_ accountType: AccountType, _ key: KeyRef, _ scheme: SignatureScheme, _ payload: Data = Self.digest) async throws -> Data {
        try #require(await signer(accountType).0.sign([SigningRequest(key: key, scheme: scheme, payload: payload)], context: context).first)
    }

    /// The 20 bytes of the EVM or Tron address that recovers from a signature of the key.
    private func addressBytes(_ accountType: AccountType, _ key: KeyRef) async throws -> Data {
        let signature = try await sign(accountType, key, .ecdsaRecoverable)
        let publicKey = try #require(Crypto.ellipticPublicKey(signature: signature, of: Self.digest, compressed: false))
        return Data(Crypto.sha3(Data(publicKey.dropFirst())).suffix(20))
    }

    // MARK: public keys

    @Test(arguments: mnemonics)
    func evmAndTronKeysOfMnemonic(accountType: AccountType) async throws {
        let seed = try #require(accountType.mnemonicSeed)

        let evmKey = try await publicKey(accountType, CoreKeyRefs.evm(coinType: Chain.ethereum.coinType))
        #expect(try evmKey == Crypto.publicKey(privateKey: EvmKit.Signer.privateKey(seed: seed, chain: .ethereum), compressed: true))
        #expect(try await addressBytes(accountType, CoreKeyRefs.evm(coinType: 60)) == EvmKit.Signer.address(seed: seed, chain: .ethereum).raw)

        let tronKey = try await publicKey(accountType, CoreKeyRefs.tron)
        #expect(try tronKey == Crypto.publicKey(privateKey: TronKit.Signer.privateKey(seed: seed), compressed: true))
        #expect(try await Data([0x41]) + addressBytes(accountType, CoreKeyRefs.tron) == TronKit.Signer.address(seed: seed).raw)
    }

    /// Vector: the well-known m/44'/60'/0'/0/0 address of the "abandon ... about" words.
    @Test func evmAddressVector() async throws {
        let address = try await EvmKit.Address(raw: addressBytes(Self.mnemonics[0], CoreKeyRefs.evm(coinType: 60)))
        #expect(address.eip55 == "0x9858EfFD232B4033E47d90003D41EC34EcaEda94")
    }

    @Test func rawKeyAccounts() async throws {
        let data = Data((0 ..< 32).map { UInt8($0) })

        for accountType in [AccountType.evmPrivateKey(data: data), .trcPrivateKey(data: data)] {
            let key = try await publicKey(accountType, CoreKeyRefs.secp256k1AccountKey)
            #expect(key == Crypto.publicKey(privateKey: data, compressed: true))
            #expect(try await addressBytes(accountType, CoreKeyRefs.secp256k1AccountKey) == EvmKit.Signer.address(privateKey: data).raw)
        }
    }

    @Test(arguments: mnemonics)
    func bitcoinAccountKeysOfMnemonic(accountType: AccountType) async throws {
        let seed = try #require(accountType.mnemonicSeed)
        let (signer, _) = try signer(accountType)

        for blockchainType in [BlockchainType.bitcoin, .litecoin, .bitcoinCash, .dash, .ecash] {
            for purpose in CoreKeyRefs.bitcoinPurposes(blockchainType: blockchainType) {
                for coinType in CoreKeyRefs.bitcoinCoinTypes(blockchainType: blockchainType) {
                    let wallet = HDWallet(seed: seed, coinType: coinType, xPrivKey: HDExtendedKeyVersion.xprv.rawValue, purpose: purpose)

                    for account in [0, 1, 9] {
                        let path = CoreKeyRefs.bitcoinAccountPath(purpose: purpose, coinType: coinType, account: UInt32(account))
                        let request = PublicKeyRequest(key: .derived(curve: .secp256k1, path: path), kind: .extendedPublicKey)
                        let data = try #require(await signer.publicKeys(for: [request], context: context).first)
                        #expect(try data == HDExtendedKey.public(key: wallet.privateKey(account: account).publicKey()).serialized)
                    }
                }
            }
        }
    }

    /// Vector: BIP86, account 0 and the internal key of its first address.
    @Test func taprootVector() async throws {
        let accountPath = CoreKeyRefs.bitcoinAccountPath(purpose: .bip86, coinType: 0, account: 0)
        let (signer, _) = try signer(Self.mnemonics[0])

        let keys = try await signer.publicKeys(for: [
            PublicKeyRequest(key: .derived(curve: .secp256k1, path: accountPath), kind: .extendedPublicKey),
            PublicKeyRequest(key: .derived(curve: .secp256k1, path: accountPath + [0, 0]), kind: .publicKey),
        ], context: context)

        #expect(try HDPublicKey(extendedKey: keys[0]).extended() == "xpub6BgBgsespWvERF3LHQu6CnqdvfEvtMcQjYrcRzx53QJjSxarj2afYWcLteoGVky7D3UKDP9QyrLprQ3VCECoY49yfdDEHGCtMMj92pReUsQ")
        #expect(keys[1].dropFirst().hs.hex == "cc8a4bc64d897bddc5fbc2f670f7a8ba0b386779106cf1223c6fc5d7cd6fc115")
    }

    @Test func extendedKeyAccounts() async throws {
        let seed = try #require(Self.mnemonics[0].mnemonicSeed)
        let wallet = HDWallet(seed: seed, coinType: 0, xPrivKey: HDExtendedKeyVersion.zprv.rawValue, purpose: .bip84)
        let accountKey = try wallet.privateKey(account: 0)
        let childKey = try wallet.privateKey(account: 0, index: 5, chain: .internal)
        let expected = Crypto.publicKey(privateKey: childKey.raw, compressed: true)

        let master = AccountType.hdExtendedKey(key: .private(key: wallet.masterKey))
        let masterPath = CoreKeyRefs.bitcoinAccountPath(purpose: .bip84, coinType: 0, account: 0) + [1, 5]
        #expect(try await publicKey(master, KeyRef(curve: .secp256k1, source: .extendedKeyChild(path: masterPath))) == expected)

        let account = AccountType.hdExtendedKey(key: .private(key: accountKey))
        #expect(try await publicKey(account, KeyRef(curve: .secp256k1, source: .extendedKeyChild(path: [1, 5]))) == expected)

        let request = PublicKeyRequest(key: CoreKeyRefs.secp256k1AccountKey, kind: .extendedPublicKey)
        let extended = try await signer(account).0.publicKeys(for: [request], context: context)
        #expect(extended == [HDExtendedKey.public(key: accountKey.publicKey()).serialized])
    }

    /// Vector: SEP-5 test 1, the words and the secret seed of their first account.
    @Test func stellarVector() async throws {
        let words = "illness spike retreat truth genius clock brain pass fit cave bargain toe".split(separator: " ").map(String.init)
        let path = [44, 148, 0].map { KeyRef.hardened($0) }

        let derived = try await publicKey(.mnemonic(words: words, salt: "", bip39Compliant: true), .derived(curve: .ed25519, path: path, seed: .bip39Standard))
        let imported = try await publicKey(.stellarSecretKey(secretSeed: "SBGWSG6BTNCKCOB3DIFBGCVMUPQFYPA2G4O34RMTB343OYPXU5DJDVMN"), KeyRef(curve: .ed25519, source: .accountKey))

        #expect(derived == imported)
    }

    @Test func seedKindOfNonStandardMnemonic() async throws {
        let words = SigningFixture.accentedWords
        let accountType = AccountType.mnemonic(words: words, salt: "", bip39Compliant: false)
        let standard = try #require(Mnemonic.seed(mnemonic: words))
        let nonStandard = try #require(Mnemonic.seedNonStandard(mnemonic: words))
        #expect(standard != nonStandard)

        let path = [44, 148, 0].map { KeyRef.hardened($0) }
        for (kind, seed) in [(KeyRef.SeedKind.bip39Standard, standard), (.accountDefault, nonStandard)] {
            let privateKey = try HDWallet(seed: seed, coinType: 148, xPrivKey: 0, curve: .ed25519).privateKey(account: 0).raw
            let expected = try Curve25519.Signing.PrivateKey(rawRepresentation: privateKey).publicKey.rawRepresentation
            #expect(try await publicKey(accountType, .derived(curve: .ed25519, path: path, seed: kind)) == expected)
        }
    }

    // MARK: signatures

    @Test(arguments: mnemonics)
    func secp256k1SignaturesMatchTheKits(accountType: AccountType) async throws {
        let seed = try #require(accountType.mnemonicSeed)
        let evmPrivateKey = try EvmKit.Signer.privateKey(seed: seed, chain: .ethereum)
        let tronPrivateKey = try TronKit.Signer.privateKey(seed: seed)
        let evm = CoreKeyRefs.evm(coinType: 60)

        // a legacy message is signed as it is
        let evmSignature = try EvmKit.Signer.instance(privateKey: evmPrivateKey, chain: .ethereum).signed(message: Self.digest, isLegacy: true)
        #expect(try await sign(accountType, evm, .ecdsaRecoverable) == evmSignature)
        #expect(try await sign(accountType, CoreKeyRefs.tron, .ecdsaRecoverable) == TronKit.Signer.sign(hash: Self.digest, privateKey: tronPrivateKey))
        #expect(try await sign(accountType, evm, .ecdsaCompact) == Crypto.sign(data: Self.digest, privateKey: evmPrivateKey, compact: true))

        let path = CoreKeyRefs.bitcoinAccountPath(purpose: .bip86, coinType: 0, account: 0) + [1, 3]
        let taprootKey = try HDWallet(seed: seed, coinType: 0, xPrivKey: HDExtendedKeyVersion.xprv.rawValue, purpose: .bip86).privateKey(account: 0, index: 3, chain: .internal)
        let expected = try SchnorrHelper.sign(data: Self.digest, privateKey: taprootKey.raw, publicKey: taprootKey.publicKey().raw)
        #expect(try await sign(accountType, .derived(curve: .secp256k1, path: path), .schnorrTaprootKeyPath) == expected)
    }

    /// The form the external signers of EvmKit and TronKit accept: `r | s | recovery id`, a low `s` and a recovery id of 0 or 1.
    @Test func recoverableSignatureForm() async throws {
        let halfOrder = try #require("7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0".hs.hexData)

        for key in [CoreKeyRefs.evm(coinType: 60), CoreKeyRefs.tron] {
            let publicKey = try await publicKey(Self.mnemonics[0], key)
            var recoveryIds = Set<UInt8>()

            for index in 0 ..< 32 {
                let digest = Crypto.sha256(Data([UInt8(index)]))
                let signature = try await [UInt8](sign(Self.mnemonics[0], key, .ecdsaRecoverable, digest))
                try #require(signature.count == 65)
                recoveryIds.insert(signature[64])

                #expect(!halfOrder.lexicographicallyPrecedes(signature[32 ..< 64]))
                #expect(Crypto.ellipticPublicKey(signature: Data(signature), of: digest, compressed: true) == publicKey)
            }

            #expect(recoveryIds == [0, 1])
        }
    }

    /// Vector: RFC 6979 on secp256k1, private key 1 and the SHA-256 of "Satoshi Nakamoto".
    @Test func ecdsaVector() async throws {
        let accountType = AccountType.evmPrivateKey(data: Data(repeating: 0, count: 31) + [1])
        let expected = "934b1ea10a4b3c1757e2b0c017d0b6143ce3c9a7e6a4a49860d7a6ab210ee3d82442ce9d2b916064108014783e923ec36b49743e2ffa1c4496f01a512aafd9e5"
        let digest = Crypto.sha256(Data("Satoshi Nakamoto".utf8))

        #expect(try await sign(accountType, CoreKeyRefs.secp256k1AccountKey, .ecdsaCompact, digest).hs.hex == expected)
        #expect(try await sign(accountType, CoreKeyRefs.secp256k1AccountKey, .ecdsaRecoverable, digest).prefix(64).hs.hex == expected)
    }

    /// Vector: BIP341 wallet test vectors, the first key path spending input (no script tree).
    @Test func taprootSignatureVector() async throws {
        let privateKey = try #require("6b973d88838f27366ed61c9ad6367663045cb456e28335c109e30717ae0c6baa".hs.hexData)
        let sigHash = try #require("2514a6272f85cfa0f45eb907fcb0d121b808ed37c6ea160a5a9046ed5526d555".hs.hexData)
        let signature = try await sign(.evmPrivateKey(data: privateKey), CoreKeyRefs.secp256k1AccountKey, .schnorrTaprootKeyPath, sigHash)

        #expect(signature.hs.hex == "ed7c1647cb97379e76892be0cacff57ec4a7102aa24296ca39af7541246d8ff14d38958d4cc1e2e478e4d4a764bbfd835b16d4e314b72937b29833060b87276c")
    }

    @Test func ed25519SignatureVerifies() async throws {
        let message = Data("a message of any length".utf8)
        let key = KeyRef.derived(curve: .ed25519, path: [44, 501, 0, 0].map { KeyRef.hardened($0) })
        let signature = try await sign(Self.mnemonics[0], key, .ed25519, message)
        let publicKey = try await Curve25519.Signing.PublicKey(rawRepresentation: publicKey(Self.mnemonics[0], key))

        #expect(publicKey.isValidSignature(signature, for: message))
    }

    // MARK: contract

    @Test func batchReadsSecretOnce() async throws {
        let (signer, source) = try signer(Self.mnemonics[0])
        let accountPath = CoreKeyRefs.bitcoinAccountPath(purpose: .bip84, coinType: 0, account: 0)
        let requests = (0 ..< 5).map { SigningRequest(key: .derived(curve: .secp256k1, path: accountPath + [0, $0]), scheme: .ecdsaCompact, payload: Self.digest) }

        let signatures = try await signer.sign(requests, context: context)
        #expect(source.readCount == 1)
        #expect(Set(signatures).count == 5)

        for (request, signature) in zip(requests, signatures) {
            #expect(try await sign(Self.mnemonics[0], request.key, .ecdsaCompact) == signature)
        }

        _ = try await signer.publicKeys(for: requests.map { PublicKeyRequest(key: $0.key, kind: .publicKey) }, context: context)
        #expect(source.readCount == 2)
    }

    @Test func unsupportedKeysAreRefused() async throws {
        let evm = CoreKeyRefs.evm(coinType: 60)
        let notHardened = KeyRef.derived(curve: .ed25519, path: [KeyRef.hardened(44), 0])
        let cases: [(AccountType, KeyRef)] = [
            (.evmPrivateKey(data: Self.digest), evm),
            (Self.mnemonics[0], CoreKeyRefs.secp256k1AccountKey),
            (Self.mnemonics[0], notHardened),
            (.moneroMnemonic(words: SigningFixture.words, passphrase: ""), evm),
        ]

        for (accountType, key) in cases {
            await #expect(throws: AccountSignerError.unsupportedKey(key)) { try await publicKey(accountType, key) }
        }
    }

    /// libsecp256k1 would abort the process on the public key of an invalid private key.
    @Test func invalidRawKeysAreRefused() async throws {
        for data in [Data(repeating: 0, count: 32), Data(repeating: 1, count: 31)] {
            await #expect(throws: AccountSignerError.invalidSecret) { try await publicKey(.trcPrivateKey(data: data), CoreKeyRefs.secp256k1AccountKey) }
        }
    }

    /// Without a stored key the signer signs; with a tampered one it signs nothing, whatever else is in the batch.
    @Test func storedPublicKeyMustMatch() async throws {
        let account = SigningFixture.account(type: Self.mnemonics[0])
        let (manager, _) = try SigningFixture.publicKeyManager()
        let source = try InMemorySecretSource(secret: #require(AccountSecret(accountType: account.type)))
        let reader = SecretReader(source: source, pendingRequestStore: PendingSecretRequestStore(), isBlocked: { false })
        let signer = try #require(SignerProvider(secretReader: reader, publicKeyManager: manager).signer(for: account))
        let context = SigningContext(accountId: account.id, blockchainUid: nil, purpose: .transaction)
        let requests = [CoreKeyRefs.evm(coinType: 60), CoreKeyRefs.tron].map { SigningRequest(key: $0, scheme: .ecdsaCompact, payload: Self.digest) }

        #expect(try await signer.sign(requests, context: context).count == 2)

        manager.backfillIfNeeded(accounts: [account])
        #expect(try await signer.sign(requests, context: context).count == 2)

        let other = try #require(manager.publicKey(account: account, key: CoreKeyRefs.evm(coinType: 60)))
        try manager.store(accountId: account.id, requests: [PublicKeyRequest(key: CoreKeyRefs.tron, kind: .publicKey)], values: [other])
        await #expect(throws: AccountSignerError.publicKeyMismatch) { try await signer.sign(requests, context: context) }
    }

    @Test func wrongRequestsAreRefused() async throws {
        let evm = CoreKeyRefs.evm(coinType: 60)
        let (signer, _) = try signer(Self.mnemonics[0])

        await #expect(throws: AccountSignerError.unsupportedScheme(.ed25519)) { try await sign(Self.mnemonics[0], evm, .ed25519) }
        await #expect(throws: AccountSignerError.invalidPayload(.ecdsaCompact)) { try await sign(Self.mnemonics[0], evm, .ecdsaCompact, Data([1])) }
        await #expect(throws: AccountSignerError.publicKeyMismatch) {
            try await signer.sign([SigningRequest(key: evm, scheme: .ecdsaCompact, payload: Self.digest, expectedPublicKey: Data([2]))], context: context)
        }
        await #expect(throws: AccountSignerError.accountMismatch) {
            try await signer.sign([], context: SigningContext(accountId: "other", blockchainUid: nil, purpose: .transaction))
        }
    }
}

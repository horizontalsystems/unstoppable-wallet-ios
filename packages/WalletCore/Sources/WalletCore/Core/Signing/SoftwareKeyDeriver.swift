import CryptoKit
import Foundation
import HdWalletKit
import HsCryptoKit

/// Everything the software signer does with secret bytes: seed, child keys, public keys and signatures. It lives inside one
/// `withSecret` call and must not be kept. The seed of each kind and every key are derived once.
///
/// Nothing here is wiped. The seed, the derived keys and the copies the kits make of them are `Data`, `String` and library
/// structs, whose memory is only released when this object goes away.
final class SoftwareKeyDeriver {
    private let secret: AccountSecret

    private var seeds = [KeyRef.SeedKind: Data]()
    private var hdKeys = [HDNode: HDPrivateKey]()

    init(secret: borrowing AccountSecret) {
        self.secret = copy secret
    }

    /// An extended public key needs the chain code, which only the HD objects of HdWalletKit carry.
    func publicKey(_ request: PublicKeyRequest) throws -> Data {
        switch request.kind {
        case .publicKey:
            return try publicKey(key: request.key, privateKey: privateKey(request.key))
        case .extendedPublicKey:
            guard request.key.curve == .secp256k1, let hdKey = try hdKey(request.key) else {
                throw AccountSignerError.unsupportedKey(request.key)
            }
            return HDExtendedKey.public(key: hdKey.publicKey()).serialized
        }
    }

    /// Every request is checked before the first signature is made. `storedPublicKeys` holds the public keys the app shows
    /// addresses from; a key that differs from its entry is refused.
    func sign(_ requests: [SigningRequest], storedPublicKeys: [KeyRef: Data]) throws -> [Data] {
        for request in requests {
            try validate(request, storedPublicKey: storedPublicKeys[request.key])
        }

        return try requests.map { try sign($0) }
    }
}

/// Printing or dumping it shows nothing of the secret.
extension SoftwareKeyDeriver: CustomReflectable {
    var customMirror: Mirror {
        Mirror(self, children: [])
    }
}

private extension SoftwareKeyDeriver {
    func validate(_ request: SigningRequest, storedPublicKey: Data?) throws {
        let scheme = request.scheme

        guard request.key.curve == scheme.curve else {
            throw AccountSignerError.unsupportedScheme(scheme)
        }

        guard scheme == .ed25519 || request.payload.count == 32 else {
            throw AccountSignerError.invalidPayload(scheme)
        }

        let publicKey = try publicKey(key: request.key, privateKey: privateKey(request.key))

        for expected in [storedPublicKey, request.expectedPublicKey].compactMap({ $0 }) where expected != publicKey {
            throw AccountSignerError.publicKeyMismatch
        }
    }

    func sign(_ request: SigningRequest) throws -> Data {
        let key = request.key
        let payload = request.payload
        let privateKey = try privateKey(key)

        switch request.scheme {
        case .ecdsaRecoverable:
            return try Crypto.ellipticSign(payload, privateKey: privateKey)
        case .ecdsaCompact:
            return try Crypto.sign(data: payload, privateKey: privateKey, compact: true)
        case .schnorrTaprootKeyPath:
            return try SchnorrHelper.sign(data: payload, privateKey: privateKey, publicKey: publicKey(key: key, privateKey: privateKey))
        case .ed25519:
            return try Data(Curve25519.Signing.PrivateKey(rawRepresentation: privateKey).signature(for: payload))
        }
    }
}

private extension SoftwareKeyDeriver {
    enum HDRoot: Hashable {
        case seed(KeyRef.SeedKind, SigningCurve)
        case extendedKey
    }

    struct HDNode: Hashable {
        let root: HDRoot
        let path: [UInt32]
    }

    func publicKey(key: KeyRef, privateKey: Data) throws -> Data {
        switch key.curve {
        case .secp256k1: return Crypto.publicKey(privateKey: privateKey, compressed: true)
        // not through HsCryptoKit: its ed25519 branch builds an X25519 key
        case .ed25519: return try Curve25519.Signing.PrivateKey(rawRepresentation: privateKey).publicKey.rawRepresentation
        }
    }

    func privateKey(_ key: KeyRef) throws -> Data {
        let privateKey: Data

        if let hdKey = try hdKey(key) {
            privateKey = Data(hdKey.raw)
        } else {
            switch (key.source, key.curve, secret) {
            case let (.accountKey, .secp256k1, .evmPrivateKey(data)): privateKey = data
            case let (.accountKey, .secp256k1, .trcPrivateKey(data)): privateKey = data
            case let (.accountKey, .ed25519, .stellarSecretKey(secretSeed)):
                guard let seed = StellarSecretSeed.decode(secretSeed) else {
                    throw AccountSignerError.invalidSecret
                }
                privateKey = seed
            default: throw AccountSignerError.unsupportedKey(key)
            }
        }

        if key.curve == .secp256k1 {
            try Self.validate(secp256k1Key: privateKey)
        }

        return privateKey
    }

    /// `nil` when the key is not one of an HD tree.
    func hdKey(_ key: KeyRef) throws -> HDPrivateKey? {
        switch (key.source, secret) {
        case let (.derived(path, seedKind), .mnemonic(_, _, bip39Compliant)):
            // SLIP-10 has no non-hardened ed25519 keys
            guard key.curve == .secp256k1 || path.allSatisfy({ $0 & KeyRef.hardenedBit != 0 }) else {
                throw AccountSignerError.unsupportedKey(key)
            }
            let seedKind = bip39Compliant ? .bip39Standard : seedKind
            return try hdKey(node: HDNode(root: .seed(seedKind, key.curve), path: path))
        case let (.extendedKeyChild(path), .hdExtendedKey) where key.curve == .secp256k1:
            return try hdKey(node: HDNode(root: .extendedKey, path: path))
        case (.accountKey, .hdExtendedKey) where key.curve == .secp256k1:
            return try hdKey(node: HDNode(root: .extendedKey, path: []))
        default:
            return nil
        }
    }

    func hdKey(node: HDNode) throws -> HDPrivateKey {
        if let hdKey = hdKeys[node] {
            return hdKey
        }

        let hdKey: HDPrivateKey

        if let index = node.path.last {
            let parent = try self.hdKey(node: HDNode(root: node.root, path: node.path.dropLast()))
            hdKey = try parent.derived(at: index & ~KeyRef.hardenedBit, hardened: index & KeyRef.hardenedBit != 0, curve: node.root.curve)
        } else {
            hdKey = try rootKey(node.root)
        }

        hdKeys[node] = hdKey
        return hdKey
    }

    /// An account saved by an earlier version may hold an invalid key, and the checksum of an xprv does not cover the validity
    /// of its key. libsecp256k1 aborts the process on the public key of an invalid key, which deriving a child computes too.
    static func validate(secp256k1Key: Data) throws {
        guard Secp256k1PrivateKey.isValid(secp256k1Key) else {
            throw AccountSignerError.invalidSecret
        }
    }

    func rootKey(_ root: HDRoot) throws -> HDPrivateKey {
        let rootKey = try unvalidatedRootKey(root)

        if root.curve == .secp256k1 {
            try Self.validate(secp256k1Key: rootKey.raw)
        }

        return rootKey
    }

    func unvalidatedRootKey(_ root: HDRoot) throws -> HDPrivateKey {
        switch root {
        case let .seed(seedKind, _):
            // The coin type and purpose only build paths, which are walked here element by element
            return try HDWallet(seed: seed(seedKind), coinType: 0, xPrivKey: HDExtendedKeyVersion.xprv.rawValue, curve: root.curve).masterKey
        case .extendedKey:
            guard case let .hdExtendedKey(.private(key)) = secret else {
                throw AccountSignerError.secretUnavailable
            }
            return key
        }
    }

    func seed(_ kind: KeyRef.SeedKind) throws -> Data {
        if let seed = seeds[kind] {
            return seed
        }

        guard case let .mnemonic(words, salt, _) = secret else {
            throw AccountSignerError.secretUnavailable
        }

        let seed: Data?
        switch kind {
        case .bip39Standard: seed = Mnemonic.seed(mnemonic: words, passphrase: salt)
        case .accountDefault: seed = Mnemonic.seedNonStandard(mnemonic: words, passphrase: salt) // a compliant account asks for `bip39Standard`
        }

        guard let seed else {
            throw AccountSignerError.secretUnavailable
        }

        seeds[kind] = seed
        return seed
    }
}

private extension SoftwareKeyDeriver.HDRoot {
    var curve: DerivationCurve {
        switch self {
        case .seed(_, .ed25519): return .ed25519
        case .seed(_, .secp256k1), .extendedKey: return .secp256k1
        }
    }
}

private extension SignatureScheme {
    var curve: SigningCurve {
        switch self {
        case .ecdsaRecoverable, .ecdsaCompact, .schnorrTaprootKeyPath: return .secp256k1
        case .ed25519: return .ed25519
        }
    }
}

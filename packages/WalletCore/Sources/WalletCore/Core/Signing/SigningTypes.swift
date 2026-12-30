import EvmKit
import Foundation

public enum SigningCurve: String, Hashable, Sendable, Codable {
    case secp256k1
    case ed25519
}

/// Names a key of an account without containing it. Its JSON form is the lookup key of `AccountPublicKeyStorage`, so the
/// names of the cases and of their associated values are a persisted format.
public struct KeyRef: Hashable, Sendable, Codable {
    /// Marks a hardened element of a path.
    public static let hardenedBit: UInt32 = 0x8000_0000

    public let curve: SigningCurve
    public let source: Source

    public init(curve: SigningCurve, source: Source) {
        self.curve = curve
        self.source = source
    }

    /// A BIP32 (secp256k1) or SLIP-10 (ed25519) key of a mnemonic account.
    public static func derived(curve: SigningCurve, path: [UInt32], seed: SeedKind = .accountDefault) -> KeyRef {
        KeyRef(curve: curve, source: .derived(path: path, seed: seed))
    }

    public static func hardened(_ index: UInt32) -> UInt32 {
        index | hardenedBit
    }
}

public extension KeyRef {
    enum Source: Hashable, Sendable, Codable {
        /// A path from the BIP39 seed; `hardenedBit` is set in the hardened elements.
        case derived(path: [UInt32], seed: SeedKind)
        /// The key a private-key account stores: an EVM or Tron private key, a Stellar secret seed, an imported xprv itself.
        case accountKey
        /// A child of an imported xprv, by its path from that key.
        case extendedKeyChild(path: [UInt32])
    }

    enum SeedKind: String, Hashable, Sendable, Codable {
        /// The seed that honours the account's `bip39Compliant` flag, as `AccountType.mnemonicSeed` does.
        case accountDefault
        /// Always the standard BIP39 seed.
        case bip39Standard
    }
}

extension KeyRef {
    /// Whether `publicKey` has the form the public keys of this curve are stored in. A secp256k1 value that is not a point on
    /// the curve has no address and would fail every kit creation.
    func isValid(publicKey: Data) -> Bool {
        switch curve {
        case .secp256k1: return publicKey.count == 33 && (try? EvmKit.Signer.address(publicKey: publicKey)) != nil
        case .ed25519: return publicKey.count == 32
        }
    }
}

public enum SignatureScheme: Hashable, Sendable {
    /// secp256k1: a 32-byte digest in, 65 bytes `r | s | recovery id` out, with a low `s` and a recovery id of 0 or 1.
    case ecdsaRecoverable
    /// secp256k1: a 32-byte digest in, 64 bytes `r | s` with a low `s` out.
    case ecdsaCompact
    /// BIP340 with the BIP86 tweak: a 32-byte sighash in, 64 bytes out.
    case schnorrTaprootKeyPath
    /// Pure EdDSA: the message in, 64 bytes out.
    case ed25519
}

public struct SigningRequest: Hashable, Sendable {
    public let key: KeyRef
    public let scheme: SignatureScheme
    public let payload: Data
    /// The public key the caller built the payload for (compressed secp256k1 or ed25519). When set, the signer refuses to
    /// sign with a key that does not match it. The signer always checks a key whose public key `AccountPublicKeyManager`
    /// stores, so this is for the keys it does not, such as the Bitcoin children of a stored account key.
    public let expectedPublicKey: Data?

    public init(key: KeyRef, scheme: SignatureScheme, payload: Data, expectedPublicKey: Data? = nil) {
        self.key = key
        self.scheme = scheme
        self.payload = payload
        self.expectedPublicKey = expectedPublicKey
    }
}

public struct PublicKeyRequest: Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable {
        /// 33 bytes compressed for secp256k1, 32 bytes for ed25519.
        case publicKey
        /// secp256k1 only: the serialized extended public key (BIP32, 82 bytes with the checksum).
        case extendedPublicKey
    }

    public let key: KeyRef
    public let kind: Kind

    public init(key: KeyRef, kind: Kind) {
        self.key = key
        self.kind = kind
    }
}

/// What the user is approving. A secret source that prompts can show it; the keychain ignores it.
public struct SigningContext: Hashable, Sendable {
    public enum Purpose: Hashable, Sendable {
        case transaction
        case message
        case typedData
        case walletConnect
    }

    public let accountId: String
    public let blockchainUid: String?
    public let purpose: Purpose

    public init(accountId: String, blockchainUid: String?, purpose: Purpose) {
        self.accountId = accountId
        self.blockchainUid = blockchainUid
        self.purpose = purpose
    }
}

public struct SignerCapabilities: Hashable, Sendable {
    /// Callers show progress and must expect cancellation.
    public let requiresUserInteraction: Bool

    public init(requiresUserInteraction: Bool) {
        self.requiresUserInteraction = requiresUserInteraction
    }
}

/// Who started a read of a secret.
public enum SecretInitiation: Hashable, Sendable {
    /// Part of something the user started.
    case user
    /// No user action triggered it. Parked when the secret source needs the user (`PendingSecretRequestStore`).
    case background
}

public enum AccountSignerError: Error, Hashable, Sendable {
    /// The account has no such key.
    case unsupportedKey(KeyRef)
    /// The scheme does not fit the curve of the key.
    case unsupportedScheme(SignatureScheme)
    /// The scheme signs a 32-byte digest and the payload is not one.
    case invalidPayload(SignatureScheme)
    /// The key differs from the stored public key or from `SigningRequest.expectedPublicKey`.
    case publicKeyMismatch
    /// The context names an account other than the signer's.
    case accountMismatch
    /// The keychain is locked, the account's item is missing or unreadable, or the accounts wait to be wiped.
    case secretUnavailable
    /// The stored secret is not a valid private key.
    case invalidSecret
    /// Reserved: the secret source is not reachable.
    case sourceUnavailable
    /// Reserved: the user dismissed the prompt of the secret source. `CancellationError` is honoured too.
    case userCancelled
    /// A background read was parked, because the secret source needs the user.
    case interactionRequired
}

extension Error {
    /// Whether a read of a secret was given up by the user or by its caller, which is not a failure to report.
    var isSecretReadCancellation: Bool {
        self is CancellationError || self as? AccountSignerError == .userCancelled
    }
}

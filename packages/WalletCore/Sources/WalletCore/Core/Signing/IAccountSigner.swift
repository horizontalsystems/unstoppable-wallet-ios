import Foundation

/// Signs with the keys of one account. No secret crosses this interface.
public protocol IAccountSigner: Sendable {
    var capabilities: SignerCapabilities { get }

    /// The public keys in request order. For a new or restored account and for keys `AccountPublicKeyManager` does not hold
    /// yet, not for every send. A parked `.background` request throws `AccountSignerError.interactionRequired`; the keys are stored
    /// in `AccountPublicKeyManager` once it is served.
    func publicKeys(for requests: [PublicKeyRequest], context: SigningContext, initiation: SecretInitiation) async throws -> [Data]

    /// The signatures in request order. One call reads the secret once and derives the seed once, so a transaction with
    /// several inputs is one call. Always part of something the user started.
    func sign(_ requests: [SigningRequest], context: SigningContext) async throws -> [Data]
}

public extension IAccountSigner {
    func publicKeys(for requests: [PublicKeyRequest], context: SigningContext) async throws -> [Data] {
        try await publicKeys(for: requests, context: context, initiation: .user)
    }
}

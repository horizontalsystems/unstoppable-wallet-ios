import Foundation

public struct Passkey {
    public let credentialID: Data
    public let name: String
    public let mnemonic: [String]
    /// The assertion over a challenge the caller gave the login; nil for a login over a random challenge.
    public let assertion: WebAuthnSignature?

    public init(credentialID: Data, name: String, mnemonic: [String], assertion: WebAuthnSignature? = nil) {
        self.credentialID = credentialID
        self.name = name
        self.mnemonic = mnemonic
        self.assertion = assertion
    }
}

import BigInt
import Foundation

/// The check of a raw private key before it goes to a kit: libsecp256k1 reads 32 bytes whatever it is given and aborts the
/// process when the public key of an invalid private key is used.
enum Secp256k1PrivateKey {
    /// The order of the secp256k1 group.
    private static let curveOrder = BigUInt("fffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141", radix: 16)!

    /// A private key is a 32-byte number from 1 to the curve order minus 1.
    static func isValid(_ data: Data) -> Bool {
        guard data.count == 32 else {
            return false
        }

        let value = BigUInt(Data(data))
        return value > 0 && value < curveOrder
    }
}

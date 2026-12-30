import Foundation

/// The `S...` form of an ed25519 private key (SEP-23): base32 of a version byte, the 32-byte key and a 2-byte checksum.
///
/// Accepts exactly what `Seed(secret:)` of the Stellar SDK accepts, since an account is imported when the SDK reads its key.
/// The SDK checks neither the checksum nor the low bits of the version byte, takes lowercase after the leading `S`, and takes
/// the paddings base32 can have. A stricter decoder would leave such an account without its key.
enum StellarSecretSeed {
    private static let prefix = UInt8(ascii: "S")
    private static let padding = UInt8(ascii: "=")
    private static let paddingLengths: Set<Int> = [0, 1, 3, 4, 6]
    private static let encodedLength = 56
    private static let seedRange = 1 ..< 33

    static func decode(_ string: String) -> Data? {
        let characters = Array(string.utf8)
        let paddingLength = characters.reversed().prefix { $0 == padding }.count

        guard characters.first == prefix, paddingLengths.contains(paddingLength), characters.count - paddingLength == encodedLength else {
            return nil
        }

        var bytes = [UInt8]()
        var buffer: UInt32 = 0
        var bitCount = 0

        for character in characters.prefix(encodedLength) {
            guard let value = base32Value(character) else {
                return nil
            }

            buffer = (buffer << 5 | UInt32(value)) & 0xFFFF
            bitCount += 5

            if bitCount >= 8 {
                bitCount -= 8
                bytes.append(UInt8(truncatingIfNeeded: buffer >> UInt32(bitCount)))
            }
        }

        return Data(bytes[seedRange])
    }

    private static func base32Value(_ character: UInt8) -> UInt8? {
        switch character {
        case UInt8(ascii: "A") ... UInt8(ascii: "Z"): return character - UInt8(ascii: "A")
        case UInt8(ascii: "a") ... UInt8(ascii: "z"): return character - UInt8(ascii: "a")
        case UInt8(ascii: "2") ... UInt8(ascii: "7"): return character - UInt8(ascii: "2") + 26
        default: return nil
        }
    }
}

import Foundation

/// The `S...` form of an ed25519 private key (SEP-23): base32 of a version byte, the 32-byte key and a CRC16-XMODEM checksum.
enum StellarSecretSeed {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)
    private static let versionByte: UInt8 = 18 << 3
    private static let length = 56

    static func decode(_ string: String) -> Data? {
        guard string.utf8.count == length else {
            return nil
        }

        var bytes = [UInt8]()
        var buffer: UInt32 = 0
        var bitCount = 0

        for character in string.utf8 {
            guard let value = alphabet.firstIndex(of: character) else {
                return nil
            }

            buffer = (buffer << 5 | UInt32(value)) & 0xFFFF
            bitCount += 5

            if bitCount >= 8 {
                bitCount -= 8
                bytes.append(UInt8(truncatingIfNeeded: buffer >> UInt32(bitCount)))
            }
        }

        let payload = bytes.prefix(33)
        let checksum = crc16(payload)

        guard bytes.count == 35, bytes[0] == versionByte, bytes[33] == UInt8(checksum & 0xFF), bytes[34] == UInt8(checksum >> 8) else {
            return nil
        }

        return Data(payload.dropFirst())
    }

    private static func crc16(_ bytes: ArraySlice<UInt8>) -> UInt16 {
        bytes.reduce(into: UInt16(0)) { crc, byte in
            crc ^= UInt16(byte) << 8
            for _ in 0 ..< 8 {
                crc = crc & 0x8000 != 0 ? crc << 1 ^ 0x1021 : crc << 1
            }
        }
    }
}

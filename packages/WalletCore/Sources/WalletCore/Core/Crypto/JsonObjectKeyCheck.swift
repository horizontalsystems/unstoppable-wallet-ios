import Foundation

/// Checks the object keys of raw JSON before `JSONDecoder` reads it. On iOS 18 (seen on 18.1; iOS 27 throws)
/// `JSONDecoder` traps, through a `try!` in Foundation, instead of throwing when an object key is a string that does not
/// decode: an invalid escape (`"\x"`, `"\u12zz"`), an unpaired surrogate escape (`"\ud800"`, `"\udc00"`,
/// `"\ud800\u0041"`), an unescaped control character or bytes that are not UTF-8. It does so for any target type that
/// reads an object, a typed `Decodable` struct as well as a dictionary, wherever the object is nested, and whether or not
/// the type declares the key. A string value that does not decode only throws, and only when it is read, so values are not
/// checked here: checking them would fail decodes that pass today.
/// A key that this check rejects is one that `JSONDecoder` cannot decode on any iOS version, so the check fails only
/// decodes that fail anyway, with `DecodingError.dataCorrupted`. Text that is not valid JSON in other ways is left to
/// `JSONDecoder`.
enum JsonObjectKeyCheck {
    static func validate(_ data: Data) throws {
        let isValid = data.withUnsafeBytes { buffer in
            keysAreValid(buffer.bindMemory(to: UInt8.self))
        }

        if !isValid {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "The given data was not valid JSON: an object key is not a valid string."))
        }
    }

    private static func keysAreValid(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        var index = 0

        while index < bytes.count {
            guard bytes[index] == quote else {
                index += 1
                continue
            }

            let start = index + 1
            var end = start

            while end < bytes.count, bytes[end] != quote {
                end += bytes[end] == backslash ? 2 : 1
            }

            guard end < bytes.count else {
                return true // an unterminated string, which `JSONDecoder` rejects by throwing
            }

            var next = end + 1
            while next < bytes.count, whitespace.contains(bytes[next]) {
                next += 1
            }

            if next < bytes.count, bytes[next] == colon, !stringIsValid(UnsafeBufferPointer(rebasing: bytes[start ..< end])) {
                return false
            }

            index = end + 1
        }

        return true
    }

    /// The raw content of a string between its quotes: no control characters, UTF-8, and valid escapes with surrogate
    /// escapes paired.
    private static func stringIsValid(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        if bytes.contains(where: { $0 < 0x20 }) {
            return false
        }

        var iterator = bytes.makeIterator()
        var decoder = UTF8()
        decoding: while true {
            switch decoder.decode(&iterator) {
            case .scalarValue: continue
            case .emptyInput: break decoding
            case .error: return false
            }
        }

        var index = 0
        while index < bytes.count {
            guard bytes[index] == backslash else {
                index += 1
                continue
            }

            guard index + 1 < bytes.count else {
                return false
            }

            let escape = bytes[index + 1]
            guard escape == u else {
                guard simpleEscapes.contains(escape) else {
                    return false
                }

                index += 2
                continue
            }

            guard let unit = codeUnit(bytes, at: index + 2) else {
                return false
            }

            switch unit {
            case 0xD800 ... 0xDBFF:
                guard index + 7 < bytes.count, bytes[index + 6] == backslash, bytes[index + 7] == u,
                      let low = codeUnit(bytes, at: index + 8), (0xDC00 ... 0xDFFF).contains(low)
                else {
                    return false
                }

                index += 12
            case 0xDC00 ... 0xDFFF:
                return false
            default:
                index += 6
            }
        }

        return true
    }

    private static func codeUnit(_ bytes: UnsafeBufferPointer<UInt8>, at index: Int) -> UInt16? {
        guard index + 4 <= bytes.count else {
            return nil
        }

        var value: UInt16 = 0
        for byte in bytes[index ..< index + 4] {
            guard let digit = hexValue(byte) else {
                return nil
            }

            value = value << 4 | UInt16(digit)
        }

        return value
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0") ... UInt8(ascii: "9"): byte - UInt8(ascii: "0")
        case UInt8(ascii: "a") ... UInt8(ascii: "f"): byte - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A") ... UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
        default: nil
        }
    }

    private static let quote = UInt8(ascii: "\"")
    private static let backslash = UInt8(ascii: "\\")
    private static let colon = UInt8(ascii: ":")
    private static let u = UInt8(ascii: "u")
    private static let whitespace: Set<UInt8> = [0x20, 0x09, 0x0A, 0x0D]
    private static let simpleEscapes: Set<UInt8> = Set("\"\\/bfnrt".utf8)
}

import Foundation

/// Checks the object keys of raw JSON before `JSONDecoder` reads it. On iOS 18 (seen on 18.1; iOS 27 throws)
/// `JSONDecoder` traps, through a `try!` in Foundation, instead of throwing when it opens an object whose key is a string
/// that does not decode: an invalid escape (`"\x"`, `"\u12zz"`), an unpaired surrogate escape (`"\ud800"`, `"\udc00"`,
/// `"\ud800\u0041"`), an unescaped control character or text that is not valid in the encoding. It does so for any target
/// type that reads an object, a typed `Decodable` struct as well as a dictionary, and whether or not the type declares the
/// key. A string value that does not decode only throws, and only when it is read, so values are not checked here:
/// checking them would fail decodes that pass today.
/// `JSONDecoder` also reads UTF-16 and UTF-32, which it tells from a byte order mark or from the zero bytes among the first
/// four, and traps on such a key in them too; the check reads the text the same way, through UTF-8.
enum JsonObjectKeyCheck {
    /// JSON in which each object key that does not decode has been replaced by a placeholder key, and the placeholders.
    struct Repair {
        let data: Data
        let placeholders: Set<String>

        /// Decodes with a `JSONDecoder` that carries the placeholders, for `isPlaceholder(_:in:)`.
        func decode<T: Decodable>(_ type: T.Type) throws -> T {
            let decoder = JSONDecoder()
            decoder.userInfo[JsonObjectKeyCheck.placeholdersKey] = placeholders
            return try decoder.decode(type, from: data)
        }
    }

    private static let placeholdersKey = CodingUserInfoKey(rawValue: "JsonObjectKeyCheck.placeholders")!

    /// Whether `key` is a placeholder that `repair(_:)` put in place of an invalid key, for the data `decoder` reads. Only
    /// the placeholders of that repair count, so a valid key with the same text as a placeholder stays a key.
    static func isPlaceholder(_ key: String, in decoder: Decoder) -> Bool {
        (decoder.userInfo[placeholdersKey] as? Set<String>)?.contains(key) ?? false
    }

    /// Throws `DecodingError.dataCorrupted` when an object key does not decode, or when the text is not valid in the
    /// encoding `JSONDecoder` reads it in. A key rejected here is one that `JSONDecoder` cannot decode on any iOS version.
    /// For a value whose every object must be read whole, such as `BackupJsonValue`.
    static func validate(_ data: Data) throws {
        if try !invalidKeyRanges(in: utf8(data)).isEmpty {
            throw invalidKeyError
        }
    }

    /// The JSON as UTF-8, with each object key that does not decode replaced by a placeholder key: U+FFFF,
    /// `invalid-key-`, an identifier new to this repair and a number, so that two such keys of one object stay apart and
    /// none matches a key of the data. Throws `DecodingError.dataCorrupted` only when the text is not valid in its
    /// encoding. For a backup file read through typed decoders, so a broken key costs what it costs on an iOS version that
    /// throws, not the whole file: a typed decoder ignores the placeholder as a key it does not declare, `BackupJsonValue`
    /// fails on it, and so costs only the plugin section around it, and the code that reads keys as data skips it; each
    /// of these tells a placeholder through `isPlaceholder(_:in:)`, so the data must be read with `Repair.decode(_:)`.
    /// Data that is UTF-8 and has no such key comes back as it is.
    static func repair(_ data: Data) throws -> Repair {
        let text = try utf8(data)
        let ranges = invalidKeyRanges(in: text)

        guard !ranges.isEmpty else {
            return Repair(data: text, placeholders: [])
        }

        let stem = "invalid-key-\(UUID().uuidString)-"
        var result = Data()
        result.reserveCapacity(text.count + ranges.count * 64)
        var placeholders = Set<String>()
        var copied = text.startIndex

        for (number, range) in ranges.enumerated() {
            result.append(text[copied ..< range.lowerBound])
            result.append(contentsOf: "\\uffff\(stem)\(number)".utf8)
            placeholders.insert("\u{FFFF}\(stem)\(number)")
            copied = range.upperBound
        }

        result.append(text[copied...])
        return Repair(data: result, placeholders: placeholders)
    }

    private static let invalidKeyError = DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "The given data was not valid JSON: an object key is not a valid string."))

    /// The text as UTF-8, read in the encoding that `JSONDecoder` picks for it.
    private static func utf8(_ data: Data) throws -> Data {
        guard let encoding = nonUtf8Encoding(of: data) else {
            return data
        }

        guard let string = String(data: data.dropFirst(encoding.byteOrderMarkLength), encoding: encoding.encoding) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "The given data was not valid JSON: the text is not valid in its encoding."))
        }

        return Data(string.utf8)
    }

    /// The encoding `JSONDecoder` reads the data in when that is not UTF-8: from a byte order mark, else from where the
    /// zero bytes fall among the first four (JSON text starts with an ASCII character).
    private static func nonUtf8Encoding(of data: Data) -> (encoding: String.Encoding, byteOrderMarkLength: Int)? {
        let head = Array(data.prefix(4))

        if head.starts(with: [0x00, 0x00, 0xFE, 0xFF]) {
            return (.utf32BigEndian, 4)
        }
        if head.starts(with: [0xFF, 0xFE, 0x00, 0x00]) {
            return (.utf32LittleEndian, 4)
        }
        if head.starts(with: [0xFE, 0xFF]) {
            return (.utf16BigEndian, 2)
        }
        if head.starts(with: [0xFF, 0xFE]) {
            return (.utf16LittleEndian, 2)
        }

        if head.count >= 4 {
            switch (head[0], head[1], head[2], head[3]) {
            case (0, 0, 0, _): return (.utf32BigEndian, 0)
            case (_, 0, 0, 0): return (.utf32LittleEndian, 0)
            case (0, _, 0, _): return (.utf16BigEndian, 0)
            case (_, 0, _, 0): return (.utf16LittleEndian, 0)
            default: return nil
            }
        }

        if head.count >= 2 {
            if head[0] == 0 {
                return (.utf16BigEndian, 0)
            }
            if head[1] == 0 {
                return (.utf16LittleEndian, 0)
            }
        }

        return nil
    }

    /// The ranges, in `data`'s indices, of the content between the quotes of each object key that does not decode.
    private static func invalidKeyRanges(in data: Data) -> [Range<Data.Index>] {
        data.withUnsafeBytes { buffer in
            let bytes = buffer.bindMemory(to: UInt8.self)
            var ranges = [Range<Data.Index>]()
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
                    break // an unterminated string, which `JSONDecoder` rejects by throwing
                }

                var next = end + 1
                while next < bytes.count, whitespace.contains(bytes[next]) {
                    next += 1
                }

                if next < bytes.count, bytes[next] == colon, !stringIsValid(UnsafeBufferPointer(rebasing: bytes[start ..< end])) {
                    ranges.append(data.startIndex + start ..< data.startIndex + end)
                }

                index = end + 1
            }

            return ranges
        }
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

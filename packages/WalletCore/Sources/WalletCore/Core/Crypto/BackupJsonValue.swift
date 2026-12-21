import Foundation

/// Any JSON value, kept so it is written back: a section of the settings backup that a plugin owns. A number is written
/// back as the value `JSONDecoder` reads it as, so its text can change (`1.0` is written back as `1`).
/// Integers decode before doubles, as `Int64` and then, above `Int64.max`, as `UInt64`, so an integer from `Int64.min`
/// to `UInt64.max` is written back without a fraction or a loss of precision. An integer outside that range but within
/// the range of a `Double` is read as the nearest `Double`, so it can lose precision and is written back in exponent
/// form (`18446744073709551617` is written back as `1.8446744073709552e+19`). A number too small for a `Double`, such as
/// `1e-400`, reads as the integer `0` and is written back as `0`.
/// A number that `JSONDecoder` holds in none of `Int64`, `UInt64` and `Double`, such as `1e400`, becomes
/// `unrepresentableNumber`, so it costs only that value and not the section around it. A string or an object key that
/// does not decode, such as one with an invalid escape, still fails the decode of the whole value, and so costs the
/// section. `JSONDecoder` on iOS 18 traps on such a key instead of throwing, so `init(data:)` checks the keys first with
/// `JsonObjectKeyCheck.validate`, and a backup file is read through `JsonObjectKeyCheck.repair`, which puts a placeholder
/// key in its place; an object with a placeholder key of that repair fails the decode in the same way.
/// A malformed number token, which is not valid JSON but which the scanner of `JSONDecoder` takes in as a number and then
/// cannot convert (such as `01`, `-`, `1.`, `1e`, `--1` or `1.5.5`), also becomes `unrepresentableNumber`; it does not
/// fail the decode.
/// `unrepresentableNumber` is written back as `null`. So a plugin's typed decoder ignores it in a field the decoder does
/// not declare, reads it as absent in an optional field, and fails only when a field it requires holds it; for an
/// undeclared field and a required field that is what the typed decoders did before plugin sections, while for an
/// optional field they failed. A section carried through by a host without the plugin is written back with `null` in
/// place of that number.
enum BackupJsonValue: Codable, Equatable {
    case null
    case bool(Bool)
    case int(Int64)
    case uint(UInt64)
    case double(Double)
    case unrepresentableNumber
    case string(String)
    case array([BackupJsonValue])
    case object([String: BackupJsonValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int64.self) {
            self = .int(value)
        } else if let value = try? container.decode(UInt64.self) {
            self = .uint(value)
        } else if let value = Self.decodeDoubleOrUnrepresentableNumber(container) {
            self = value
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([BackupJsonValue].self) {
            self = .array(value)
        } else {
            let object = try container.decode([String: BackupJsonValue].self)

            if object.keys.contains(where: { JsonObjectKeyCheck.isPlaceholder($0, in: decoder) }) {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "An object key is not a valid string."))
            }

            self = .object(object)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()

        switch self {
        case .null, .unrepresentableNumber: try container.encodeNil()
        case let .bool(value): try container.encode(value)
        case let .int(value): try container.encode(value)
        case let .uint(value): try container.encode(value)
        case let .double(value): try container.encode(value)
        case let .string(value): try container.encode(value)
        case let .array(value): try container.encode(value)
        case let .object(value): try container.encode(value)
        }
    }

    init(data: Data) throws {
        try JsonObjectKeyCheck.validate(data)
        self = try JSONDecoder().decode(BackupJsonValue.self, from: data)
    }

    func data() throws -> Data {
        try JSONEncoder().encode(self)
    }

    /// Runs after the `Int64` and `UInt64` decodes have failed. `.double` for a number that `JSONDecoder` reads as a
    /// `Double`, rounded to the nearest one, `.unrepresentableNumber` for a number that it does not read as a `Double`,
    /// and `nil` when the value is not a number. A value that is not a number fails `decode(Double.self)` with
    /// `DecodingError.typeMismatch`. A number that no number type holds, or a malformed number token, fails it with an
    /// error that is not `DecodingError.typeMismatch`, so any such error marks the value as a number and it becomes
    /// `unrepresentableNumber`.
    /// This depends on `JSONDecoder` keeping those two errors apart, in both directions. Should a future Foundation report
    /// such a number as a type mismatch, it goes on to the string, array and object decodes, the last one throws, and the
    /// section is dropped as before `unrepresentableNumber` existed. Should it report a value that is not a number with an
    /// error other than a type mismatch, that value would become `unrepresentableNumber` and be written back as `null`;
    /// `BackupJsonValueTests.invalidStringOrKeyFailsTheDecode` guards against that.
    private static func decodeDoubleOrUnrepresentableNumber(_ container: SingleValueDecodingContainer) -> BackupJsonValue? {
        do {
            return try .double(container.decode(Double.self))
        } catch DecodingError.typeMismatch {
            return nil
        } catch {
            return .unrepresentableNumber
        }
    }
}

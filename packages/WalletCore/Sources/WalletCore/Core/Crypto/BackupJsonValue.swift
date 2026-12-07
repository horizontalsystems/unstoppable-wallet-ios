import Foundation

/// Any JSON value, kept so it is written back: a section of the settings backup that a plugin owns. A number is written
/// back as the value `JSONDecoder` reads it as, so its text can change (`1.0` is written back as `1`).
/// Integers decode before doubles, as `Int64` and then, above `Int64.max`, as `UInt64`, so an integer from `Int64.min`
/// to `UInt64.max` is written back without a fraction or a loss of precision.
/// Every valid JSON value decodes: a number that `JSONDecoder` cannot hold in `Int64`, `UInt64` or `Double` (such as
/// `1e400`) becomes `unrepresentableNumber`, so it costs only that value and not the section around it.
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
    case string(String)
    case array([BackupJsonValue])
    case object([String: BackupJsonValue])
    case unrepresentableNumber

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
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([BackupJsonValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: BackupJsonValue].self) {
            self = .object(value)
        } else {
            // Null, booleans, strings, arrays and objects are taken above, and an array or object decodes whatever its
            // elements hold, since every value does; so what reaches here is a number none of the number types holds.
            self = .unrepresentableNumber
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
        self = try JSONDecoder().decode(BackupJsonValue.self, from: data)
    }

    func data() throws -> Data {
        try JSONEncoder().encode(self)
    }
}

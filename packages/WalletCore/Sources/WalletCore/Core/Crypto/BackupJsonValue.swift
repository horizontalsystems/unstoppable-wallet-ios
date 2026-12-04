import Foundation

/// Any JSON value, kept as read so it is written back unchanged: a section of the settings backup that a plugin owns.
/// Integers decode before doubles, as `Int64` and then, above `Int64.max`, as `UInt64`, so an integer from `Int64.min`
/// to `UInt64.max` is written back without a fraction or a loss of precision.
enum BackupJsonValue: Codable, Equatable {
    case null
    case bool(Bool)
    case int(Int64)
    case uint(UInt64)
    case double(Double)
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
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([BackupJsonValue].self) {
            self = .array(value)
        } else {
            self = try .object(container.decode([String: BackupJsonValue].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()

        switch self {
        case .null: try container.encodeNil()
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

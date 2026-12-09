import Foundation
import GRDB
import HsCryptoKit
import HsExtensions

/// The stored swap row as clipboard text: every column as stored, one `name: value` line each, NULL as an empty value,
/// then a `checksum:` line with the first 16 hex digits of SHA-256 over the lines above it.
/// The checksum catches a paste that lost or changed a line; it is not a guard against a deliberate edit, since anyone can recompute it.
/// The envelope and the checksum algorithm match Android's `SwapRecord.toRawData()`.
enum SwapRawData {
    static func text(row: Row) -> String {
        var columns = [(name: String, value: String?)]()

        for (name, dbValue) in row {
            columns.append((name: name, value: value(dbValue: dbValue)))
        }

        return text(columns: columns)
    }

    static func text(columns: [(name: String, value: String?)]) -> String {
        let body = columns.map { "\($0.name): \($0.value ?? "")" }.joined(separator: "\n")
        return body + "\nchecksum: " + checksum(body: body)
    }

    static func checksum(body: String) -> String {
        String(Crypto.sha256(Data(body.utf8)).hs.hex.prefix(16))
    }

    private static func value(dbValue: DatabaseValue) -> String? {
        switch dbValue.storage {
        case .null: return nil
        case let .string(value): return value
        case let .int64(value): return String(value)
        case let .double(value): return String(value)
        case let .blob(data): return data.hs.hex
        }
    }
}

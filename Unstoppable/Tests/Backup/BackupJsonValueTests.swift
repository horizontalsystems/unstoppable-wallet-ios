import Foundation
import Testing
@testable import WalletCore

struct BackupJsonValueTests {
    @Test func unrepresentableNumberCostsOnlyItsValue() throws {
        let value = try BackupJsonValue(data: Data(#"{"name":"x","count":2,"extra":1e400}"#.utf8))

        #expect(value == .object(["name": .string("x"), "count": .int(2), "extra": .unrepresentableNumber]))

        let object = try #require(JSONSerialization.jsonObject(with: value.data()) as? [String: Any])
        #expect(object["name"] as? String == "x")
        #expect(object["count"] as? Int == 2)
        #expect(object["extra"] is NSNull)

        let negative = try BackupJsonValue(data: Data(#"{"name":"x","extra":-1e400}"#.utf8))
        #expect(negative == .object(["name": .string("x"), "extra": .unrepresentableNumber]))
    }

    @Test func invalidStringOrKeyFailsTheDecode() throws {
        #expect(throws: (any Error).self) { try BackupJsonValue(data: Data(#"{"a":"\ud800","b":1}"#.utf8)) }
        #expect(throws: (any Error).self) { try BackupJsonValue(data: Data(#"["\udc00x",2]"#.utf8)) }
        #expect(throws: (any Error).self) { try BackupJsonValue(data: Data(#"{"a":{"\ud800":1,"k":"secret"},"b":"x"}"#.utf8)) }
    }

    @Test func numbersKeepTheirValuesThroughDecodeAndEncode() throws {
        let json = #"{"min":-9223372036854775808,"max":18446744073709551615,"double":1.5,"tiny":1e-400}"#

        let value = try BackupJsonValue(data: Data(json.utf8))

        #expect(value == .object(["min": .int(Int64.min), "max": .uint(UInt64.max), "double": .double(1.5), "tiny": .int(0)]))
        let encoded = try String(decoding: value.data(), as: UTF8.self)
        #expect(encoded.contains(#""min":-9223372036854775808"#))
        #expect(encoded.contains(#""max":18446744073709551615"#))
        #expect(encoded.contains(#""double":1.5"#))
        #expect(encoded.contains(#""tiny":0"#))
    }
}

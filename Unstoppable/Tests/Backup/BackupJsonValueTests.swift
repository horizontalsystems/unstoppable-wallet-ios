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

    /// `JSONDecoder` on iOS 18 traps on each of these keys instead of throwing.
    @Test func invalidKeyFailsTheDecodeWithoutTrapping() throws {
        let keys = [#"\ud800"#, #"\udc00"#, #"\ud800\u0041"#, #"\ud800x"#, #"\x"#, #"\u12zz"#, "a\u{1}b"]
        for key in keys {
            for json in [#"{"\#(key)":1}"#, #"[{"\#(key)":1}]"#, #"{"k":[{"a":2,"\#(key)":1}]}"#] {
                #expect(throws: DecodingError.self) { try BackupJsonValue(data: Data(json.utf8)) }
            }
        }

        for bytes: [UInt8] in [[0xFF], [0xC3], [0xED, 0xA0, 0x80]] {
            let data = Data(#"{"a":{""#.utf8) + Data(bytes) + Data(#"":1}}"#.utf8)
            #expect(throws: DecodingError.self) { try BackupJsonValue(data: data) }
            #expect(throws: DecodingError.self) { try JsonObjectKeyCheck.validate(Data(#"{""#.utf8) + Data(bytes) + Data(#"":1}"#.utf8)) }
        }
    }

    @Test func keyCheckPassesValidKeysAndLeavesValuesToTheDecoder() throws {
        let value = try BackupJsonValue(data: Data(#"{"\ud83d\ude00":1,"\u0000":2,"\"\\\/\b\f\n\r\t" : 3,"é":"\ud83d\ude00"}"#.utf8))
        #expect(value == .object(["😀": .int(1), "\u{0}": .int(2), "\"\\/\u{8}\u{c}\n\r\t": .int(3), "é": .string("😀")]))

        try JsonObjectKeyCheck.validate(Data(#"{"a":"\ud800","b":["\x"],"c":":"}"#.utf8))
        try JsonObjectKeyCheck.validate(Data(#"{"\ud800"#.utf8))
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

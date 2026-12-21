import Foundation
import Testing
@testable import WalletCore

struct JsonObjectKeyCheckTests {
    private static let encodings: [(String.Encoding, [UInt8])] = [
        (.utf16BigEndian, []), (.utf16LittleEndian, []), (.utf32BigEndian, []), (.utf32LittleEndian, []),
        (.utf16BigEndian, [0xFE, 0xFF]), (.utf16LittleEndian, [0xFF, 0xFE]),
        (.utf32BigEndian, [0x00, 0x00, 0xFE, 0xFF]), (.utf32LittleEndian, [0xFF, 0xFE, 0x00, 0x00]),
    ]

    private static func encoded(_ json: String, _ encoding: String.Encoding, byteOrderMark: [UInt8]) throws -> Data {
        try Data(byteOrderMark) + #require(json.data(using: encoding))
    }

    /// `JSONDecoder` reads UTF-16 and UTF-32, and on iOS 18 traps on an invalid key in them as well.
    @Test func invalidKeyInUtf16OrUtf32FailsWithoutTrapping() throws {
        for (encoding, byteOrderMark) in Self.encodings {
            for json in [#"{"\ud800":1}"#, #"{"a":{"\x":1}}"#] {
                let data = try Self.encoded(json, encoding, byteOrderMark: byteOrderMark)
                #expect(throws: DecodingError.self) { try JsonObjectKeyCheck.validate(data) }
                #expect(throws: DecodingError.self) { try BackupJsonValue(data: data) }
            }
        }
    }

    /// In UTF-16BE `∺` (U+223A) is the bytes `22 3A`, a quote and a colon when read as UTF-8.
    @Test func validUtf16OrUtf32Passes() throws {
        for (encoding, byteOrderMark) in Self.encodings {
            let data = try Self.encoded(#"{"a":"a∺","∺":1}"#, encoding, byteOrderMark: byteOrderMark)
            try JsonObjectKeyCheck.validate(data)

            let repaired = try JsonObjectKeyCheck.repaired(data)
            #expect(try BackupJsonValue(data: repaired) == .object(["a": .string("a∺"), "∺": .int(1)]))
        }
    }

    @Test func repairedLeavesValidUtf8AsItIs() throws {
        let data = Data(#"{"a":"\ud800","b":[1e400],"\ud83d\ude00":{"c":"\x"}}"#.utf8)
        #expect(try JsonObjectKeyCheck.repaired(data) == data)
    }

    @Test func repairedReplacesEachInvalidKeyWithItsOwnPlaceholder() throws {
        let data = Data(#"{"a":1,"\ud800":2,"b":{"\x":3,"\udc00" : 4,"c":5}}"#.utf8)

        let repaired = try JsonObjectKeyCheck.repaired(data)

        try JsonObjectKeyCheck.validate(repaired)
        let object = try #require(JSONSerialization.jsonObject(with: repaired) as? [String: Any])
        let inner = try #require(object["b"] as? [String: Any])
        #expect(object["a"] as? Int == 1)
        #expect(object[JsonObjectKeyCheck.placeholderPrefix + "0"] as? Int == 2)
        #expect(inner[JsonObjectKeyCheck.placeholderPrefix + "1"] as? Int == 3)
        #expect(inner[JsonObjectKeyCheck.placeholderPrefix + "2"] as? Int == 4)
        #expect(inner["c"] as? Int == 5)

        #expect(throws: DecodingError.self) { try JSONDecoder().decode(BackupJsonValue.self, from: repaired) }
    }

    /// An invalid key costs the plugin section around it, as on an iOS version where `JSONDecoder` throws, and a typed
    /// decoder ignores it as a key it does not declare.
    @Test func invalidKeyInSettingsCostsOnlyItsPluginSection() throws {
        let json = #"{"language":"de","\ud800":{"x":1},"broken":{"a":{"\x":1}},"kept":{"a":[1,"b"]}}"#

        let settings = try JSONDecoder().decode(SettingsBackup.self, from: JsonObjectKeyCheck.repaired(Data(json.utf8)))

        #expect(settings.currentLanguage == "de")
        #expect(settings.pluginSections == ["kept": .object(["a": .array([.int(1), .string("b")])])])
    }

    @Test func invalidKeyInTokenSettingsIsDropped() throws {
        let json = #"{"token_query_id":"bitcoin","settings":{"derivation":"bip84","\ud800":"x"}}"#

        let token = try JSONDecoder().decode(WalletBackup.EnabledWallet.self, from: JsonObjectKeyCheck.repaired(Data(json.utf8)))

        #expect(token.settings == ["derivation": "bip84"])
    }
}

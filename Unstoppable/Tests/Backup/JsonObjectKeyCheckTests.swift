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

            let repair = try JsonObjectKeyCheck.repair(data)
            #expect(repair.placeholders.isEmpty)
            #expect(try repair.decode(BackupJsonValue.self) == .object(["a": .string("a∺"), "∺": .int(1)]))
        }
    }

    @Test func repairLeavesValidUtf8AsItIs() throws {
        let data = Data(#"{"a":"\ud800","b":[1e400],"\ud83d\ude00":{"c":"\x"}}"#.utf8)

        let repair = try JsonObjectKeyCheck.repair(data)

        #expect(repair.data == data)
        #expect(repair.placeholders.isEmpty)
    }

    @Test func repairReplacesEachInvalidKeyWithItsOwnPlaceholder() throws {
        let data = Data(#"{"a":1,"\ud800":2,"b":{"\x":3,"\udc00" : 4,"c":5}}"#.utf8)

        let repair = try JsonObjectKeyCheck.repair(data)

        try JsonObjectKeyCheck.validate(repair.data)
        #expect(repair.placeholders.count == 3)
        let object = try #require(JSONSerialization.jsonObject(with: repair.data) as? [String: Any])
        let inner = try #require(object["b"] as? [String: Any])
        #expect(object["a"] as? Int == 1)
        #expect(inner["c"] as? Int == 5)
        #expect(object.keys.filter(repair.placeholders.contains).compactMap { object[$0] as? Int } == [2])
        #expect(Set(inner.keys.filter(repair.placeholders.contains).compactMap { inner[$0] as? Int }) == [3, 4])

        #expect(throws: DecodingError.self) { try repair.decode(BackupJsonValue.self) }
    }

    /// A valid key with the text of a placeholder is a key: only the placeholders a repair put in count.
    @Test func validKeyThatLooksLikeAPlaceholderIsKept() throws {
        let key = "\u{FFFF}invalid-key-0"
        let section = Data(#"{"\uffffinvalid-key-0":1}"#.utf8)

        #expect(try BackupJsonValue(data: section) == .object([key: .int(1)]))
        #expect(try JsonObjectKeyCheck.repair(section).decode(BackupJsonValue.self) == .object([key: .int(1)]))

        let json = #"{"\ud800":{"x":1},"plugin":{"\uffffinvalid-key-0":1},"\uffffinvalid-key-1":{"y":2}}"#
        let settings = try JsonObjectKeyCheck.repair(Data(json.utf8)).decode(SettingsBackup.self)
        #expect(settings.pluginSections == ["plugin": .object([key: .int(1)]), "\u{FFFF}invalid-key-1": .object(["y": .int(2)])])

        let token = try JsonObjectKeyCheck.repair(Data(#"{"token_query_id":"bitcoin","settings":{"\uffffinvalid-key-0":"x","\ud800":"y"}}"#.utf8))
            .decode(WalletBackup.EnabledWallet.self)
        #expect(token.settings == [key: "x"])
    }

    /// An invalid key costs the plugin section around it, as on an iOS version where `JSONDecoder` throws, and a typed
    /// decoder ignores it as a key it does not declare.
    @Test func invalidKeyInSettingsCostsOnlyItsPluginSection() throws {
        let json = #"{"language":"de","\ud800":{"x":1},"broken":{"a":{"\x":1}},"kept":{"a":[1,"b"]}}"#

        let settings = try JsonObjectKeyCheck.repair(Data(json.utf8)).decode(SettingsBackup.self)

        #expect(settings.currentLanguage == "de")
        #expect(settings.pluginSections == ["kept": .object(["a": .array([.int(1), .string("b")])])])
    }

    @Test func invalidKeyInTokenSettingsIsSkippedBeforeItsValueIsRead() throws {
        for json in [
            #"{"token_query_id":"bitcoin","settings":{"derivation":"bip84","\ud800":"x"}}"#,
            #"{"token_query_id":"bitcoin","settings":{"derivation":"bip84","\ud800":42}}"#,
        ] {
            let token = try JsonObjectKeyCheck.repair(Data(json.utf8)).decode(WalletBackup.EnabledWallet.self)
            #expect(token.settings == ["derivation": "bip84"])
        }

        let other = try JsonObjectKeyCheck.repair(Data(#"{"token_query_id":"bitcoin","settings":{"derivation":"bip84","other":42}}"#.utf8))
            .decode(WalletBackup.EnabledWallet.self)
        #expect(other.settings.isEmpty)
    }
}

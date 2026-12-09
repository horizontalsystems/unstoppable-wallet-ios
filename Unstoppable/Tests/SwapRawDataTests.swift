import Foundation
import Testing
@testable import WalletCore

struct SwapRawDataTests {
    private static let columns: [(name: String, value: String?)] = [
        (name: "uid", value: "swap-1"),
        (name: "txHash", value: nil),
        (name: "toAddress", value: "addr"),
    ]

    @Test func nullColumnIsWrittenAsEmptyValue() {
        let text = SwapRawData.text(columns: Self.columns)
        let lines = text.components(separatedBy: "\n")

        #expect(lines.count == 4)
        #expect(Array(lines.prefix(3)) == ["uid: swap-1", "txHash: ", "toAddress: addr"])
        #expect(lines[3].hasPrefix("checksum: "))
        #expect(!text.hasSuffix("\n"))
    }

    @Test func checksumIsTheSha256PrefixOfTheLinesAboveIt() throws {
        let text = SwapRawData.text(columns: Self.columns)
        let separator = try #require(text.range(of: "\nchecksum: ", options: .backwards))
        let body = String(text[..<separator.lowerBound])
        let checksum = String(text[separator.upperBound...])

        #expect(checksum == SwapRawData.checksum(body: body))
        #expect(checksum.count == 16)
        #expect(checksum.allSatisfy { "0123456789abcdef".contains($0) })
    }

    @Test func checksumMatchesTheKnownSha256Vector() {
        #expect(SwapRawData.checksum(body: "abc") == "ba7816bf8f01cfea")
    }

    @Test func checksumChangesWhenAColumnChanges() {
        var changed = Self.columns
        changed[2] = (name: "toAddress", value: "adds")

        let original = SwapRawData.text(columns: Self.columns)
        let altered = SwapRawData.text(columns: changed)

        #expect(original.components(separatedBy: "\n").last != altered.components(separatedBy: "\n").last)
    }
}

import Foundation
import class stellarsdk.Seed
import Testing
@testable import WalletCore

/// The decoder reads the same keys as the Stellar SDK, which decides whether a key can be imported.
struct StellarSecretSeedTests {
    /// SEP-5 test 1.
    private static let secretSeed = "SBGWSG6BTNCKCOB3DIFBGCVMUPQFYPA2G4O34RMTB343OYPXU5DJDVMN"

    private static let accepted: [String] = [
        secretSeed,
        // wrong checksum
        "\(without(1))A",
        "\(without(3))777",
        // lowercase after the S
        "S\(from(1).lowercased())",
        "SbGw\(from(4))",
        // another version byte: its low bits are in the second character
        "S7\(from(2))",
        // padding
        "\(secretSeed)=",
        "\(secretSeed)===",
        "\(secretSeed)====",
        "\(secretSeed)======",
        // all of them
        "S7\(from(2).dropLast().lowercased())a=",
    ]

    private static let rejected: [String] = [
        "",
        "S",
        "SECRET",
        "=",
        // another first character
        secretSeed.lowercased(),
        "G\(from(1))",
        // another length
        without(1),
        "\(without(1))=",
        without(2),
        "\(secretSeed)A",
        "\(secretSeed)AA",
        "\(secretSeed)AAAAAAAA",
        // a padding base32 does not have
        "\(secretSeed)==",
        "\(secretSeed)=====",
        "\(secretSeed)=======",
        "\(secretSeed)========",
        // characters out of the alphabet
        "\(without(1))0",
        "\(without(1))1",
        "\(without(1))8",
        "\(without(1))\u{E1}",
        "\(without(2))\u{E1}",
        "\(without(1))\u{212A}",
        "SBGW=\(from(5))",
        "SBGW \(from(5))",
        "\(secretSeed)\n",
        " \(secretSeed)",
        "\(secretSeed)=\n",
        "\(secretSeed)\u{301}",
    ]

    private static func from(_ offset: Int) -> String {
        String(secretSeed.dropFirst(offset))
    }

    private static func without(_ lastCount: Int) -> String {
        String(secretSeed.dropLast(lastCount))
    }

    @Test(arguments: accepted)
    func acceptsWhatTheSdkAccepts(secret: String) throws {
        let expected = try Data(Seed(secret: secret).bytes)

        #expect(StellarSecretSeed.decode(secret) == expected)
    }

    @Test(arguments: rejected)
    func rejectsWhatTheSdkRejects(secret: String) {
        #expect((try? Seed(secret: secret)) == nil)
        #expect(StellarSecretSeed.decode(secret) == nil)
    }
}

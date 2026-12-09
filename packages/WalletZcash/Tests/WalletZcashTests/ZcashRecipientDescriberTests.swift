import Testing
import WalletCore
@testable import WalletZcash

/// What the SDK reads from a typed recipient for the swap route checks, on mainnet whatever network the host is set to.
/// The decision table over these descriptions is pinned by the app's `USwapAddressRulesTests`, with the same fixtures.
struct ZcashRecipientDescriberTests {
    private static let transparentAddress = "t1RBzFrCTWSZe3FJbDewtveUMRX2og4kKph"
    // ZIP 320 example: the TEX form of t1VmmGiyjVNeCjxDZzg7vZmd99WyzVby9yC
    private static let texAddress = "tex1s2rt77ggv6q989lr49rkgzmh5slsksa9khdgte"
    private static let saplingAddress = "zs1jpd8u7zghtq5eg48l384y6fpy7cr0xmqehnw5mujpm8v2u7jr9a3j7luftqpthf6a8f720vdfyn"
    /// Orchard and Sapling receivers, no transparent one.
    private static let shieldedUnifiedAddress = "u14lms6q2sg984hhng068lqesatnak86mlg297x0qkqsvkqgk2m7dyj5x2grlku3adg2tq6trl5ue3vce7c3jnu5808kw9lsr890kfetrg524q4pgcn4zcnp84na85453pz67cjfy4sx7y6z6zc9t7666utasw5mehe9r2dwwcrgzp94ah"
    /// Orchard, Sapling and transparent receivers.
    private static let fullUnifiedAddress = "u1pg2aaph7jp8rpf6yhsza25722sg5fcn3vaca6ze27hqjw7jvvhhuxkpcg0ge9xh6drsgdkda8qjq5chpehkcpxf87rnjryjqwymdheptpvnljqqrjqzjwkc2ma6hcq666kgwfytxwac8eyex6ndgr6ezte66706e3vaqrd25dzvzkc69kw0jgywtd0cmq52q5lkw6uh7hyvzjse8ksx"

    private static func describe(_ address: String) -> SwapRecipientDescription? {
        ZcashRecipientDescriber.describe(address, network: .mainnet)
    }

    @Test func readsEachAddressKind() {
        #expect(Self.describe(Self.transparentAddress) == SwapRecipientDescription(kind: .transparent))
        #expect(Self.describe(Self.texAddress) == SwapRecipientDescription(kind: .tex))
        #expect(Self.describe(Self.saplingAddress) == SwapRecipientDescription(kind: .sapling))
    }

    @Test func readsTheReceiversOfAUnifiedAddress() {
        let orchard = ZcashReceiver.orchard.rawValue
        let sapling = ZcashReceiver.sapling.rawValue
        let transparent = ZcashReceiver.transparent.rawValue

        #expect(Self.describe(Self.shieldedUnifiedAddress) == SwapRecipientDescription(kind: .unified, receivers: [orchard, sapling]))
        #expect(Self.describe(Self.fullUnifiedAddress) == SwapRecipientDescription(kind: .unified, receivers: [orchard, sapling, transparent]))
    }

    @Test func readsNothingFromWhatIsNotAZcashAddress() {
        #expect(Self.describe("0x1234567890abcdef1234567890abcdef12345678") == nil)
        #expect(Self.describe("") == nil)
    }
}

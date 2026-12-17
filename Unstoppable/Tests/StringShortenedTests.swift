import Testing
@testable import WalletCore

/// The display shortening of addresses and ids: a known scheme (`bitcoincash:`, `ecash:`) kept whole, then the first six
/// and last six characters of the rest around a single ellipsis character. Every expectation is a literal, so a change
/// of the format fails here
struct StringShortenedTests {
    @Test func countsHexPrefix() {
        #expect("0x95222290dd7278aa3ddd389cc1e1d165cc4bafe5".shortened == "0x9522\u{2026}4bafe5")
    }

    @Test(arguments: [
        ("bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh", "bc1qxy\u{2026}hx0wlh"),
        ("ltc1qg82tjwgcvnyq9ah9vgrs2s5ljvyqy0yqcchmz7", "ltc1qg\u{2026}cchmz7"),
        ("bnb1grpf0955h0ykzq3ar5nmum7y6gdfl6lxfn46h2", "bnb1gr\u{2026}fn46h2"),
        (
            "xpub6CUGRUonZSQ4TWtTMmzXdrXDtypWKiKrhko4egpiMZbpiaQL2jkwSB1icqYh2cfDfVxdx4df189oLKnC5fSwqPfgyP3hooxujYzAu3fDVmz",
            "xpub6C\u{2026}3fDVmz"
        ),
    ])
    func countsCommonAddressPrefixes(value: String, expected: String) {
        #expect(value.shortened == expected)
    }

    @Test(arguments: [
        ("ecash:qz6sy9fq66yvfl5mvpfv3v2nqw5pervvkc425nj9g0", "ecash:qz6sy9\u{2026}5nj9g0"),
        ("bitcoincash:qz6sy9fq66yvfl5mvpfv3v2nqw5pervvkc425nj9g0", "bitcoincash:qz6sy9\u{2026}5nj9g0"),
        ("BITCOINCASH:QZ6SY9FQ66YVFL5MVPFV3V2NQW5PERVVKC425NJ9G0", "BITCOINCASH:QZ6SY9\u{2026}5NJ9G0"),
        ("eCash:qz6sy9fq66yvfl5mvpfv3v2nqw5pervvkc425nj9g0", "eCash:qz6sy9\u{2026}5nj9g0"),
    ])
    func keepsKnownScheme(value: String, expected: String) {
        #expect(value.shortened == expected)
    }

    @Test(arguments: [
        ("Permit2 (Uniswap, verified):0x95222290dd7278aa3ddd389cc1e1d165cc4bafe5", "Permit\u{2026}4bafe5"),
        ("uniswap-verified:0x95222290dd7278aa3ddd389cc1e1d165cc4bafe5", "uniswa\u{2026}4bafe5"),
        ("eip155:1:0x95222290dd7278aa3ddd389cc1e1d165cc4bafe5", "eip155\u{2026}4bafe5"),
        ("a:b:0123456789abcdefghijklmnopqrstuvwxyzABCD", "a:b:01\u{2026}yzABCD"),
        ("ethereum:0x95222290dd7278aa3ddd389cc1e1d165cc4bafe5", "ethere\u{2026}4bafe5"),
    ])
    func countsUnknownPrefixInBody(value: String, expected: String) {
        #expect(value.shortened == expected)
    }

    @Test(arguments: [
        "abcdefghijklm",
        "ecash:abcdefghijklm",
        "alice.near",
        "",
        "ecash:",
    ])
    func keepsShortValues(value: String) {
        #expect(value.shortened == value)
    }

    @Test func shortensFourteenCharacterBody() {
        #expect("abcdefghijklmn".shortened == "abcdef\u{2026}ijklmn")
    }

    @Test func separatorIsSingleEllipsis() {
        let shortened = "0x95222290dd7278aa3ddd389cc1e1d165cc4bafe5".shortened

        #expect(String.shortenedSeparator == "\u{2026}")
        #expect(shortened.contains("\u{2026}"))
        #expect(!shortened.contains("..."))
    }

    @Test(arguments: [
        ("98793cd91a3f870fb126f66285808c7e094afcfc4eda8a970f6648cdf0dbd6de", "98793c\u{2026}dbd6de"),
        ("GA7QYNF7SOWQ3GLR2BGMZEHXAVIRZA4KVWLTJJFC7MGXUA74P7UJVSGZ", "GA7QYN\u{2026}UJVSGZ"),
    ])
    func shortensNearAndStellarAccounts(value: String, expected: String) {
        #expect(value.shortened == expected)
    }
}

import Testing
@testable import WalletCore

/// Which of the user's own wallet addresses the address page offers as recipients, and which filter a swap recipient
/// page applies for a route's Zcash rule.
struct OtherWalletAddressesTests {
    private typealias Rule = OtherWalletAddresses.ZcashRecipientRule

    private static let unifiedKind = ZcashAddressKind.unified(receivers: ["orchard"], requiresOneOf: ["orchard"])

    // MARK: items(candidates:excluding:)

    @Test func dropsCandidatesWithoutAddress() {
        let items = OtherWalletAddresses.items(
            candidates: [
                (accountId: "1", name: "A", address: nil),
                (accountId: "2", name: "B", address: ""),
                (accountId: "3", name: "C", address: "addr-c"),
            ],
            excluding: nil
        )

        #expect(items.map(\.accountId) == ["3"])
    }

    @Test func dropsSenderAddressCaseInsensitively() {
        let items = OtherWalletAddresses.items(
            candidates: [
                (accountId: "1", name: "A", address: "0xAbCdEf"),
                (accountId: "2", name: "B", address: "0x123456"),
            ],
            excluding: "0xabcdef"
        )

        #expect(items.map(\.accountId) == ["2"])
    }

    @Test func keepsEverythingWithoutSenderAddress() {
        let items = OtherWalletAddresses.items(
            candidates: [
                (accountId: "1", name: "A", address: "a"),
                (accountId: "2", name: "B", address: "b"),
            ],
            excluding: nil
        )

        #expect(items.count == 2)
    }

    @Test func sortsByLowercasedNameThenAccountId() {
        let items = OtherWalletAddresses.items(
            candidates: [
                (accountId: "3", name: "beta", address: "x"),
                (accountId: "2", name: "Alpha", address: "y"),
                (accountId: "1", name: "alpha", address: "z"),
                (accountId: "4", name: "Gamma", address: "w"),
            ],
            excluding: nil
        )

        #expect(items.map(\.accountId) == ["1", "2", "3", "4"])
    }

    @Test func keepsTwoWalletsSharingOneAddress() {
        let items = OtherWalletAddresses.items(
            candidates: [
                (accountId: "1", name: "A", address: "same"),
                (accountId: "2", name: "B", address: "same"),
            ],
            excluding: nil
        )

        #expect(items.map(\.accountId) == ["1", "2"])
    }

    @Test func emptyCandidatesGiveEmptyList() {
        #expect(OtherWalletAddresses.items(candidates: [], excluding: "x").isEmpty)
    }

    // MARK: zcashKinds(purpose:rule:parserFilter:)

    @Test func sendOffersShielded() {
        #expect(OtherWalletAddresses.zcashKinds(purpose: .send, rule: nil, parserFilter: nil) == [.shielded])
        #expect(OtherWalletAddresses.zcashKinds(purpose: .send, rule: nil, parserFilter: .zCashTypes(.shielded)) == [.shielded])
    }

    @Test func sendWithTransparentFilterOffersTransparent() {
        #expect(OtherWalletAddresses.zcashKinds(purpose: .send, rule: nil, parserFilter: .zCashTypes(.transparent)) == [.transparent])
    }

    @Test func sendIgnoresRule() {
        let rule = Rule(kind: .transparent, acceptsTransparent: true)
        #expect(OtherWalletAddresses.zcashKinds(purpose: .send, rule: rule, parserFilter: nil) == [.shielded])
    }

    @Test func swapWithoutRuleOffersTransparent() {
        #expect(OtherWalletAddresses.zcashKinds(purpose: .swap, rule: nil, parserFilter: nil) == [.transparent])
        #expect(OtherWalletAddresses.zcashKinds(purpose: .swap, rule: nil, parserFilter: .zCashTypes(.transparent)) == [.transparent])
    }

    @Test func swapWithoutRuleAndShieldedFilterOffersUnified() {
        #expect(OtherWalletAddresses.zcashKinds(purpose: .swap, rule: nil, parserFilter: .zCashTypes(.shielded)) == [.unified])
    }

    @Test func swapTransparentRule() {
        let accepting = Rule(kind: .transparent, acceptsTransparent: true)
        let refusing = Rule(kind: .transparent, acceptsTransparent: false)

        #expect(OtherWalletAddresses.zcashKinds(purpose: .swap, rule: accepting, parserFilter: .zCashTypes(.transparent)) == [.transparent])
        #expect(OtherWalletAddresses.zcashKinds(purpose: .swap, rule: refusing, parserFilter: nil).isEmpty)
    }

    @Test func swapUnifiedRuleRefusingTransparentOffersUnified() {
        let rule = Rule(kind: Self.unifiedKind, acceptsTransparent: false)
        #expect(OtherWalletAddresses.zcashKinds(purpose: .swap, rule: rule, parserFilter: .zCashTypes(.shielded)) == [.unified])
    }

    @Test func swapUnifiedRuleAcceptingTransparentOffersUnifiedThenTransparent() {
        let rule = Rule(kind: Self.unifiedKind, acceptsTransparent: true)

        #expect(OtherWalletAddresses.zcashKinds(purpose: .swap, rule: rule, parserFilter: nil) == [.unified, .transparent])
        #expect(OtherWalletAddresses.zcashKinds(purpose: .swap, rule: rule, parserFilter: .zCashTypes(.transparent)) == [.transparent])
    }

    @Test func swapNeverOffersShielded() {
        let rules: [Rule?] = [
            nil,
            Rule(kind: .transparent, acceptsTransparent: true),
            Rule(kind: .transparent, acceptsTransparent: false),
            Rule(kind: Self.unifiedKind, acceptsTransparent: true),
            Rule(kind: Self.unifiedKind, acceptsTransparent: false),
        ]
        let filters: [AddressParserFactory.ParserFilter?] = [nil, .zCashTypes(.transparent), .zCashTypes(.shielded)]

        for rule in rules {
            for filter in filters {
                #expect(!OtherWalletAddresses.zcashKinds(purpose: .swap, rule: rule, parserFilter: filter).contains(.shielded))
            }
        }
    }

    // MARK: ZcashRecipientRule.parserFilter

    @Test func transparentRuleFiltersTransparentOnly() {
        let filter = Rule(kind: .transparent, acceptsTransparent: true).parserFilter

        guard case .zCashTypes(.transparent) = filter else {
            Issue.record("expected the transparent-only filter, got \(String(describing: filter))")
            return
        }
    }

    @Test func unifiedRuleAcceptingTransparentHasNoFilter() {
        #expect(Rule(kind: Self.unifiedKind, acceptsTransparent: true).parserFilter == nil)
    }

    @Test func unifiedRuleRefusingTransparentFiltersShieldedOnly() {
        let filter = Rule(kind: Self.unifiedKind, acceptsTransparent: false).parserFilter

        guard case .zCashTypes(.shielded) = filter else {
            Issue.record("expected the shielded-only filter, got \(String(describing: filter))")
            return
        }
    }
}

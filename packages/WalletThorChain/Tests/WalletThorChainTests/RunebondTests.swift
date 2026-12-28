import BigInt
import Foundation
import Testing
import ThorChainKit
@testable import WalletCore
@testable import WalletThorChain

/// The JSON is cut from answers of the live RUNEBond API.
struct RunebondTests {
    private static let user = "thor1sd8lwwedynx0ysnkmt7ajudelj6rkr5h45469d"
    private static let node = "thor13670n6knuqzmhvkz09g7tcskj4afmwmepqrcxw"
    private static let otherNode = "thor1a7vpyxt4wkyl9fdd7mumnt8s6v4akq8ucx450x"
    private static let now = Date(timeIntervalSince1970: 1_798_000_000)
    private static let hour: TimeInterval = 3600
    private static let day: TimeInterval = 24 * 3600

    // MARK: - config

    @Test func configIsRead() throws {
        let config = try #require(try Self.config(address: RunebondConfig.address, amount: "10000000"))

        #expect(config == RunebondConfig(minAmount: Self.decimal("0.1"), requestExpiryDays: 15))
        #expect(config == .default)
    }

    /// whoever can change the answer must not be able to choose the address, or an amount without a bound
    @Test func configThatCannotBeTrustedIsRefused() throws {
        #expect(try Self.config(address: nil, amount: "10000000") == nil)
        #expect(try Self.config(address: Self.user, amount: "10000000") == nil)
        #expect(try Self.config(address: RunebondConfig.address.uppercased(), amount: "10000000") == nil)
        #expect(try Self.config(address: RunebondConfig.address + "x", amount: "10000000") == nil)
        #expect(try Self.config(address: RunebondConfig.address, amount: nil) == nil)
        #expect(try Self.config(address: RunebondConfig.address, amount: "0") == nil)
        #expect(try Self.config(address: RunebondConfig.address, amount: "100000001") == nil)
        #expect(try Self.config(address: RunebondConfig.address, amount: "100000000")?.minAmount == 1)
    }

    // MARK: - nodes

    @Test func nodesAreReadInTheOrderGiven() throws {
        let nodes = try #require(try Self.nodes("""
        {"nodeAddress":"thor1txggeaqt0jd76wyxg70re4ln6ww3hdujzhdjdl","name":"Valhalla","description":null,
         "logoUrl":"https://api.runebond.com/api/images/Qm/logo","profileUrl":"https://thor1tx.runebond.com",
         "minBond":"1000000000000","targetTotalBond":"100000000000000","feeBps":500},
        {"nodeAddress":"\(Self.node)","name":"RUNEBond","description":"Official RUNEBond node.","logoUrl":"http://insecure.example/logo",
         "profileUrl":null,"minBond":"100000000000","targetTotalBond":null,"feeBps":1484}
        """))

        #expect(nodes.map(\.name) == ["Valhalla", "RUNEBond"])
        #expect(nodes[0].minBond == 10000)
        #expect(nodes[0].targetTotalBond == 1_000_000)
        #expect(nodes[0].feePercent == 5)
        #expect(nodes[0].logoUrl == "https://api.runebond.com/api/images/Qm/logo")
        #expect(nodes[1].targetTotalBond == nil)
        #expect(nodes[1].logoUrl == nil)
        #expect(nodes[1].feePercent == Self.decimal("14.84"))
    }

    @Test func nodesThatDoNotParseAreLeftOut() throws {
        let nodes = try #require(try Self.nodes("""
        null,
        {"nodeAddress":"not an address","minBond":"1","feeBps":100},
        {"nodeAddress":"\(Self.node)","minBond":"-5","feeBps":100},
        {"nodeAddress":"\(Self.node)","minBond":"1.5","feeBps":100},
        {"nodeAddress":"\(Self.node)","minBond":"100","feeBps":20000},
        {"nodeAddress":"\(Self.node)","name":"  ","minBond":"100","feeBps":0},
        {"nodeAddress":"\(Self.node)","name":"Duplicate","minBond":"100","feeBps":0}
        """))

        #expect(nodes.count == 1)
        #expect(nodes.first?.name == nil)
        // an answer without a list is not an empty directory
        #expect(try RunebondMapper.nodes(Self.decode("{}")) == nil)
    }

    @Test func aNodeOfAnotherShapeDoesNotFailTheList() throws {
        let nodes = try #require(try Self.nodes("""
        {"nodeAddress":"\(Self.node)","minBond":"100","feeBps":"500"},
        "a string", 5, [], null,
        {"nodeAddress":"\(Self.otherNode)","minBond":"100","feeBps":500}
        """))

        #expect(nodes.map(\.nodeAddress) == [Self.otherNode])
        // a list of another shape is no list
        #expect(throws: DecodingError.self) { let _: RunebondListedNodesResponse = try Self.decode("{\"nodes\":{}}") }
    }

    @Test func aListWithoutAReadableNodeIsNotAnEmptyDirectory() throws {
        #expect(try Self.nodes("\"a string\", 5, null, {\"nodeAddress\":\"\(Self.node)\",\"minBond\":\"100\",\"feeBps\":\"500\"}") == nil)
        #expect(try Self.nodes("{\"nodeAddress\":\"not an address\",\"minBond\":\"100\",\"feeBps\":500}") == nil)
        #expect(try Self.nodes("") == [])
    }

    @Test func addressIsCheckedInFullAndKeptInOneForm() {
        #expect(RunebondMapper.address(Self.node) == Self.node)
        #expect(RunebondMapper.address(Self.node.uppercased()) == Self.node)
        #expect(RunebondMapper.address(String(Self.node.dropLast()) + "q") == nil)
        #expect(RunebondMapper.address("maya1" + Self.node.dropFirst(5)) == nil)
        #expect(RunebondMapper.address("thor1") == nil)
        #expect(RunebondMapper.address(nil) == nil)
    }

    @Test func nameIsOneShortLine() throws {
        func name(_ value: String) throws -> String? {
            try Self.node(name: value).name
        }

        #expect(try name("  Valhalla\n") == "Valhalla")
        #expect(try name("Real Node\n\n\tActive") == "Real Node Active")
        #expect(try name("a\u{200B}b") == "a b")
        #expect(try name(String(repeating: "x", count: 500))?.count == 40)
        // one character with any number of marks on it is not one character long
        #expect(try name("a" + String(repeating: "\u{0301}", count: 500))?.unicodeScalars.count == 40)
        #expect(try name("\n \t") == nil)
    }

    @Test func descriptionKeepsParagraphsButNoHiddenCharacters() throws {
        func description(_ value: String) throws -> String? {
            try Self.node(description: value).description
        }

        #expect(try description("  First.\n\n\n\n\nSecond.\n") == "First.\n\nSecond.")
        #expect(try description("Send to \u{202E}thor1\u{200B}abc") == "Send to thor1abc")
        #expect(try description(String(repeating: "x", count: 5000))?.count == 600)
        #expect(try description("\u{200B}\n") == nil)
    }

    @Test func linksAreTakenFromRunebondHostsOnly() throws {
        func link(_ value: String) throws -> String? {
            try Self.node(logoUrl: value).logoUrl
        }

        for url in ["https://runebond.com/a.png", "https://api.runebond.com/api/images/Qm/logo"] {
            #expect(try link(url) == url)
        }

        for url in [
            "http://runebond.com/a.png", "https://tracker.example/pixel.png", "https://runebond.com.evil.example/a", "https://evilrunebond.com/a",
            "https://runebond.com@evil.example/a", "https://user@runebond.com/a", "https://evil.example/runebond.com", "not a url", "javascript:alert(1)",
        ] {
            #expect(try link(url) == nil, "\(url)")
        }
    }

    // MARK: - requests and rewards

    @Test func requestsAreReadWithEachStatus() throws {
        let statuses = ["pending", "approved", "bonded", "rejected", "on hold"]
        let requests = try #require(try Self.requests(statuses.map { Self.requestJson(status: $0, expiresAt: "2026-12-30T21:50:29.386Z") }))

        #expect(requests.map(\.status) == [.pending, .approved, .bonded, .rejected, .unknown])
        #expect(requests[0].nodeAddress == Self.node)
        #expect(requests[0].intendedBond == 2800)
        #expect(try abs(#require(requests[0].requestedAt).timeIntervalSince1970 - 1_797_371_429.386) < 0.001)
        #expect(try abs(#require(requests[0].expiresAt).timeIntervalSince1970 - 1_798_667_429.386) < 0.001)
    }

    /// one time that cannot be held must not take the rest of the list down with it
    @Test func aTimeThatCannotBeReadIsUnknown() throws {
        for time in ["+999999999-12-31T23:59:59Z", "soon", ""] {
            let requests = try #require(try Self.requests([Self.requestJson(status: "pending", expiresAt: time), Self.requestJson(status: "approved")]))
            #expect(requests.count == 2)
            #expect(requests[0].expiresAt == nil)
        }

        #expect(try Self.requests([Self.requestJson(status: "pending", expiresAt: "2026-12-30T21:50:29Z")])?.first?.expiresAt != nil)
    }

    /// an answer gone wrong is not "no requests": that would let the user pay for one that is already waiting
    @Test func requestsAboutAnotherAddressAreNotTaken() throws {
        #expect(try Self.requests([Self.requestJson(status: "pending")], address: Self.otherNode) == nil)
        #expect(try RunebondMapper.requests(address: Self.user, response: Self.decode("{\"requests\":[]}")) == nil)
        #expect(try RunebondMapper.requests(address: Self.user, response: Self.decode("{\"address\":\"\(Self.user)\"}")) == nil)
        #expect(try Self.requests([]) == [])
        #expect(try Self.requests([Self.requestJson(status: "pending", provider: Self.otherNode), Self.requestJson(status: "approved")])?.map(\.status) == [.approved])
    }

    /// the answer is about the address already: a request left out for that could be paid for a second time
    @Test func aRequestThatNamesNoProviderIsKept() throws {
        let named = Self.requestJson(status: "pending")
        let field = "\"providerAddress\":\"\(Self.user)\""

        for provider in ["\"providerAddress\":null", "\"providerAddress\":\"\"", "\"other\":null"] {
            let requests = try Self.requests([named.replacingOccurrences(of: field, with: provider)])
            #expect(requests?.map(\.status) == [.pending], "\(provider)")
            #expect(requests?.first?.nodeAddress == Self.node)
        }
    }

    /// a rejection lets the user pay again: one that may be somebody else's must not
    @Test func aRejectionThatNamesNoProviderDoesNotReleaseTheNode() throws {
        func check(provider: String) throws -> (status: WhitelistRequest.Status, pending: Bool) {
            let requests = try #require(try Self.requests([Self.requestJson(status: "rejected", provider: provider)]))
            let request = try #require(requests.first)
            let requestedAt = try #require(request.requestedAt)
            // sent before the reported entry, which therefore stands in for it
            let sent = SentWhitelistRequest(nodeAddress: Self.node, intendedBond: 2800, txId: "own", sentAt: requestedAt.addingTimeInterval(-60))
            let now = requestedAt.addingTimeInterval(Self.hour)

            return (request.status, WhitelistRequestRules.isPending(requests: requests, sent: [sent], nodeAddress: Self.node, now: now))
        }

        let unnamed = try check(provider: "")
        #expect(unnamed.status == .unknown)
        #expect(unnamed.pending)

        let named = try check(provider: Self.user)
        #expect(named.status == .rejected)
        #expect(!named.pending)
    }

    /// it may be somebody else's: a newer one must not hide the request that is waiting
    @Test func aRequestThatNamesNoProviderGivesWayToOneThatNamesTheAddress() throws {
        let named = Self.requestJson(status: "pending")

        for status in ["rejected", "bonded"] {
            let unnamed = Self.requestJson(status: status, provider: "").replacingOccurrences(of: "2026-12-15T", with: "2026-12-17T")
            let onlyRecord = unnamed.replacingOccurrences(of: Self.node, with: Self.otherNode)

            for entries in [[named, unnamed, onlyRecord], [unnamed, named, onlyRecord]] {
                let requests = try #require(try Self.requests(entries))
                #expect(requests.map(\.nodeAddress) == [Self.node, Self.otherNode], "\(status)")
                #expect(requests.first?.status == .pending, "\(status)")

                // three days after the wallet's own send, which no longer counts by itself
                let requestedAt = try #require(requests.first?.requestedAt)
                let sent = SentWhitelistRequest(nodeAddress: Self.node, intendedBond: 2800, txId: "68AA", sentAt: requestedAt)
                let now = requestedAt.addingTimeInterval(3 * Self.day)
                #expect(WhitelistRequestRules.isPending(requests: requests, sent: [sent], nodeAddress: Self.node, now: now), "\(status)")
            }
        }
    }

    /// it may be this address's own: an earlier rejection must not let the user pay again
    @Test func aWaitingRequestThatNamesNoProviderIsKept() throws {
        let named = Self.requestJson(status: "rejected")
        let unnamed = Self.requestJson(status: "pending", provider: "")
            .replacingOccurrences(of: "2026-12-15T", with: "2026-12-17T").replacingOccurrences(of: "68AA", with: "68BB")

        for entries in [[named, unnamed], [unnamed, named]] {
            let requests = try #require(try Self.requests(entries))
            #expect(requests.count == 2)

            let rejected = try #require(requests.first { $0.status == .rejected })
            let pending = try #require(requests.first { $0.status == .pending })
            #expect(WhitelistRequestRules.latest(requests: requests, nodeAddress: Self.node) == pending)

            // the wallet's own send is over a day old and no longer counts by itself
            let sent = try SentWhitelistRequest(nodeAddress: Self.node, intendedBond: 2800, txId: "68AA", sentAt: #require(rejected.requestedAt))
            let now = sent.sentAt.addingTimeInterval(3 * Self.day)
            #expect(WhitelistRequestRules.isPending(requests: requests, sent: [sent], nodeAddress: Self.node, now: now))
        }
    }

    /// the one left out could be waiting, and the user would pay for a second
    @Test func aRequestOfAnotherShapeFailsTheList() {
        let malformed = Self.requestJson(status: "pending").replacingOccurrences(of: "\"280000000000\"", with: "280000000000")

        #expect(throws: DecodingError.self) { try Self.requests([Self.requestJson(status: "rejected"), malformed]) }
    }

    @Test func rewardsAreReadForTheAddressOnly() throws {
        func rewards(total: String, byNode: String) throws -> RunebondRewards? {
            try RunebondMapper.rewards(address: Self.user, total: Self.decode(total), byNode: Self.decode(byNode))
        }

        let total = "{\"address\":\"\(Self.user)\",\"totals\":{\"totalPaid\":\"128759815511\"}}"
        let byNode = """
        {"address":"\(Self.user)","nodes":[{"nodeAddress":"\(Self.node)","totalPaid":"0"},
        {"nodeAddress":"\(Self.otherNode)","totalPaid":"128759815511"},{"nodeAddress":"\(Self.otherNode)-","totalPaid":"5"},
        {"nodeAddress":"\(Self.node)","totalPaid":7},null]}
        """

        let result = try #require(try rewards(total: total, byNode: byNode))
        #expect(result.total == Self.decimal("1287.59815511"))
        #expect(result.byNode == [Self.node: 0, Self.otherNode: Self.decimal("1287.59815511")])

        #expect(try rewards(total: "{\"address\":\"\(Self.user)\",\"totals\":{}}", byNode: byNode) == nil)
        #expect(try rewards(total: total.replacingOccurrences(of: Self.user, with: Self.node), byNode: byNode) == nil)
        #expect(try rewards(total: total, byNode: "{\"address\":\"\(Self.node)\",\"nodes\":[]}") == nil)
    }

    // MARK: - memo

    @Test func memoIsBuiltFromAnExactAmountOnly() {
        func memo(_ amount: String?) -> String? {
            WhitelistRequestRules.memo(amount: amount.map { Self.decimal($0) }, nodeAddress: Self.node, providerAddress: Self.user, decimals: 8)
        }

        #expect(memo("1000") == "TB:WHT:\(Self.node):\(Self.user):100000000000")
        #expect(memo("0.00000001") == "TB:WHT:\(Self.node):\(Self.user):1")
        #expect(memo("0") == nil)
        #expect(memo(nil) == nil)
        #expect(memo("1000.000000001") == nil)
    }

    @Test func memoIsReadForThisWalletOnly() {
        func node(_ memo: String?) -> String? {
            RunebondMemo.parse(memo, walletAddress: Self.user)?.nodeAddress
        }

        #expect(node("TB:WHT:\(Self.node):\(Self.user):50000000000") == Self.node)
        #expect(node("TB:WHT:\(Self.node):\(Self.user.uppercased()):50000000000") == Self.node)
        #expect(node("TB:WHT:\(Self.node)::50000000000:affiliate") == Self.node)

        for memo in [
            nil, "BOND:\(Self.node)", "TB:DELIST:\(Self.node)", "TB:WHT:\(Self.node)", "TB:WHT::\(Self.user):5", "TB:WHT:\(Self.node):\(Self.user):0",
            "TB:WHT:\(Self.node):\(Self.node):50000000000", "TB:WHT:thor1node:\(Self.user):50000000000",
        ] {
            #expect(node(memo) == nil, "\(memo ?? "nil")")
        }
    }

    // MARK: - requests the wallet sent

    @Test func sentRequestsAreTheWalletsTransfersToRunebond() {
        let memo = "TB:WHT:\(Self.node):\(Self.user):100000000000"
        let sent = RunebondRequests.sent(
            transactions: [
                Self.transfer("A", memo: memo),
                // still on its way: it is the reason not to send another
                Self.transfer("B", memo: "TB:WHT:\(Self.otherNode):\(Self.user):250000000000", status: "pending"),
                Self.transfer("C", memo: "thanks"),
                Self.transfer("D", memo: memo, to: Self.otherNode),
                Self.transfer("E", memo: memo, from: Self.otherNode),
                Self.transfer("F", memo: memo, status: "failed"),
                Self.transfer("0", memo: nil),
            ],
            walletAddress: Self.user, decimals: 8
        )

        #expect(sent.map(\.nodeAddress) == [Self.node, Self.otherNode])
        #expect(sent.map(\.intendedBond) == [1000, 2500])
        #expect(sent.first?.txId == String(repeating: "A", count: 64))
        #expect(sent.first?.sentAt == Self.now)
    }

    @Test func aSentRequestWaitsUntilRunebondReportsIt() {
        let sent = Self.sent(Self.node, "abc123", age: 60)
        let waiting = RunebondRequests.merge(reported: [], sent: [sent], now: Self.now)

        #expect(waiting.map(\.status) == [.pending])
        #expect(waiting.first?.expiresAt == Self.now.addingTimeInterval(-60 + 15 * Self.day))
        #expect(WhitelistRequestRules.isPending(requests: waiting, sent: [sent], nodeAddress: Self.node, now: Self.now))

        // the same transaction, whatever the case of its id: RUNEBond's record stands
        let reported = Self.request(Self.node, .approved, age: 90, txId: "ABC123")
        #expect(RunebondRequests.merge(reported: [reported], sent: [sent], now: Self.now) == [reported])
    }

    @Test func aRequestNeverReportedStopsCountingAfterADay() {
        #expect(RunebondRequests.merge(reported: [], sent: [Self.sent(Self.node, "a", age: 23 * Self.hour)], now: Self.now).count == 1)
        #expect(RunebondRequests.merge(reported: [], sent: [Self.sent(Self.node, "a", age: 25 * Self.hour)], now: Self.now).isEmpty)
    }

    /// RUNEBond keeps one record per node: an earlier request must not come back as a second, waiting one
    @Test func anEarlierRequestToTheSameNodeIsNotShownAgain() {
        let merged = RunebondRequests.merge(
            reported: [Self.request(Self.node, .rejected, age: Self.hour, txId: "second")],
            sent: [
                Self.sent(Self.node, "first", age: 5 * Self.hour), Self.sent(Self.node, "second", age: Self.hour),
                Self.sent(Self.otherNode, "third", age: 2 * Self.hour),
            ],
            now: Self.now
        )

        #expect(merged.map(\.nodeAddress) == [Self.node, Self.otherNode])
        #expect(merged.map(\.status) == [.rejected, .pending])
    }

    @Test func thePageShowsRequestsThatStillAskSomething() {
        let shown = RunebondRequests.shown(
            requests: [
                Self.request("a", .rejected, age: 5 * Self.day),
                Self.request("a", .pending, age: Self.day),
                Self.request("b", .approved, age: 2 * Self.day),
                Self.request("c", .bonded, age: 3 * Self.day),
                Self.request("d", .rejected, age: 29 * Self.day),
                Self.request("e", .rejected, age: 31 * Self.day),
                Self.request("f", .unknown, age: 0),
            ],
            now: Self.now
        )

        #expect(shown.map(\.nodeAddress) == ["a", "b", "d"])
        #expect(shown.map(\.status) == [.pending, .approved, .rejected])
    }

    /// what keeps a second request from being paid for while the first may still be answered
    @Test func aSentRequestHoldsItsNodeUntilRunebondRejectsIt() async throws {
        let sent = Self.sent(Self.node, "a", age: Self.hour)

        // `later`: the history once RUNEBond has answered; the same when nil
        func pending(
            _ sent: [SentWhitelistRequest]?, later: Result<[SentWhitelistRequest], Error>? = nil, reported: [WhitelistRequest]?
        ) async throws -> Bool {
            var answered = false

            return try await WhitelistRequestRules.mayBePending(nodeAddress: Self.node, now: Self.now) {
                if answered, let later {
                    return try later.get()
                }

                guard let sent else {
                    throw RunebondError.invalidResponse
                }

                return sent
            } requests: { sent in
                answered = true

                guard let reported else {
                    throw RunebondError.invalidResponse
                }

                return RunebondRequests.merge(reported: reported, sent: sent, now: Self.now)
            }
        }

        #expect(try await pending([sent], reported: []))
        for status in [WhitelistRequest.Status.pending, .approved, .bonded, .unknown] {
            #expect(try await pending([sent], reported: [Self.request(Self.node, status, age: Self.hour, txId: "a")]), "\(status)")
        }
        #expect(try await !pending([sent], reported: [Self.request(Self.node, .rejected, age: Self.hour, txId: "a")]))
        // no answer is not "settled"
        #expect(try await pending([sent], reported: nil))
        // neither is a history that cannot be read, before or after the answer
        let rejected = [Self.request(Self.node, .rejected, age: Self.hour, txId: "a")]
        #expect(try await pending(nil, reported: rejected))
        #expect(try await pending([sent], later: .failure(RunebondError.invalidResponse), reported: rejected))
        // sent again while RUNEBond was asked about the first
        #expect(try await pending([sent], later: .success([sent, Self.sent(Self.node, "b", age: 1)]), reported: rejected))
        // nothing of its own that may be waiting: RUNEBond's word counts, but the request does not need its answer
        #expect(try await pending([], reported: [Self.request(Self.node, .pending, age: Self.hour, txId: "a")]))
        #expect(try await !pending([], reported: rejected))
        #expect(try await !pending([], reported: []))
        #expect(try await !pending([], reported: nil))
        #expect(try await !pending([Self.sent(Self.otherNode, "b", age: Self.hour)], reported: nil))
        #expect(try await !pending([Self.sent(Self.node, "c", age: 25 * Self.hour)], reported: nil))
        // a failed history read refuses, whatever RUNEBond reports
        #expect(try await pending([], later: .failure(RunebondError.invalidResponse), reported: []))
        #expect(try await pending(nil, later: .success([]), reported: []))
        // sent, or the history became unreadable, while RUNEBond failed to answer
        #expect(try await pending([], later: .success([sent]), reported: nil))
        #expect(try await pending([], later: .failure(RunebondError.invalidResponse), reported: nil))
    }

    /// the last look before signing: a request that overtook this one must not be paid for twice
    @Test func onlyANewRequestToTheNodeStopsTheSigning() {
        let first = Self.sent(Self.node, "a", age: Self.hour)

        func stopped(_ before: [SentWhitelistRequest]?, _ after: [SentWhitelistRequest]?) -> Bool {
            WhitelistRequestRules.mayBeSentBetween(before: before, after: after, nodeAddress: Self.node)
        }

        #expect(!stopped([], []))
        // one that was there is for the other checks: it may have been rejected
        #expect(!stopped([first], [Self.sent(Self.node, "A", age: Self.hour)]))
        #expect(stopped([first], [first, Self.sent(Self.node, "b", age: 1)]))
        #expect(!stopped([first], [first, Self.sent(Self.otherNode, "b", age: 1)]))
        #expect(stopped(nil, [first]))
        #expect(stopped([first], nil))
    }

    // MARK: - rules

    @Test func requestRulesRefuseInOrder() {
        func error(_ amount: String?, spendable: String = "1200", whitelisted: Bool = false, pending: Bool = false) -> WhitelistRequestError? {
            WhitelistRequestRules.error(
                amount: amount.map { Self.decimal($0) }, minBond: 1000, spendable: Self.decimal(spendable), cost: Self.decimal("0.12"),
                whitelisted: whitelisted, pending: pending, decimals: 8
            )
        }

        #expect(error("1000") == nil)
        #expect(error(nil) == nil)
        #expect(error("0") == nil)
        #expect(error("1000", spendable: "0.12") == nil)
        #expect(error("999.99999999") == .belowMinimum)
        #expect(error("1.000000001") == .tooPrecise)
        #expect(error("1.000000001", spendable: "0.11999999") == .insufficientBalance)
        #expect(error("1", spendable: "0", pending: true) == .requestPending)
        #expect(error("1", spendable: "0", whitelisted: true, pending: true) == .alreadyWhitelisted)
    }

    @Test func exceedingTheBalanceCountsTheCost() {
        func exceeds(_ amount: Decimal?, _ spendable: String) -> Bool {
            WhitelistRequestRules.exceedsBalance(amount: amount, spendable: Self.decimal(spendable), cost: Self.decimal("0.12"))
        }

        #expect(!exceeds(1000, "1000.12"))
        #expect(exceeds(1000, "1000.11"))
        #expect(exceeds(1, "0.05"))
        #expect(!exceeds(nil, "0"))
    }

    // MARK: - provider

    @Test func providerKeepsAnswersForAWhile() async throws {
        let api = FakeApi()
        let clock = Clock()
        let provider = RunebondProvider(api: api, now: { clock.now })

        _ = try await provider.listedNodes()
        clock.advance(599)
        _ = try await provider.listedNodes()
        #expect(api.nodesCalls == 1)
        _ = try await provider.listedNodes(refresh: true)
        #expect(api.nodesCalls == 2)
        clock.advance(601)
        _ = try await provider.listedNodes()
        #expect(api.nodesCalls == 3)

        _ = try await provider.whitelistRequests(address: Self.user, sent: [])
        clock.advance(59)
        _ = try await provider.whitelistRequests(address: Self.user, sent: [])
        #expect(api.requestsCalls == 1)
        // another address has answers of its own
        _ = try await provider.whitelistRequests(address: Self.otherNode, sent: [])
        #expect(api.requestsCalls == 2)
        clock.advance(2)
        _ = try await provider.whitelistRequests(address: Self.user, sent: [])
        #expect(api.requestsCalls == 3)
    }

    @Test(arguments: [(120, 120), (nil, 60), (0, 1), (100_000, 3600)] as [(Int?, TimeInterval)])
    func providerStopsAskingWhileLimited(retryAfter: Int?, wait: TimeInterval) async throws {
        let api = FakeApi()
        let clock = Clock()
        let provider = RunebondProvider(api: api, now: { clock.now })
        _ = try await provider.listedNodes()

        api.failure = RunebondHttpError(statusCode: 429, retryAfter: retryAfter)
        // the answer it has is better than none
        #expect(try await provider.listedNodes(refresh: true).count == 1)
        #expect(api.nodesCalls == 2)

        api.failure = nil
        clock.advance(wait - 0.5)
        #expect(try await provider.listedNodes(refresh: true).count == 1)
        #expect(api.nodesCalls == 2)
        // nothing is asked, about anything
        await #expect(throws: RunebondError.rateLimited) { try await provider.whitelistRequests(address: Self.user, sent: []) }
        #expect(api.requestsCalls == 0)

        clock.advance(1)
        _ = try await provider.listedNodes(refresh: true)
        #expect(api.nodesCalls == 3)
    }

    @Test func callersShareARequestThatOutlivesTheirCancellation() async throws {
        let api = FakeApi()
        api.delay = .milliseconds(200)
        let provider = RunebondProvider(api: api)

        let first = Task { try await provider.listedNodes() }
        while api.nodesCalls == 0 {
            await Task.yield()
        }
        let second = Task { try await provider.listedNodes(refresh: true) }
        first.cancel()

        #expect(try await second.value.count == 1)
        #expect(try await provider.listedNodes().count == 1)
        #expect(api.nodesCalls == 1)
    }

    @Test func providerPassesFailuresOn() async {
        let api = FakeApi()
        let provider = RunebondProvider(api: api)

        api.nodesListed = false
        await #expect(throws: RunebondError.invalidResponse) { try await provider.listedNodes() }

        api.answerAbout = Self.otherNode
        await #expect(throws: RunebondError.invalidResponse) { try await provider.whitelistRequests(address: Self.user, sent: []) }

        api.failure = URLError(.notConnectedToInternet)
        await #expect(throws: URLError.self) { try await provider.listedNodes() }
    }

    @Test func configFallsBackOnlyWhenRunebondDoesNotAnswer() async throws {
        let api = FakeApi()
        #expect(try await RunebondProvider(api: api).config() == .default)

        api.configResponse = .init(listingAddress: RunebondConfig.address, listingMinAmount: "20000000", whitelistRequestExpiryDays: 10)
        #expect(try await RunebondProvider(api: api).config() == RunebondConfig(minAmount: Self.decimal("0.2"), requestExpiryDays: 10))

        // falling back here would send RUNE on an answer that says RUNEBond is somewhere else
        api.configResponse = .init(listingAddress: Self.user, listingMinAmount: "10000000", whitelistRequestExpiryDays: 15)
        await #expect(throws: RunebondError.untrustedConfig) { try await RunebondProvider(api: api).config() }
        api.configResponse = .init(listingAddress: RunebondConfig.address, listingMinAmount: "5000000000", whitelistRequestExpiryDays: 15)
        await #expect(throws: RunebondError.untrustedConfig) { try await RunebondProvider(api: api).config() }

        // out of reach, failing or limiting is no answer; a refusal, or one that cannot be read, is
        let unavailable: [Error] = [
            RunebondHttpError(statusCode: 429, retryAfter: nil), RunebondHttpError(statusCode: 500, retryAfter: nil), URLError(.notConnectedToInternet),
        ]
        for failure in unavailable {
            api.failure = failure
            #expect(try await RunebondProvider(api: api).config() == .default)
        }
        for statusCode in [302, 401, 403, 404] {
            api.failure = RunebondHttpError(statusCode: statusCode, retryAfter: nil)
            await #expect(throws: RunebondError.untrustedConfig) { try await RunebondProvider(api: api).config() }
        }
        for json in ["", "<html>", "{\"listingMinAmount\":10000000}"] {
            api.failure = #expect(throws: DecodingError.self) { let _: RunebondConfigResponse = try Self.decode(json) }
            await #expect(throws: RunebondError.untrustedConfig) { try await RunebondProvider(api: api).config() }
        }
    }

    @Test func configKeepsTheLastTermsWhileRunebondDoesNotAnswer() async throws {
        let api = FakeApi()
        let clock = Clock()
        let provider = RunebondProvider(api: api, now: { clock.now })
        let terms = RunebondConfig(minAmount: Self.decimal("0.2"), requestExpiryDays: 10)

        api.configResponse = .init(listingAddress: RunebondConfig.address, listingMinAmount: "20000000", whitelistRequestExpiryDays: 10)
        #expect(try await provider.config() == terms)

        clock.advance(601)
        let unavailable: [Error] = [
            RunebondHttpError(statusCode: 500, retryAfter: nil), URLError(.timedOut), RunebondHttpError(statusCode: 429, retryAfter: nil),
        ]
        for failure in unavailable {
            api.failure = failure
            #expect(try await provider.config() == terms)
        }

        // past the wait the 429 asked for
        clock.advance(61)
        for statusCode in [403, 404] {
            api.failure = RunebondHttpError(statusCode: statusCode, retryAfter: nil)
            await #expect(throws: RunebondError.untrustedConfig) { try await provider.config() }
        }

        // an answer that cannot be read is still refused, whatever came before it
        api.failure = #expect(throws: DecodingError.self) { let _: RunebondConfigResponse = try Self.decode("<html>") }
        await #expect(throws: RunebondError.untrustedConfig) { try await provider.config() }
    }

    @Test func configStaysRefusedWhileRunebondDoesNotAnswer() async throws {
        let api = FakeApi()
        let clock = Clock()
        let provider = RunebondProvider(api: api, now: { clock.now })

        api.configResponse = .init(listingAddress: Self.user, listingMinAmount: "10000000", whitelistRequestExpiryDays: 15)
        await #expect(throws: RunebondError.untrustedConfig) { try await provider.config() }

        clock.advance(601)
        api.failure = RunebondHttpError(statusCode: 500, retryAfter: nil)
        await #expect(throws: RunebondError.untrustedConfig) { try await provider.config() }
    }

    // MARK: - support

    private static func decimal(_ string: String) -> Decimal {
        Decimal(string: string)!
    }

    private static func decode<Response: Decodable>(_ json: String) throws -> Response {
        try JSONDecoder().decode(Response.self, from: Data(json.utf8))
    }

    private static func config(address: String?, amount: String?) throws -> RunebondConfig? {
        RunebondMapper.config(.init(listingAddress: address, listingMinAmount: amount, whitelistRequestExpiryDays: 15))
    }

    private static func nodes(_ entries: String) throws -> [RunebondNode]? {
        try RunebondMapper.nodes(decode("{\"nodes\":[\(entries)]}"))
    }

    private static func node(name: String? = nil, description: String? = nil, logoUrl: String? = nil) throws -> RunebondNode {
        let entry = RunebondListedNodesResponse.Node(
            nodeAddress: node, name: name, description: description, logoUrl: logoUrl, profileUrl: nil, minBond: "100", targetTotalBond: nil, feeBps: 100
        )
        return try #require(RunebondMapper.nodes(.init(nodes: [entry]))?.first)
    }

    private static func requestJson(status: String, provider: String = user, expiresAt: String? = nil) -> String {
        """
        {"id":538,"nodeAddress":"\(node)","providerAddress":"\(provider)","intendedBond":"280000000000","status":"\(status)",
        "requestedAt":"2026-12-15T21:50:29.386Z","txId":"68AA","expiresAt":\(expiresAt.map { "\"\($0)\"" } ?? "null")}
        """
    }

    private static func requests(_ entries: [String], address: String = user) throws -> [WhitelistRequest]? {
        try RunebondMapper.requests(address: user, response: decode("{\"address\":\"\(address)\",\"requests\":[\(entries.joined(separator: ","))]}"))
    }

    private static func request(_ nodeAddress: String, _ status: WhitelistRequest.Status, age: TimeInterval, txId: String? = nil) -> WhitelistRequest {
        WhitelistRequest(
            nodeAddress: nodeAddress, intendedBond: 1000, status: status, requestedAt: now.addingTimeInterval(-age), expiresAt: nil, txId: txId
        )
    }

    private static func sent(_ nodeAddress: String, _ txId: String, age: TimeInterval) -> SentWhitelistRequest {
        SentWhitelistRequest(nodeAddress: nodeAddress, intendedBond: 1000, txId: txId, sentAt: now.addingTimeInterval(-age))
    }

    private static func transfer(
        _ hash: Character, memo: String?, to: String = RunebondConfig.address, from: String = user, status: String = "success"
    ) -> ThorChainKit.Transaction {
        BondTestSupport.transaction(
            hash: hash, type: "send", memo: memo, incoming: [(from, 10_000_000)], outgoing: [(to, 10_000_000)], status: status, timestamp: now
        )
    }

    /// Used by one test at a time, one call after another.
    private final class Clock: @unchecked Sendable {
        private(set) var now = Date(timeIntervalSince1970: 1_000_000)

        func advance(_ interval: TimeInterval) {
            now = now.addingTimeInterval(interval)
        }
    }

    /// The calls are counted under a lock, as a test may read them during a request. The rest is set between requests.
    private final class FakeApi: IRunebondApi, @unchecked Sendable {
        private let lock = NSLock()
        private var _nodesCalls = 0
        private var _requestsCalls = 0

        var nodesListed = true
        var answerAbout: String?
        var failure: Error?
        var delay: Duration?
        var configResponse: RunebondConfigResponse?

        var nodesCalls: Int {
            lock.withLock { _nodesCalls }
        }

        var requestsCalls: Int {
            lock.withLock { _requestsCalls }
        }

        func config() async throws -> RunebondConfigResponse {
            if let failure {
                throw failure
            }

            guard let configResponse else {
                throw URLError(.notConnectedToInternet)
            }

            return configResponse
        }

        func listedNodes() async throws -> RunebondListedNodesResponse {
            lock.withLock { _nodesCalls += 1 }

            if let delay {
                try await Task.sleep(for: delay)
            }

            if let failure {
                throw failure
            }

            let node = RunebondListedNodesResponse.Node(
                nodeAddress: RunebondTests.node, name: "Node", description: nil, logoUrl: nil, profileUrl: nil, minBond: "100", targetTotalBond: nil,
                feeBps: 1000
            )
            return .init(nodes: nodesListed ? [node] : nil)
        }

        func whitelistRequests(address: String, limit _: Int) async throws -> RunebondWhitelistRequestsResponse {
            lock.withLock { _requestsCalls += 1 }

            if let failure {
                throw failure
            }

            return .init(address: answerAbout ?? address, requests: [])
        }

        func rewards(address: String, churns _: Int, limit _: Int) async throws -> RunebondRewardsResponse {
            .init(address: address, totals: .init(totalPaid: "500000000"))
        }

        func rewardsByNode(address: String, churns _: Int) async throws -> RunebondRewardsByNodeResponse {
            .init(address: address, nodes: [])
        }
    }
}

import Foundation
import MarketKit
import NearKit
import RxSwift
import Testing
@testable import WalletCore
@testable import WalletNear

/// The NEAR confirmation (Android `SendTransactionServiceNear`): the balance check runs against the
/// estimate's required NEAR, which is well above the fee, so the caution names the amount to hold;
/// a token's receiver registration is its own row; a pending send only warns.
struct NearSendDataTests {
    @Test func insufficientNearCautionNamesTheRequiredAmount() throws {
        let required = try #require(Decimal(string: "0.0313"))
        let data = Self.sendData(transactionError: NearSendHelper.TransactionError.insufficientNearBalance(required: required))

        let caution = try #require(data.cautions(baseToken: Self.nearToken, currency: Self.currency, rates: [:]).first)
        let requiredString = AppValue(token: Self.nearToken, value: required).formattedFull() ?? ""

        #expect(caution.title == CautionNew(.insufficientBalanceDescribed("")).title)
        #expect(caution.text == String(localized: "transaction.error.insufficient_balance \(requiredString)", bundle: walletNearBundle))
        #expect(caution.text.contains(requiredString))
        #expect(caution.type == .error)
        #expect(!data.canSend)
    }

    @Test func requiredNearAboveAvailableIsInsufficient() throws {
        let estimate = try Self.estimate(requiredNear: #require(Decimal(string: "1.0153")))

        let error = try NearSendHelper.transactionError(token: Self.nearToken, amount: 1, tokenBalance: 0, availableNear: #require(Decimal(string: "1.01")), estimate: estimate)

        guard case let .insufficientNearBalance(required) = error as? NearSendHelper.TransactionError else {
            Issue.record("expected an insufficient NEAR error, got \(String(describing: error))")
            return
        }
        #expect(try required == #require(Decimal(string: "1.0153")))
    }

    /// a token transfer on an account holding no NEAR: the token is there, the gas is not
    @Test func tokenSendWithoutNearIsInsufficientNear() throws {
        let estimate = try Self.estimate(requiredNear: #require(Decimal(string: "0.0313")), storageDeposit: #require(Decimal(string: "0.00125")))

        let error = NearSendHelper.transactionError(token: Self.usdtToken, amount: 10, tokenBalance: 100, availableNear: 0, estimate: estimate)

        guard case .insufficientNearBalance = error as? NearSendHelper.TransactionError else {
            Issue.record("expected an insufficient NEAR error, got \(String(describing: error))")
            return
        }
    }

    @Test func tokenAmountAboveBalanceIsInsufficientToken() {
        let error = NearSendHelper.transactionError(token: Self.usdtToken, amount: 101, tokenBalance: 100, availableNear: 1, estimate: Self.estimate(requiredNear: 0.01))

        guard case .insufficientTokenBalance = error as? NearSendHelper.TransactionError else {
            Issue.record("expected an insufficient token error, got \(String(describing: error))")
            return
        }
    }

    @Test func coveredSendHasNoError() throws {
        #expect(try NearSendHelper.transactionError(token: Self.nearToken, amount: 1, tokenBalance: 0, availableNear: 2, estimate: Self.estimate(requiredNear: #require(Decimal(string: "1.0153")))) == nil)
    }

    @Test func storageDepositShowsAsReceiverRegistrationRow() throws {
        let data = try Self.sendData(token: Self.usdtToken, estimate: Self.estimate(requiredNear: 0.03, storageDeposit: #require(Decimal(string: "0.00125"))))

        let fields = data.feeFields(baseToken: Self.nearToken, currency: Self.currency, rates: [:])

        #expect(fields.count == 2)
        #expect(fields.first?.content is FeeField)
        let registration = try #require(fields.last?.content as? ValueField)
        #expect(try registration.appValue?.value == #require(Decimal(string: "0.00125")))
        #expect(registration.formatFull)
    }

    @Test func noStorageDepositShowsOnlyTheFee() {
        let data = Self.sendData(estimate: Self.estimate(requiredNear: 0.01))

        let fields = data.feeFields(baseToken: Self.nearToken, currency: Self.currency, rates: [:])

        #expect(fields.count == 1)
        #expect(fields.first?.content is FeeField)
    }

    @Test func storageDepositTooHighIsAnError() throws {
        let data = Self.sendData(transactionError: NearSendHelper.TransactionError.storageDepositTooHigh)

        let caution = try #require(data.cautions(baseToken: Self.nearToken, currency: Self.currency, rates: [:]).first)

        #expect(caution.text == String(localized: "send.near.storage_deposit_too_high", bundle: walletNearBundle))
        #expect(caution.type == .error)
        #expect(!data.canSend)
    }

    /// as Android: a warning, never a block
    @Test func previousPendingTransactionWarnsWithoutBlocking() {
        let data = Self.sendData(previousTransactionPending: true)

        let cautions = data.cautions(baseToken: Self.nearToken, currency: Self.currency, rates: [:])

        #expect(cautions.count == 1)
        #expect(cautions.first?.type == .warning)
        #expect(cautions.first?.text == String(localized: "send.near.previous_transaction_pending", bundle: walletNearBundle))
        #expect(data.canSend)
    }

    /// the estimate is what the send passes on: without one there is nothing confirmed to send
    @Test func missingEstimateBlocksTheSend() {
        #expect(!Self.sendData(estimate: nil).canSend)
    }

    @Test func memoIsShownOnTheConfirmation() {
        let data = Self.sendData(token: Self.usdtToken, memo: "order-42")

        let fields = data.fields(baseToken: Self.nearToken, currency: Self.currency, rates: [:])

        #expect(fields.count == 1)
    }

    @Test func rejectionForBalanceReadsAsInsufficientBalance() {
        #expect(NearSendHelper.rejectedError(details: #"{"TxExecutionError":{"InvalidTxError":{"NotEnoughBalance":{}}}}"#) == .insufficientBalance)
        #expect(NearSendHelper.rejectedError(details: #"{"InvalidTxError":{"LackBalanceForState":{}}}"#) == .insufficientBalance)
        #expect(NearSendHelper.rejectedError(details: #"{"InvalidTxError":"Expired"}"#) == .rejected)
    }

    /// a dropped connection reaches the confirmation as the kit's error and reads as "no internet"
    @Test func estimationWithoutConnectionShowsNoConnection() async {
        let adapter = EstimateFailingAdapter(error: NoEndpointAvailable(underlying: URLError(.notConnectedToInternet)))

        let estimation = await NearSendHelper.estimation(adapter: adapter, token: Self.nearToken, amount: 1, address: "alice.near", memo: nil, tokenBalance: 0)
        let error = estimation.transactionError ?? NoEndpointAvailable(underlying: nil)

        #expect(estimation.estimate == nil)
        #expect(NearSendHelper.caution(transactionError: error, feeToken: Self.nearToken).text == AppError.noConnection.localizedDescription)
    }

    /// "Max" sends the whole spendable balance; the confirmation takes out what this receiver
    /// needs (Android `SendTransactionServiceNear.maxSendableAmount`)
    @Test func maxSendIsReducedToTheReceiversMaximum() async throws {
        let adapter = MaxSendAdapter()
        // what "Max" puts in the field: the balance the send form offers
        let max = NearPreSendHandler(token: Self.nearToken, adapter: adapter).balance

        let data = try await Self.sendData(handler: Self.handler(adapter: adapter, amount: max))

        #expect(data.amount == 1 - MaxSendAdapter.reserve)
        #expect(data.amountAdjusted)
        #expect(data.canSend)
        #expect(adapter.estimated == [1, 1 - MaxSendAdapter.reserve])
    }

    /// a Private Send or Cross Pay deposit goes out exactly as the order asks; a shortfall is reported instead
    @Test func depositAmountIsNeverReduced() async throws {
        let adapter = MaxSendAdapter()
        let handler = Self.handler(adapter: adapter, amount: 1)
        handler.allowsAmountAdjustment = false

        let data = try await Self.sendData(handler: handler)

        #expect(data.amount == 1)
        #expect(!data.amountAdjusted)
        #expect(!data.canSend)
        #expect(adapter.estimated == [1])
    }

    /// Past signing the kit keeps a transaction that may have reached a node as pending: a failed
    /// broadcast that left a new pending record is a success, or the user would send twice (Android
    /// SendTransactionServiceNear)
    @Test func failureThatLeftANewPendingTransactionIsASuccess() async throws {
        let adapter = BroadcastAdapter(pendingBefore: ["old"], pendingAfter: ["old", "new"], error: URLError(.timedOut))

        let hash = try await NearSendHelper.send(adapter: adapter, amount: 1, address: "alice.near", memo: nil, estimate: Self.estimate(requiredNear: 1), signer: StubSigner())

        #expect(hash == "new")
    }

    /// an older pending send is not mistaken for this one
    @Test func failureWithoutANewPendingTransactionIsThrown() async throws {
        let adapter = BroadcastAdapter(pendingBefore: ["old"], pendingAfter: ["old"], error: URLError(.timedOut))

        await #expect(throws: URLError.self) {
            try await NearSendHelper.send(adapter: adapter, amount: 1, address: "alice.near", memo: nil, estimate: Self.estimate(requiredNear: 1), signer: StubSigner())
        }
    }

    /// nothing was signed, so a pending transaction that appeared meanwhile is not this send
    @Test func signerFailureIsThrownDespiteANewPendingTransaction() async throws {
        let adapter = BroadcastAdapter(pendingBefore: [], pendingAfter: ["new"], error: AccountSignerError.secretUnavailable)

        await #expect(throws: AccountSignerError.secretUnavailable) {
            try await NearSendHelper.send(adapter: adapter, amount: 1, address: "alice.near", memo: nil, estimate: Self.estimate(requiredNear: 1), signer: StubSigner())
        }
    }

    /// a failure that is not an `AccountSignerError`, such as of the database, is recognised as the signer's too
    @Test func otherSignerFailureIsThrownDespiteANewPendingTransaction() async throws {
        let adapter = BroadcastAdapter(pendingBefore: [], pendingAfter: ["new"], error: nil)
        let signingKey = SigningKey(signer: FailingAccountSigner(), key: NearKeyRefs.account, publicKey: Data(repeating: 1, count: 32), accountId: "a", blockchainUid: "near")
        let signer = NearSignerAdapter(signingKey: signingKey, purpose: .transaction)

        await #expect(throws: NearSignerAdapter.SigningError.signingFailed) {
            try await NearSendHelper.send(adapter: adapter, amount: 1, address: "alice.near", memo: nil, estimate: Self.estimate(requiredNear: 1), signer: signer)
        }
    }

    /// the phrase's key removed from the chosen account, or only a function-call key left: a clear reason, not the kit's text
    @Test func lostOrLimitedAccessIsExplained() async throws {
        let lost = BroadcastAdapter(pendingBefore: [], pendingAfter: [], error: NearKit.SendError.accessKeyNotFound)
        let limited = BroadcastAdapter(pendingBefore: [], pendingAfter: [], error: NearKit.SendError.notFullAccessKey)

        await #expect(throws: NearSendHelper.SendError.accessLost) {
            try await NearSendHelper.send(adapter: lost, amount: 1, address: "alice.near", memo: nil, estimate: Self.estimate(requiredNear: 1), signer: StubSigner())
        }
        await #expect(throws: NearSendHelper.SendError.notFullAccessKey) {
            try await NearSendHelper.send(adapter: limited, amount: 1, address: "alice.near", memo: nil, estimate: Self.estimate(requiredNear: 1), signer: StubSigner())
        }
    }

    /// with less than the transfer needs, the amount stays and the caution names what is required
    @Test func maxSendBelowTheReserveIsInsufficient() async throws {
        let adapter = try MaxSendAdapter(availableNear: #require(Decimal(string: "0.0001")))

        let data = try await Self.sendData(handler: Self.handler(adapter: adapter, amount: #require(Decimal(string: "0.0001"))))

        #expect(try data.amount == #require(Decimal(string: "0.0001")))
        #expect(!data.canSend)
        #expect(adapter.estimated.count == 1)
    }

    @Test func amountBelowTheMaxIsKept() async throws {
        let adapter = MaxSendAdapter()

        let data = try await Self.sendData(handler: Self.handler(adapter: adapter, amount: #require(Decimal(string: "0.5"))))

        #expect(try data.amount == #require(Decimal(string: "0.5")))
        #expect(!data.amountAdjusted)
        #expect(try adapter.estimated == [#require(Decimal(string: "0.5"))])
    }

    /// a token's fee is paid in NEAR, its amount is never adjusted
    @Test func tokenAmountIsKept() async throws {
        let adapter = MaxSendAdapter()

        let data = try await Self.sendData(handler: Self.handler(token: Self.usdtToken, adapter: adapter, amount: 1))

        #expect(data.amount == 1)
        #expect(adapter.estimated.count == 1)
    }
}

extension NearSendDataTests {
    static let currency = Currency(code: "USD", symbol: "$", decimal: 2)

    static let nearToken = Token(
        coin: Coin(uid: "near", name: "NEAR Protocol", code: "NEAR"),
        blockchain: Blockchain(type: .near, name: "Near Protocol", explorerUrl: nil),
        type: .native,
        decimals: 24
    )

    static let usdtToken = Token(
        coin: Coin(uid: "tether", name: "Tether", code: "USDT"),
        blockchain: Blockchain(type: .near, name: "Near Protocol", explorerUrl: nil),
        type: .nep141(contractId: "usdt.tether-token.near"),
        decimals: 6
    )

    static func estimate(requiredNear: Decimal, storageDeposit: Decimal? = nil) -> NearSendEstimate {
        NearSendEstimate(fee: Decimal(string: "0.0000446")!, storageDeposit: storageDeposit, requiredNear: requiredNear, ftTransferEstimate: nil)
    }

    static func sendData(
        token: Token = NearSendDataTests.nearToken,
        memo: String? = nil,
        estimate: NearSendEstimate? = NearSendDataTests.estimate(requiredNear: 0.01),
        transactionError: Error? = nil,
        previousTransactionPending: Bool = false
    ) -> NearSendHandler.SendData {
        NearSendHandler.SendData(
            token: token,
            amount: 1,
            address: "alice.near",
            memo: memo,
            estimate: estimate,
            fee: estimate?.fee ?? Decimal(string: "0.0000446")!,
            transactionError: transactionError,
            previousTransactionPending: previousTransactionPending
        )
    }

    static func handler(token: Token = NearSendDataTests.nearToken, adapter: MaxSendAdapter, amount: Decimal) -> NearSendHandler {
        NearSendHandler(
            signerProvider: { StubSigner() },
            token: token,
            baseToken: nearToken,
            adapter: adapter,
            amount: amount,
            address: "alice.near",
            memo: nil
        )
    }

    static func sendData(handler: NearSendHandler) async throws -> NearSendHandler.SendData {
        let data = try await handler.sendData(transactionSettings: nil)
        return try #require(data as? NearSendHandler.SendData)
    }

    /// `availableNear` spendable; a transfer to the receiver needs `reserve` besides the amount (Android formula, named receiver).
    final class MaxSendAdapter: ISendNearAdapter, IBalanceAdapter {
        static let reserve = Decimal(string: "0.000446365125")!

        private let lock = NSLock()
        private var _estimated = [Decimal]()

        var estimated: [Decimal] {
            lock.lock()
            defer { lock.unlock() }
            return _estimated
        }

        let isMainNet = true
        let balanceState: AdapterState = .synced
        let balanceStateUpdatedObservable: Observable<AdapterState> = .never()
        /// as NearAdapter: the spendable balance is the spendable NEAR
        var balanceData: BalanceData {
            BalanceData(balance: availableNear)
        }

        let balanceDataUpdatedObservable: Observable<BalanceData> = .never()

        let address = "bob.near"
        let fee = Decimal(string: "0.0000446")!
        let availableNear: Decimal
        let pendingTransactionHashes = Set<String>()

        init(availableNear: Decimal = 1) {
            self.availableNear = availableNear
        }

        func estimate(address _: String, amount: Decimal, memo _: String?) async throws -> NearSendEstimate {
            lock.lock()
            _estimated.append(amount)
            lock.unlock()

            return NearSendEstimate(fee: fee, storageDeposit: nil, requiredNear: Self.reserve + amount, ftTransferEstimate: nil)
        }

        func send(amount _: Decimal, address _: String, memo _: String?, estimate _: NearSendEstimate, signer _: any NearKit.ISigner) async throws -> String {
            fatalError("not sent in these tests")
        }
    }

    /// The adapters of these tests never sign.
    struct StubSigner: NearKit.ISigner {
        let publicKey = Data(repeating: 1, count: 32)

        func sign(message _: Data) async throws -> Data {
            fatalError("not signed in these tests")
        }
    }

    struct FailingAccountSigner: IAccountSigner {
        let capabilities = SignerCapabilities(requiresUserInteraction: false)

        func publicKeys(for _: [PublicKeyRequest], context _: SigningContext, initiation _: SecretInitiation) async throws -> [Data] {
            fatalError("not read in these tests")
        }

        func sign(_: [SigningRequest], context _: SigningContext) async throws -> [Data] {
            throw URLError(.unknown)
        }
    }

    /// A broadcast that fails, or without an `error` one that only asks the signer; the kit's pending set reads `pendingBefore` until `send` runs, then `pendingAfter`.
    final class BroadcastAdapter: ISendNearAdapter {
        private let lock = NSLock()
        private var sent = false
        private let pendingBefore: Set<String>
        private let pendingAfter: Set<String>
        private let error: Error?

        init(pendingBefore: Set<String>, pendingAfter: Set<String>, error: Error?) {
            self.pendingBefore = pendingBefore
            self.pendingAfter = pendingAfter
            self.error = error
        }

        let address = "bob.near"
        let fee = Decimal(string: "0.0000446")!
        let availableNear: Decimal = 1

        var pendingTransactionHashes: Set<String> {
            lock.lock()
            defer { lock.unlock() }
            return sent ? pendingAfter : pendingBefore
        }

        func estimate(address _: String, amount _: Decimal, memo _: String?) async throws -> NearSendEstimate {
            fatalError("not estimated in these tests")
        }

        func send(amount _: Decimal, address _: String, memo _: String?, estimate _: NearSendEstimate, signer: any NearKit.ISigner) async throws -> String {
            lock.lock()
            sent = true
            lock.unlock()

            if let error {
                throw error
            }

            _ = try await signer.sign(message: Data(repeating: 2, count: 32))
            return "sent"
        }
    }

    struct EstimateFailingAdapter: ISendNearAdapter {
        let error: Error

        let address = "alice.near"
        let fee = Decimal(string: "0.0000446")!
        let availableNear: Decimal = 1
        let pendingTransactionHashes = Set<String>()

        func estimate(address _: String, amount _: Decimal, memo _: String?) async throws -> NearSendEstimate {
            throw error
        }

        func send(amount _: Decimal, address _: String, memo _: String?, estimate _: NearSendEstimate, signer _: any NearKit.ISigner) async throws -> String {
            fatalError("not sent in these tests")
        }
    }
}

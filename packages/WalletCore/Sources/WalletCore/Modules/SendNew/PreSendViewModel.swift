import Combine
import Foundation
import MarketKit

/// The Standard tab of PreSendView: a direct transfer to the recipient, with memo and destination tag.
public class PreSendViewModel: BasePreSendViewModel {
    @Published var memoType: MemoType = .none
    @Published var destinationTagState: DestinationTagState = .hidden

    @Published var memo: String = "" {
        didSet {
            syncSendData()
        }
    }

    @Published var destinationTag: String = "" {
        didSet {
            syncSendData()
        }
    }

    /// The recipient address the destination tag belongs to
    private var destinationTagAddress: String?

    public convenience init(wallet: Wallet, predefinedAddress: ResolvedAddress?, amount: Decimal?, memo: String?, customDecimals: Int? = nil) {
        self.init(
            wallet: wallet,
            handler: SendHandlerFactory.preSendHandler(wallet: wallet, address: predefinedAddress),
            spendStepHandler: SpendStepHandlerFactory.handler(wallet: wallet, purpose: .send),
            predefinedAddress: predefinedAddress,
            amount: amount,
            memo: memo,
            customDecimals: customDecimals
        )
    }

    public init(wallet: Wallet, handler: IPreSendHandler?, spendStepHandler: ISpendStepHandler? = nil, predefinedAddress: ResolvedAddress?, amount: Decimal?, memo: String?, destinationTag: String? = nil, customDecimals: Int? = nil) {
        super.init(wallet: wallet, handler: handler, spendStepHandler: spendStepHandler, predefinedAddress: predefinedAddress, amount: amount, initialInputToken: wallet.token, customDecimals: customDecimals)

        destinationTagAddress = predefinedAddress?.address

        if let handler {
            destinationTagState = handler.destinationTagState

            handler.destinationTagStatePublisher
                .receive(on: DispatchQueue.main)
                .sink { [weak self] in
                    self?.destinationTagState = $0
                    self?.syncSendData()
                }
                .store(in: &cancellables)
        }

        syncMemoType()

        if let memo {
            self.memo = memo
        }

        if let destinationTag {
            self.destinationTag = destinationTag
        }

        // Explicit: `memo`'s didSet does not fire from this class's own init, and the base init applied
        // the amount before memo type and destination tag state were known.
        syncSendData()
    }

    /// While a memo or a destination tag is set, no address moves between this tab and the Private tab, which sends
    /// neither: the Private recipient is entered deliberately, and the one entered there does not replace this tab's
    override func carriesAddress(to target: BasePreSendViewModel) -> Bool {
        guard target is PrivatePreSendViewModel else {
            return true
        }

        return memo.isEmpty && destinationTag.isEmpty
    }

    /// Only the Standard tab tells the shared handler about the recipient: the handler's
    /// address-dependent state (e.g. the XRP destination tag) follows the Standard address.
    /// The tag belongs to the address it was entered for: kept when only the address's check result changed
    override func didChangeAddress() {
        handler?.set(address: resolvedAddress?.address)
        syncMemoType()

        let address = resolvedAddress?.address

        if address != destinationTagAddress {
            destinationTagAddress = address
            destinationTag = ""
        }
    }

    override func syncSendData() {
        guard let amount else {
            sendData = nil
            return
        }

        guard let resolvedAddress else {
            sendData = nil
            cautions = []
            return
        }

        guard let handler else {
            sendData = nil
            return
        }

        let trimmedMemo = memo.trimmingCharacters(in: .whitespaces)
        let memo = memoType != .none && !trimmedMemo.isEmpty ? trimmedMemo : nil

        let result = handler.sendData(amount: amount, address: resolvedAddress.address, memo: memo, destinationTagInput: destinationTag)

        switch result {
        case let .valid(sendData):
            self.sendData = ExtendedSendData(sendData: sendData, address: resolvedAddress.address)
            cautions = []
        case let .invalid(cautions):
            sendData = nil
            self.cautions = cautions
        }
    }

    override var formError: String? {
        isMemoTooLong ? "send.memo.too_long".localized : nil
    }

    /// Shown as it came and blocking the send, never cut to fit; measured as sent, without edge whitespace
    private var isMemoTooLong: Bool {
        guard let memoMaxBytes else {
            return false
        }

        return memo.trimmingCharacters(in: .whitespaces).utf8.count > memoMaxBytes
    }

    private var memoMaxBytes: Int? {
        memoType == .none ? nil : wallet.token.blockchainType.memoMaxBytes
    }

    private func syncMemoType() {
        guard let handler else {
            memoType = .none
            return
        }

        memoType = handler.memoType(address: resolvedAddress?.address)
    }
}

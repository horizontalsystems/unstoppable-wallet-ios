import Combine
import Foundation
import MarketKit
import WalletCore

/// An output the wallet can spend. `amount` is in XMR; `timestamp` is that of its transaction, nil when unknown.
public struct MoneroOutputItem: Identifiable, Hashable, Sendable {
    /// The key image of the output.
    public let id: String
    public let amount: Decimal
    public let subaddress: String?
    public let timestamp: Int?
}

/// The output selection of a Monero send, for the host's send settings screen and its output selector. Meant for the
/// main thread; it is not `Sendable`. Creating it has no side effect.
public final class MoneroSendSettingsService {
    private let handler: MoneroPreSendHandler
    private let currencyManager: CurrencyManager
    private let marketKit: MarketKit.Kit

    init(handler: MoneroPreSendHandler, currencyManager: CurrencyManager, marketKit: MarketKit.Kit) {
        self.handler = handler
        self.currencyManager = currencyManager
        self.marketKit = marketKit
    }
}

public extension MoneroSendSettingsService {
    /// The token of the send.
    var token: Token {
        handler.token
    }

    /// The spendable outputs, unsorted.
    var outputs: [MoneroOutputItem] {
        let decimals = handler.token.decimals
        let (outputs, timestamps) = handler.outputsWithTimestamps

        return outputs.map { output in
            MoneroOutputItem(
                id: output.keyImage,
                amount: Decimal(output.amount) / pow(10, decimals),
                subaddress: handler.subaddress(index: Int(output.subaddressIndex)),
                timestamp: timestamps[output.txHash]
            )
        }
    }

    /// The number of spendable outputs.
    var outputCount: Int {
        handler.allOutputs.count
    }

    /// The ids of the outputs the user picked; nil when the wallet picks the outputs.
    var selectedIds: Set<String>? {
        handler.customOutputs.map { Set($0.map(\.keyImage)) }
    }

    /// The balance the send can spend: the sum of the picked outputs, else the wallet's available balance.
    var availableBalance: Decimal {
        handler.availableBalance
    }

    /// Whether the user picked outputs.
    var settingsModified: Bool {
        handler.settingsModified
    }

    /// Emits on the thread of the change, not the main one.
    var settingsModifiedPublisher: AnyPublisher<Bool, Never> {
        handler.settingsModifiedPublisher
    }

    /// Emits the available balance when the outputs or the selection change, on the thread of the change, not the
    /// main one.
    var balancePublisher: AnyPublisher<Decimal, Never> {
        handler.balancePublisher
    }

    /// The currency the user chose for fiat values.
    var baseCurrency: Currency {
        currencyManager.baseCurrency
    }

    /// The price of the token in `baseCurrency`; nil when unknown.
    var rate: Decimal? {
        marketKit.coinPrice(coinUid: handler.token.coin.uid, currencyCode: currencyManager.baseCurrency.code)?.value
    }

    /// Emits the price of the token in `baseCurrency`, on the thread of the change, not the main one.
    var ratePublisher: AnyPublisher<Decimal, Never> {
        marketKit.coinPricePublisher(coinUid: handler.token.coin.uid, currencyCode: currencyManager.baseCurrency.code)
            .map(\.value)
            .eraseToAnyPublisher()
    }

    /// Picks the outputs with `ids`; nil, or no known id, lets the wallet pick them. Unknown ids are dropped. The
    /// balance and the modified flag are published on the calling thread before it returns.
    func select(ids: Set<String>?) {
        guard let ids else {
            handler.customOutputs = nil
            return
        }

        let selected = handler.allOutputs.filter { ids.contains($0.keyImage) }
        handler.customOutputs = selected.isEmpty ? nil : selected
    }

    /// Picks every output the wallet has at the moment of the call, in one step, so a wallet refresh cannot turn the
    /// pick into an empty one; with no outputs the wallet picks them (`selectedIds` becomes nil). The balance and the
    /// modified flag are published on the calling thread before it returns.
    func selectAll() {
        handler.selectAllOutputs()
    }
}

public extension MoneroPlugin {
    /// nil unless `handler` is the Monero pre-send handler. Creating it has no side effect. Requires a bootstrapped
    /// plugin.
    func sendSettingsService(handler: IPreSendHandler) -> MoneroSendSettingsService? {
        guard let handler = handler as? MoneroPreSendHandler else {
            return nil
        }

        return MoneroSendSettingsService(handler: handler, currencyManager: currencyManager, marketKit: marketKit)
    }
}

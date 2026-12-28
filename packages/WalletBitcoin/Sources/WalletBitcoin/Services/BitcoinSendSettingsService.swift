import BitcoinCore
import Combine
import Foundation
import HsExtensions
import MarketKit
import WalletCore

/// An output the wallet can spend. `value` is in coins.
public struct BitcoinUtxoItem: Identifiable, Hashable, Sendable {
    /// `<transaction hash in hex>_<output index>`
    public let id: String
    public let outputIndex: Int
    public let timestamp: Int
    public let address: String?
    public let value: Decimal
}

/// The settings of a Bitcoin-family send: the input and output order, replace by fee, the time lock and the picked
/// outputs. For the host's send settings screen and its output selector. Meant for the main thread. Creating it has no
/// side effect.
public final class BitcoinSendSettingsService {
    private let handler: BitcoinPreSendHandler
    private let currencyManager: CurrencyManager
    private let marketKit: MarketKit.Kit

    init(handler: BitcoinPreSendHandler, currencyManager: CurrencyManager, marketKit: MarketKit.Kit) {
        self.handler = handler
        self.currencyManager = currencyManager
        self.marketKit = marketKit
    }

    private static func id(_ output: UnspentOutputInfo) -> String {
        [output.transactionHash.hs.hexString, output.outputIndex.description].joined(separator: "_")
    }
}

public extension BitcoinSendSettingsService {
    /// The token of the send.
    var token: Token {
        handler.token
    }

    /// The order of the inputs and outputs. A new value is stored for the blockchain.
    var sortMode: TransactionDataSortMode {
        get { handler.sortMode }
        set { handler.sortMode = newValue }
    }

    /// The order stored when the send was opened.
    var defaultSortMode: TransactionDataSortMode {
        handler.defaultSortMode
    }

    /// Whether the transaction can be replaced. A new value is stored for the blockchain; ignored where the blockchain
    /// does not allow it.
    var rbfEnabled: Bool {
        get { handler.rbfEnabled }
        set { handler.rbfEnabled = newValue }
    }

    /// The value stored when the send was opened.
    var defaultRbfEnabled: Bool {
        handler.defaultRbfEnabled
    }

    var rbfAllowed: Bool {
        handler.rbfAllowed
    }

    var lockTimeSupported: Bool {
        handler.lockTimeSupported
    }

    /// The time lock of the sent output; nil for none. A new value is ignored where the blockchain does not support it.
    var lockTimeInterval: BitcoinLockTimeInterval? {
        get { handler.lockTimeInterval.map { BitcoinLockTimeInterval($0) } }
        set { handler.lockTimeInterval = newValue?.kit }
    }

    /// The spendable outputs, unsorted.
    var utxos: [BitcoinUtxoItem] {
        let coinRate = pow(10, handler.token.decimals)

        return handler.allUtxos.map {
            BitcoinUtxoItem(
                id: Self.id($0),
                outputIndex: $0.outputIndex,
                timestamp: Int($0.timestamp),
                address: $0.address,
                value: Decimal($0.value) / coinRate
            )
        }
    }

    /// The ids of the outputs the user picked; nil when the wallet picks the outputs.
    var selectedIds: Set<String>? {
        handler.customUtxos.map { Set($0.map { Self.id($0) }) }
    }

    /// Picks the outputs with `ids`; nil, or no known id, lets the wallet pick them. Unknown ids are dropped.
    func select(ids: Set<String>?) {
        let selected = ids.map { ids in handler.allUtxos.filter { ids.contains(Self.id($0)) } } ?? []
        handler.customUtxos = selected.isEmpty ? nil : selected
    }

    /// Picks every output the wallet has now. With no outputs the selection is explicit and empty.
    func selectAll() {
        handler.customUtxos = handler.allUtxos
    }

    /// The balance the send can spend: the sum of the picked outputs, else of all outputs.
    var availableBalance: Decimal {
        handler.availableBalanceDecimal
    }

    /// Emits the available balance when the outputs or the selection change: on the calling thread after a selection, on
    /// a background queue after the wallet's own updates.
    var balancePublisher: AnyPublisher<Decimal, Never> {
        handler.balancePublisher
    }

    /// Whether a setting differs from its default.
    var settingsModified: Bool {
        handler.settingsModified
    }

    /// Emits on the thread of the change.
    var settingsModifiedPublisher: AnyPublisher<Bool, Never> {
        handler.settingsModifiedPublisher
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
}

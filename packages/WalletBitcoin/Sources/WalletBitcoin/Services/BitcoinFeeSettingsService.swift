import BitcoinCore
import Foundation
import WalletCore

/// The fee rate of a send or a swap and the fee each rate costs, for the host's fee settings screen. Meant for the main
/// thread. Creating it has no side effect.
public final class BitcoinFeeSettingsService {
    private let transactionService: UtxoTransactionService
    private let params: SendParameters

    init(transactionService: UtxoTransactionService, params: SendParameters) {
        self.transactionService = transactionService
        self.params = params
    }
}

public extension BitcoinFeeSettingsService {
    /// The rate the transaction uses now: the user's, else the recommended one; nil before the rates are known.
    var currentSatoshiPerByte: Int? {
        transactionService.currentSatoshiPerByte
    }

    /// nil before the rates are known.
    var recommendedSatoshiPerByte: Int? {
        transactionService.recommendedSatoshiPerByte
    }

    /// The fee of the transaction at the rate, in coins; nil when it cannot be built.
    func fee(satoshiPerByte: Int?) -> Decimal? {
        try? transactionService.resolveFee(params: params, satoshiPerByte: satoshiPerByte)
    }

    /// An error for a rate below the network's minimum, a warning for one below the recommended.
    func cautions(satoshiPerByte: Int?) -> [CautionNew] {
        UtxoTransactionService.validate(actualFeeRates: transactionService.actualFeeRates, satoshiPerByte: satoshiPerByte)
    }

    /// Makes the transaction use the rate, nil for the recommended one; the send screen refreshes through the
    /// transaction service.
    func set(satoshiPerByte: Int?) {
        transactionService.set(satoshiPerByte: satoshiPerByte)
    }
}

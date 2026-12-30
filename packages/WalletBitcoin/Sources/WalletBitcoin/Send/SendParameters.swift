import BitcoinCore

extension SendParameters {
    /// Each send of a kit gets its own copy: the original also serves the quote, which can be sent again after a failure.
    func copy() -> SendParameters {
        SendParameters(
            address: address,
            value: value,
            feeRate: feeRate,
            sortType: sortType,
            senderPay: senderPay,
            rbfEnabled: rbfEnabled,
            memo: memo,
            unspentOutputs: unspentOutputs,
            pluginData: pluginData,
            utxoFilters: utxoFilters,
            changeToFirstInput: changeToFirstInput
        )
    }
}

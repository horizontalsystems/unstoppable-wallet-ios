/// What a chain's pre-send handler hands to its send handler through `SendData.chain`.
/// A value type owned by the chain; it carries no key material.
public protocol ChainSendPayload {}

/// What a chain's send handler gives its fee settings screen through `FeeData.chain`.
/// A value type owned by the chain; it carries no key material.
public protocol ChainFeePayload {}

/// The fee setting a chain's transaction service gives its send handler through `TransactionSettings.chain`.
/// A value type owned by the chain; it carries no key material.
public protocol ChainTransactionSettingsPayload {}

/// A UTXO chain's fee rate setting. Generic code reads it, such as a swap that names the user's rate to its provider.
public protocol UtxoFeeRatePayload: ChainTransactionSettingsPayload {
    var satoshiPerByte: Int { get }
}

/// The fee setting a chain's send flow starts its transaction service with, through `InitialTransactionSettings.chain`.
/// A value type owned by the chain; it carries no key material.
public protocol ChainInitialTransactionSettingsPayload {}

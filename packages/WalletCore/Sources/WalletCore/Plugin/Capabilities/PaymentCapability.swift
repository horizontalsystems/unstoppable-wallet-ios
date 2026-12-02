/// Supplies the OpenCryptoPay broadcasters of the plugin's blockchains.
public protocol PaymentCapability: BlockchainPlugin {
    /// A constant: read once from `Core.init`, after `bootstrap`. Each type claims only its own payment methods.
    var openCryptoPayBroadcasters: [IOpenCryptoPayBroadcasterType.Type] { get }
}

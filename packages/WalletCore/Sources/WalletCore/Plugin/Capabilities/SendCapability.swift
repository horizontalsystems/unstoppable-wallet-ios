/// Supplies the send and pre-send handlers of the plugin's blockchains.
///
/// Handler lists are constants: they must not depend on `bootstrap`, since they may be read from an un-bootstrapped
/// instance (tests); `Core.init` reads them once, on the main thread, after `bootstrap`.
public protocol SendCapability: BlockchainPlugin {
    var sendHandlers: [SendHandler.Type] { get }
    var preSendHandlers: [PreSendHandler.Type] { get }
    /// The transaction services of the plugin's blockchains, appended after the built-in ones. Each claims only its
    /// own blockchain, so the order does not matter.
    var transactionServices: [TransactionService.Type] { get }
    /// The spend-step handlers of the plugin's blockchains, appended after the built-in ones. Each claims only its own
    /// wallets, so the order does not matter.
    var spendStepHandlers: [SpendStepHandler.Type] { get }
}

public extension SendCapability {
    var transactionServices: [TransactionService.Type] {
        []
    }

    var spendStepHandlers: [SpendStepHandler.Type] {
        []
    }
}

import WalletCore

class WCStellarSendHandlerFactory: IWCSendHandlerFactory {
    private let stellarKitManager: StellarKitManager
    private let accountManager: AccountManager
    private let coinManager: CoinManager
    private let responder: WCResponder

    init(stellarKitManager: StellarKitManager, accountManager: AccountManager, coinManager: CoinManager, responder: WCResponder) {
        self.stellarKitManager = stellarKitManager
        self.accountManager = accountManager
        self.coinManager = coinManager
        self.responder = responder
    }

    func handler(request: WCRequest, inner _: SendData?) -> ISendHandler? {
        guard let payload = request.payload as? WCStellarTransactionPayload,
              let account = accountManager.activeAccount,
              let stellarKit = try? stellarKitManager.stellarKit(account: account),
              StellarKeyRefs.key(accountType: account.type) != nil,
              let baseToken = try? coinManager.token(query: .init(blockchainType: .stellar, tokenType: .native))
        else {
            return nil
        }

        return WCStellarSendHandler(payload: payload, request: request, baseToken: baseToken, stellarKit: stellarKit, signerProvider: { [stellarKitManager] in try stellarKitManager.signer(account: account, purpose: .walletConnect) }, responder: responder, accountName: account.name)
    }
}

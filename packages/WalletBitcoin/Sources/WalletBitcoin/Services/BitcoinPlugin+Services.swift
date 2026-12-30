import HdWalletKit
import MarketKit
import WalletCore

/// What the host's Bitcoin screens act on. Every member requires a bootstrapped plugin, except the extended key ones.
public extension BitcoinPlugin {
    var restoreSettings: BitcoinRestoreSettingsService {
        BitcoinRestoreSettingsService(blockchainManager: blockchainManager)
    }

    /// nil unless `adapter` is one of the family's.
    func tokenPageService(adapter: IAdapter) -> BitcoinTokenPageService? {
        (adapter as? BitcoinBaseAdapter).map { BitcoinTokenPageService(adapter: $0) }
    }

    func receiveAddressService(wallet: Wallet) -> HDReceiveAddressService {
        HDReceiveAddressService(wallet: wallet)
    }

    /// nil unless `transactionService` is the family's fee rate service and `feeData` the fee data of its send or swap.
    func feeSettingsService(transactionService: ITransactionService, feeData: FeeData) -> BitcoinFeeSettingsService? {
        guard let transactionService = transactionService as? UtxoTransactionService, let payload = feeData.bitcoinPayload else {
            return nil
        }

        return BitcoinFeeSettingsService(transactionService: transactionService, params: payload.params)
    }

    /// nil unless `handler` is the family's pre-send handler.
    func sendSettingsService(handler: IPreSendHandler) -> BitcoinSendSettingsService? {
        guard let handler = handler as? BitcoinPreSendHandler else {
            return nil
        }

        return BitcoinSendSettingsService(handler: handler, currencyManager: currencyManager, marketKit: marketKit)
    }

    /// The replacement of a sent transaction, for a `SendViewModel`; nil unless the record and the adapter are the
    /// family's.
    func resendSendData(record: TransactionRecord, adapter: ITransactionsAdapter, type: ResendTransactionType) -> SendData? {
        guard let record = record as? BitcoinOutgoingTransactionRecord, let adapter = adapter as? BitcoinBaseAdapter else {
            return nil
        }

        return .bitcoinResend(BitcoinResendRequest(token: adapter.token, transaction: record, type: type))
    }

    /// The fee of a replacement; nil when the transaction cannot be replaced.
    func resendFeeService(transactionService: ITransactionService?) -> BitcoinResendTransactionService? {
        transactionService as? BitcoinResendTransactionService
    }

    /// Gives keys of the account, a private one in the private modes: create it only for a screen that shows them. A public key
    /// that is not stored yet is read from the account's signer.
    func extendedKeyService(
        mode: BitcoinExtendedKeyMode, account: WalletCore.Account, accountPublicKeys: AccountPublicKeyManager, signerProvider: any ISignerProvider,
        secretExporter: any IAccountSecretExporter
    ) -> BitcoinExtendedKeyService {
        BitcoinExtendedKeyService(mode: mode, account: account, secretExporter: secretExporter) { key in
            if let publicKey = accountPublicKeys.extendedPublicKey(account: account, key: key) {
                return publicKey
            }

            let context = SigningContext(accountId: account.id, blockchainUid: nil, purpose: .transaction)
            let keys = try await signerProvider.signer(for: account)?.publicKeys(for: [PublicKeyRequest(key: key, kind: .extendedPublicKey)], context: context)
            return try keys?.first.map { try HDPublicKey(extendedKey: $0) }
        }
    }

    /// The extended keys the account has.
    func extendedKeyModes(accountType: AccountType) -> Set<BitcoinExtendedKeyMode> {
        BitcoinExtendedKeyService.modes(accountType: accountType)
    }
}

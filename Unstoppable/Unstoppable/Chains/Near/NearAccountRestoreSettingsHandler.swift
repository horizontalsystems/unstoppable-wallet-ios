import MarketKit
import WalletCore
import WalletNear

/// The NEAR account a restored phrase opens, among those its key controls. A mainnet setting:
/// testnet and watch accounts always open the implicit account or the watched address.
final class NearAccountRestoreSettingsHandler: RestoreSettingsHandler {
    private let service: NearAccountSearchService
    private var entered = false

    init(service: NearAccountSearchService) {
        self.service = service
        super.init()
    }

    override class func instance(blockchainType: BlockchainType, accountType: AccountType?) -> IRestoreSettingsHandler? {
        // the account before the plugin: a call with no account (the debug check at launch) returns here
        guard blockchainType == .near, case .mnemonic = accountType,
              let service = Core.instance?.registry.plugin(NearPlugin.self)?.accountSearchService(accountType: accountType)
        else {
            return nil
        }

        return NearAccountRestoreSettingsHandler(service: service)
    }
}

extension NearAccountRestoreSettingsHandler: IRestoreSettingsHandler {
    func request(token _: Token, statPage _: StatPage?, onEnter: @escaping (RestoreSettings) -> Void, onCancel: @escaping () -> Void) {
        entered = false

        Coordinator.shared.present { [self] isPresented in
            NearAccountPickerView(service: service, isPresented: isPresented, onSelect: { [self] accountId in
                entered = true
                onEnter([.nearAccountId: accountId])
            }, onUseDefault: { [self] in
                entered = true
                onEnter([:])
            })
        } onDismiss: { [self] in
            if !entered {
                onCancel()
            }
        }
    }
}

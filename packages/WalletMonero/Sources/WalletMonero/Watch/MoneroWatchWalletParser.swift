import MoneroKit
import WalletCore

class MoneroWatchWalletParser {
    func parseAndValidate(address: Address, viewKey: String, forceRequiredFields: Bool) -> WatchViewKeyResult {
        var validViewKey: String?

        let viewKeyError: String?
        if viewKey.isEmpty {
            if forceRequiredFields {
                viewKeyError = String(localized: "watch_address.view_key.error.required", bundle: .module)
            } else {
                viewKeyError = nil
            }
        } else {
            let isValidViewKey = MoneroKit.Kit.isValid(
                viewKey: viewKey,
                address: address.raw,
                isViewKey: true,
                networkType: .mainnet
            )

            if isValidViewKey {
                validViewKey = viewKey
                viewKeyError = nil
            } else {
                viewKeyError = String(localized: "watch_address.view_key.error.invalid", bundle: .module)
            }
        }

        let accountType = validViewKey.map { AccountType.moneroWatchAccount(address: address.raw, viewKey: $0) }
        return WatchViewKeyResult(accountType: accountType, viewKeyError: viewKeyError)
    }

    func parse(uri: AddressUri) -> WatchLink? {
        guard uri.scheme == "monero_wallet", MoneroKit.Kit.isValid(address: uri.address, networkType: MoneroAdapter.networkType) else {
            return nil
        }

        let address = Address(raw: uri.address, domain: nil, blockchainType: .monero)
        let viewKey = uri.unhandledParameters["view_key"] ?? ""
        let birthdayHeight = uri.unhandledParameters["height"].map { Int($0) ?? 0 }

        return WatchLink(address: address, viewKey: viewKey, birthdayHeight: birthdayHeight)
    }
}

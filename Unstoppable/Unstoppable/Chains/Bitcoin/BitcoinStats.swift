import WalletBitcoin
import WalletCore

extension StatPage {
    static let accountExtendedPrivateKey = StatPage(rawValue: "account_extended_private_key")
    static let accountExtendedPublicKey = StatPage(rawValue: "account_extended_public_key")
    static let bip32RootKey = StatPage(rawValue: "bip32_root_key")
    static let blockchainSettingsBtc = StatPage(rawValue: "blockchain_settings_btc")
}

/// The events the core cases sent, with the same names and wire parameters.
extension StatEvent {
    static func openBlockchainSettingsBtc(chainUid: String) -> StatEvent {
        .custom(name: "open_page", params: [.page: StatPage.blockchainSettingsBtc.rawValue, .chainUid: chainUid])
    }

    static func switchBtcSource(chainUid: String, type: BtcRestoreMode) -> StatEvent {
        .custom(name: "switch_btc_source", params: [.chainUid: chainUid, .type: type.rawValue])
    }
}

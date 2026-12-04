import Foundation
import MarketKit
import MoneroKit
import SwiftUI
import WalletCore

extension MoneroPlugin: AccountCapability {
    /// A Monero wallet comes from a BIP39 phrase, a 25-word Monero phrase or a watch account (an address and its view key).
    public func supports(accountType: AccountType, token: Token) -> Bool? {
        guard token.blockchainType == .monero else {
            return nil
        }

        switch accountType {
        case .mnemonic, .moneroMnemonic: return token.type == .native
        case .moneroWatchAccount: return true
        default: return false
        }
    }

    public var watchAddressSupports: [WatchAddressSupport] {
        [WatchAddressSupport(blockchainType: .monero, priority: 1100)]
    }

    /// A Monero address alone opens no account: it needs its view key, through `watchAccountType(address:viewKey:viewKeyRequired:)`.
    public func watchAccountType(address _: Address) throws -> AccountType? {
        nil
    }

    public func watchRequiresViewKey(blockchainType: BlockchainType) -> Bool {
        blockchainType == .monero
    }

    public func watchAccountType(address: Address, viewKey: String, viewKeyRequired: Bool) -> WatchViewKeyResult? {
        guard address.blockchainType == .monero else {
            return nil
        }

        return MoneroWatchWalletParser().parseAndValidate(address: address, viewKey: viewKey, forceRequiredFields: viewKeyRequired)
    }

    public func watchLink(uri: AddressUri) -> WatchLink? {
        MoneroWatchWalletParser().parse(uri: uri)
    }

    public var mnemonicWordList: MnemonicWordList? {
        MoneroMnemonicWordList()
    }

    public func privateKeyItems(account: Account) -> [KeyScreenItem] {
        guard case .mnemonic = account.type else {
            return []
        }

        let accountType = account.type

        return [
            KeyScreenItem(
                title: String(localized: "private_keys.monero_private_key", bundle: .module),
                description: String(localized: "private_keys.monero_private_key.description", bundle: .module),
                statPage: .moneroPrivateKeys,
                testTag: TestTags.privateKeysMoneroPrivateKey,
                placement: .end,
                destination: { AnyView(MoneroKeyView(accountType: accountType, mode: .privateKeys)) }
            ),
        ]
    }

    public func publicKeyItems(account: Account) -> [KeyScreenItem] {
        guard case .mnemonic = account.type else {
            return []
        }

        let accountType = account.type

        return [
            KeyScreenItem(
                title: String(localized: "public_keys.monero_public_key", bundle: .module),
                description: String(localized: "public_keys.monero_public_key.description", bundle: .module),
                // logged by the screen itself, on page `.privateKeys` (parity with the UIKit screen)
                statPage: nil,
                testTag: TestTags.publicKeysMoneroPublicKey,
                placement: .end,
                destination: {
                    AnyView(
                        MoneroKeyView(accountType: accountType, mode: .publicKeys)
                            .onFirstAppear { stat(page: .privateKeys, event: .open(page: .moneroPublicKeys)) }
                    )
                }
            ),
        ]
    }
}

extension MoneroPlugin: AddressCapability {
    public func addressParserItems(blockchainType: BlockchainType, withEns _: Bool) -> [IAddressParserItem] {
        guard blockchainType == .monero else {
            return []
        }

        return [MoneroAddressParserItem()]
    }
}

extension MoneroPlugin: RestoreSettingsCapability {
    public func birthdayInputProvider(blockchainType: BlockchainType) -> IBirthdayInputProvider? {
        guard blockchainType == .monero else {
            return nil
        }

        return MoneroBirthdayInputProvider()
    }

    /// A new wallet scans from today's height.
    public func createdAccountValue(type: RestoreSettingType, blockchainType: BlockchainType) -> String? {
        guard blockchainType == .monero, type == .birthdayHeight else {
            return nil
        }

        return "\(MoneroKit.RestoreHeight.getHeight(date: Date()))"
    }
}

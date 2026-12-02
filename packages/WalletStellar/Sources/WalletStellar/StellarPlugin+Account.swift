import MarketKit
import stellarsdk
import SwiftUI
import WalletCore

extension StellarPlugin: AccountCapability {
    public func supports(accountType: AccountType, token: Token) -> Bool? {
        guard token.blockchainType == .stellar else {
            return nil
        }

        switch accountType {
        case .mnemonic, .stellarSecretKey, .stellarAccount:
            switch token.type {
            case .native, .stellar: return true
            default: return false
            }
        default:
            return false
        }
    }

    public var watchAddressSupports: [WatchAddressSupport] {
        [WatchAddressSupport(blockchainType: .stellar, priority: 800)]
    }

    public func watchAccountType(address: Address) throws -> AccountType? {
        guard address.blockchainType == .stellar else {
            return nil
        }

        return .stellarAccount(accountId: address.raw)
    }

    public func accountType(privateKey: String) -> AccountType? {
        guard (try? KeyPair(secretSeed: privateKey)) != nil else {
            return nil
        }

        return .stellarSecretKey(secretSeed: privateKey)
    }

    public func privateKeyItems(account: WalletCore.Account) -> [KeyScreenItem] {
        switch account.type {
        case .mnemonic, .stellarSecretKey: ()
        default: return []
        }

        let accountType = account.type

        return [
            KeyScreenItem(
                title: "private_keys.stellar_secret_key".localized,
                description: "private_keys.stellar_secret_key.description".localized,
                statPage: .stellarSecretKey,
                testTag: TestTags.privateKeysStellarSecretKey
            ) {
                AnyView(
                    SecretKeyView(
                        title: "stellar_secret_key.title".localized,
                        hint: "stellar_secret_key.tap_to_show".localized,
                        statPage: .stellarSecretKey,
                        copyEvent: .copyStellarSecretKey
                    ) {
                        StellarKitManager.secretSeed(accountType: accountType)
                    }
                )
            },
        ]
    }
}

extension StellarPlugin: AddressCapability {
    public func addressParserItems(blockchainType: BlockchainType, withEns _: Bool) -> [IAddressParserItem] {
        guard blockchainType == .stellar else {
            return []
        }

        return [StellarAddressParserItem()]
    }
}

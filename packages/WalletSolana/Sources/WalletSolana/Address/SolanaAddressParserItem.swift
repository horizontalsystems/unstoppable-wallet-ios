import MarketKit
import RxSwift
import SolanaKit
import WalletCore

class SolanaAddressParserItem: IAddressParserItem {
    var blockchainType: MarketKit.BlockchainType = .solana

    func handle(address: String) -> Single<WalletCore.Address> {
        do {
            _ = try SolanaKit.Address(address)
            return Single.just(WalletCore.Address(raw: address, blockchainType: blockchainType))
        } catch {
            return Single.error(error)
        }
    }

    func isValid(address: String) -> Single<Bool> {
        do {
            _ = try SolanaKit.Address(address)
            return Single.just(true)
        } catch {
            return Single.just(false)
        }
    }
}

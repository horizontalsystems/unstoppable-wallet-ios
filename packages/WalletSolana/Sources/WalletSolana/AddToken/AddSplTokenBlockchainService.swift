import Foundation
import HsToolKit
import MarketKit
import SolanaKit
import WalletCore

class AddSplTokenBlockchainService {
    private let blockchain: Blockchain
    private let networkManager: NetworkManager
    private let jupiterApiKey: String?

    init(blockchain: Blockchain, networkManager: NetworkManager, jupiterApiKey: String?) {
        self.blockchain = blockchain
        self.networkManager = networkManager
        self.jupiterApiKey = jupiterApiKey
    }
}

extension AddSplTokenBlockchainService: IAddTokenBlockchainService {
    var placeholder: String {
        String(localized: "add_token.input_placeholder.mint_address", bundle: .module)
    }

    func validate(reference: String) throws {
        do {
            _ = try SolanaKit.Address(reference)
        } catch {
            throw TokenError.invalidAddress
        }
    }

    func tokenQuery(reference: String) -> TokenQuery {
        TokenQuery(blockchainType: .solana, tokenType: .spl(address: reference))
    }

    func token(reference: String) async throws -> MarketKit.Token {
        guard (try? SolanaKit.Address(reference)) != nil else {
            throw TokenError.invalidAddress
        }

        let tokenQuery = tokenQuery(reference: reference)

        do {
            let info = try await SolanaKit.Kit.tokenInfo(
                networkManager: networkManager,
                apiKey: jupiterApiKey,
                mintAddress: reference
            )

            return Token(
                coin: Coin(uid: tokenQuery.customCoinUid, name: info.name, code: info.symbol),
                blockchain: blockchain,
                type: tokenQuery.tokenType,
                decimals: info.decimals
            )
        } catch {
            throw TokenError.notFound(blockchainName: blockchain.name)
        }
    }
}

extension AddSplTokenBlockchainService {
    enum TokenError: LocalizedError {
        case invalidAddress
        case notFound(blockchainName: String)

        var errorDescription: String? {
            switch self {
            case .invalidAddress: return String(localized: "add_token.invalid_mint_address", bundle: .module)
            case let .notFound(blockchainName): return String(localized: "add_token.mint_address_not_found \(blockchainName)", bundle: .module)
            }
        }
    }
}

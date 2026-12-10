import MarketKit

public protocol IAddTokenBlockchainService {
    var placeholder: String { get }
    func validate(reference: String) throws
    func tokenQuery(reference: String) -> TokenQuery
    func token(reference: String) async throws -> Token
}

public extension IAddTokenBlockchainService {
    /// The generic contract address placeholder; a chain overrides it only with its own words.
    var placeholder: String {
        "add_token.input_placeholder.contract_address".localized
    }
}

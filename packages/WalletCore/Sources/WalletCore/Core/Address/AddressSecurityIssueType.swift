import MarketKit

public enum AddressSecurityIssueType: CaseIterable, Identifiable {
    case phishing

    public var id: Self {
        self
    }

    var defaultValue: Bool {
        switch self {
        case .phishing: return true
        }
    }

    var storageKey: String {
        switch self {
        case .phishing: return "phishing-check"
        }
    }

    func supports(token: Token) -> Bool {
        switch self {
        case .phishing: return token.blockchainType.supportsPhishingCheck
        }
    }

    static func issueTypes(token: Token) -> [Self] {
        allCases.filter { $0.supports(token: token) }
    }
}

public struct ResolvedAddress: Hashable {
    public init(address: String, issueTypes: [AddressSecurityIssueType]) {
        self.address = address
        self.issueTypes = issueTypes
    }

    public let address: String
    public let issueTypes: [AddressSecurityIssueType]
}

public extension ResolvedAddress {
    var isPhishing: Bool {
        issueTypes.contains(.phishing)
    }
}

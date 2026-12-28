import MarketKit

/// Where a restored wallet gets its history from. The raw values are stored.
public enum BtcRestoreMode: String, CaseIterable, Identifiable, Codable {
    case blockchair
    case hybrid
    case blockchain

    public var id: Self {
        self
    }
}

extension BlockchainType {
    func supports(restoreMode: BtcRestoreMode) -> Bool {
        guard case .blockchair = restoreMode else {
            return true
        }

        switch self {
        case .bitcoin, .bitcoinCash, .litecoin: return true
        default: return false
        }
    }
}

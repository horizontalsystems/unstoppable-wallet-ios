import MarketKit

extension BlockchainType {
    /// The chain's transactions come from one account-wide source rather than one per token.
    var usesSingleTransactionSource: Bool {
        descriptor?.flags.contains(.singleTransactionSource) ?? false
    }

    /// The transaction list can be filtered by a contact's address on this chain.
    var supportsTransactionContactFilter: Bool {
        descriptor?.flags.contains(.transactionContactFilter) ?? false
    }

    /// The send form offers the phishing check for an address on this chain.
    var supportsPhishingCheck: Bool {
        descriptor?.flags.contains(.phishingCheck) ?? false
    }

    /// HashDit can screen an address on this chain.
    var supportsHashDitCheck: Bool {
        descriptor?.flags.contains(.hashDitCheck) ?? false
    }

    /// Private send can pay out on this chain.
    var supportsPrivateSend: Bool {
        !(descriptor?.flags.contains(.privateSendUnsupported) ?? false)
    }

    /// The chain is privacy-native, so swap private send is not offered for it.
    var excludedFromSwapPrivateSend: Bool {
        descriptor?.flags.contains(.swapPrivateSendExcluded) ?? false
    }

    /// A payment on this chain carries a destination tag instead of a memo.
    var carriesDestinationTag: Bool {
        descriptor?.flags.contains(.destinationTag) ?? false
    }

    /// The app status screen lists this chain's adapter status.
    var appStatusVisible: Bool {
        descriptor?.flags.contains(.appStatusVisible) ?? false
    }
}

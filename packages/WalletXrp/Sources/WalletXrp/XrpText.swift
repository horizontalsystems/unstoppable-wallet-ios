import WalletCore

/// The package's words that several screens share.
enum XrpText {
    /// "Destination Tag": the title of the field, of its cautions and of its confirmation row.
    static var destinationTag: String {
        String(localized: "send.xrp.destination_tag", bundle: .module)
    }
}

extension SendFieldTitle {
    /// "Destination Tag"
    static var xrpDestinationTag: SendFieldTitle {
        .custom(XrpText.destinationTag)
    }
}

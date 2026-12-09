import MarketKit

public extension MemoType {
    /// The one question every flow that has to hand an identifier to a counterparty must ask. It is
    /// NOT "does this chain have a memo field" — it is "will a memo attached here actually reach the
    /// owner of the destination address, readable by them".
    ///
    /// A swap/private-send provider matches an incoming deposit to its order by that identifier, and
    /// a deposit it cannot match is typically unrecoverable (API.txt §5), so only .onChainPublic is
    /// safe to proceed on:
    ///   .local          — kept on this device only, never broadcast (Monero writes it as a wallet
    ///                     user note). The counterparty could never see it, yet the send would look
    ///                     successful.
    ///   .onChainPrivate — encrypted on-chain (Zano transfer comment, shielded Zcash memo). Whether
    ///                     the counterparty decrypts and reads it is unverifiable from the client,
    ///                     and the failure mode is lost funds. Relax only with evidence.
    ///   .none           — no memo is carried at all (EVM, Tron, Solana, transparent Zcash).
    ///
    /// Do not simplify this to `!= .none`.
    var deliversAttachment: Bool {
        switch self {
        case .onChainPublic: true
        case .onChainPrivate, .local, .none: false
        }
    }
}

public extension BlockchainType {
    // How far a memo travels on a plain transfer that THIS APP builds for this chain. It is the
    // single answer behind both the Private Send deposit gate and the USwap deposit builders, so the
    // two cannot drift apart; every IPreSendHandler with a chain-constant answer reads it too.
    //
    // Where a chain's answer varies by address this returns the MOST reachable of the possibilities
    // (Zcash: .onChainPrivate shielded, .none transparent), so `deliversAttachment == false` here is
    // conclusive for every address on the chain, while `true` may still need narrowing by address —
    // which is what ZcashPreSendHandler.memoType(address:) in packages/WalletZcash overrides to do.
    //
    // Each chain's answer is its descriptor's `memo`; a chain no plugin describes carries none.
    var memoType: MemoType {
        descriptor?.memo.type ?? .none
    }

    /// The send form's memo limit in UTF-8 bytes, as on Android (ChainPlugin SendMemoSupport.maxBytes):
    /// OP_RETURN relays 80 bytes of data on Bitcoin, Litecoin and Dash and 220 on Bitcoin Cash and eCash,
    /// a Zcash memo field holds 512. TON stays within one comment cell; Monero's 120 is a local note.
    var memoMaxBytes: Int? {
        descriptor?.memo.maxBytes
    }

    /// Chains whose transfer memo rides an OP_RETURN output (80 bytes on Bitcoin, Litecoin and Dash, 220 on
    /// Bitcoin Cash and eCash), as on Android (MemoDelivery.kt memoRidesOpReturn): a swap route memo there
    /// cannot name a unified Zcash address. TON and Stellar memos are short too, but no vault route sells
    /// them into ZEC.
    var memoRidesOpReturn: Bool {
        descriptor?.memo.ridesOpReturn ?? false
    }
}

public extension USwapMultiSwapApi.Attachment {
    /// Whether a deposit on this chain can carry the attachment at all, before anything is built:
    /// A destination-tag chain (XRP) by its tag, every other chain by a memo the chain delivers.
    static func validate(_ attachment: USwapMultiSwapApi.Attachment?, blockchainType: BlockchainType) throws {
        if blockchainType.carriesDestinationTag {
            _ = try destinationTag(attachment)
        } else {
            _ = try memo(attachment, memoType: blockchainType.memoType)
        }
    }
}

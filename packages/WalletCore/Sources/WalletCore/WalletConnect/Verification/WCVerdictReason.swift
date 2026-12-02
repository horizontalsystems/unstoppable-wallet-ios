public enum WCVerdictReason: Equatable {
    case tokenSwapCarriesNativeValue
    case swapRouterUnsupported(chain: String)
    case swapNotToCanonicalRouter
    case missingSigner
    case malformedSigner
    case signerNotApproved(chain: String)
    case chainNotInSession(chain: String)
    case originScam
    case originInvalid
    case typedDataDomainWithoutChain
    case typedDataDomainChainNotApproved(chainId: Int)
    case ethSignBlindHash
    case ethSignUnreadable
    case permitUnlimitedAllowance(spender: String)
    /// A plugin verifier's reason: `id` names it where it is compared or logged, `message` is its localized text.
    case plugin(id: String, message: String)

    var text: String {
        switch self {
        case .tokenSwapCarriesNativeValue: return "wallet_connect.verdict.token_swap_native_value".localized
        case let .swapRouterUnsupported(chain): return "wallet_connect.verdict.swap_router_unsupported".localized(chain)
        case .swapNotToCanonicalRouter: return "wallet_connect.verdict.swap_not_canonical_router".localized
        case .missingSigner: return "wallet_connect.verdict.missing_signer".localized
        case .malformedSigner: return "wallet_connect.verdict.malformed_signer".localized
        case let .signerNotApproved(chain): return "wallet_connect.verdict.signer_not_approved".localized(chain)
        case let .chainNotInSession(chain): return "wallet_connect.verdict.chain_not_in_session".localized(chain)
        case .originScam: return "wallet_connect.verdict.origin_scam".localized
        case .originInvalid: return "wallet_connect.verdict.origin_invalid".localized
        case .typedDataDomainWithoutChain: return "wallet_connect.verdict.typed_data_no_chain".localized
        case let .typedDataDomainChainNotApproved(chainId): return "wallet_connect.verdict.typed_data_chain_not_approved".localized(String(chainId))
        case .ethSignBlindHash: return "wallet_connect.verdict.eth_sign_blind_hash".localized
        case .ethSignUnreadable: return "wallet_connect.verdict.eth_sign_unreadable".localized
        case let .permitUnlimitedAllowance(spender): return "wallet_connect.verdict.permit_unlimited".localized(spender)
        case let .plugin(_, message): return message
        }
    }

    /// Structural, except that `.plugin` reasons compare by `id` only.
    public static func == (lhs: WCVerdictReason, rhs: WCVerdictReason) -> Bool {
        switch lhs {
        case .tokenSwapCarriesNativeValue:
            guard case .tokenSwapCarriesNativeValue = rhs else { return false }
        case let .swapRouterUnsupported(chain):
            guard case .swapRouterUnsupported(chain) = rhs else { return false }
        case .swapNotToCanonicalRouter:
            guard case .swapNotToCanonicalRouter = rhs else { return false }
        case .missingSigner:
            guard case .missingSigner = rhs else { return false }
        case .malformedSigner:
            guard case .malformedSigner = rhs else { return false }
        case let .signerNotApproved(chain):
            guard case .signerNotApproved(chain) = rhs else { return false }
        case let .chainNotInSession(chain):
            guard case .chainNotInSession(chain) = rhs else { return false }
        case .originScam:
            guard case .originScam = rhs else { return false }
        case .originInvalid:
            guard case .originInvalid = rhs else { return false }
        case .typedDataDomainWithoutChain:
            guard case .typedDataDomainWithoutChain = rhs else { return false }
        case let .typedDataDomainChainNotApproved(chainId):
            guard case .typedDataDomainChainNotApproved(chainId) = rhs else { return false }
        case .ethSignBlindHash:
            guard case .ethSignBlindHash = rhs else { return false }
        case .ethSignUnreadable:
            guard case .ethSignUnreadable = rhs else { return false }
        case let .permitUnlimitedAllowance(spender):
            guard case .permitUnlimitedAllowance(spender) = rhs else { return false }
        case let .plugin(id, _):
            guard case .plugin(id, _) = rhs else { return false }
        }
        return true
    }
}

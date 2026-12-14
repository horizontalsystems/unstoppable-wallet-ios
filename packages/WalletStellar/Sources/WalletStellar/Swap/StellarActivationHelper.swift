import MarketKit
import StellarKit
import WalletCore

/// The trustline pre-swap step (the EIP-20 approve analogue), keyed on the buy token being a Stellar
/// classic asset, never on a provider: every route delivering such an asset to the user's own account
/// gets it. The recipient is ignored; the server still pre-flights the trustline at commit.
struct StellarActivationHelper {
    let kitManager: StellarKitManager

    /// Non-nil when tokenOut is a Stellar classic asset the active account holds no trustline for.
    /// An unsynced/unknown account does NOT block (nil): the server pre-flight at commit remains the
    /// authority; this only drives the inline button UX.
    func activation(tokenOut: Token) -> SwapActivation? {
        guard case let .stellar(code, issuer) = tokenOut.type else {
            return nil // native XLM needs no trustline
        }
        guard let account = kitManager.stellarKit?.account else {
            return nil
        }
        let asset = StellarKit.Asset.asset(code: code, issuer: issuer)

        guard account.assetBalanceMap[asset] == nil else {
            return nil
        }

        return SwapActivation(title: String(localized: "swap.activate_asset \(asset.code)", bundle: .module), step: StellarActivationStep(asset: asset))
    }
}

/// Mirrors MultiSwapAllowanceHelper.UnlockStep: identifies the trustline-activation pre-swap
/// step and carries the asset to activate into the app's pre-swap screen.
public final class StellarActivationStep: MultiSwapPreSwapStep {
    let asset: StellarKit.Asset

    init(asset: StellarKit.Asset) {
        self.asset = asset
    }

    override public var id: String {
        "stellar_trustline_activation"
    }

    /// The `changeTrust` with no limit that creates the trustline: the exact SendData the Receive screen's
    /// activation uses.
    public func sendData(tokenOut: Token) -> SendData {
        .stellarTrustlineActivation(asset: asset, token: tokenOut)
    }
}

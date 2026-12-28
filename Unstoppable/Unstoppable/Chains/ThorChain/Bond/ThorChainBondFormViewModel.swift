import Combine
import Foundation
import MarketKit
import WalletCore
import WalletThorChain

@MainActor
final class ThorChainBondFormViewModel: ObservableObject {
    private let formService: ThorChainBondFormService
    private var cancellables = Set<AnyCancellable>()
    private var shownBefore = false

    let token: Token
    let action: ThorChainBondAction
    /// Opened without a node: the user enters one.
    let nodeEditable: Bool
    let input: ThorChainBondAmountInput

    @Published private(set) var state: ThorChainBondFormService.State

    init(service: ThorChainBondService, action: ThorChainBondAction, nodeAddress: String?, amount: Decimal?) {
        token = service.token
        self.action = action
        nodeEditable = nodeAddress == nil
        input = ThorChainBondAmountInput(service: service, amount: amount)
        formService = ThorChainBondFormService(service: service, action: action, nodeAddress: nodeAddress)
        state = formService.state

        formService.$state
            .sink { [weak self] in self?.state = $0 }
            .store(in: &cancellables)

        input.$amount
            .sink { [formService] in formService.set(amount: $0) }
            .store(in: &cancellables)
    }

    var nodeViewItem: NodeViewItem? {
        state.node.map {
            NodeViewItem(status: $0.status.title, operatorFee: ThorChainBondFormat.percent($0.operatorFeePercent))
        }
    }

    /// What stands between the user and the next step, or "Next".
    var nextTitle: String {
        if state.nodeAddress == nil {
            return "thorchain.bond.enter_node".localized
        }

        if state.error == .insufficientBalance || state.error == .insufficientFee {
            return "send.insufficient_balance".localized
        }

        if (state.amount ?? 0) == 0 {
            return "send.enter_amount".localized
        }

        return "send.next_button".localized
    }

    /// Insufficient balance is told by the button alone; the others need a sentence.
    var errorText: String? {
        state.error?.text(decimals: token.decimals)
    }

    /// The node could not be read: the only error offered a Retry; the others are read again when the form is back in front.
    var canRetry: Bool {
        state.error == .nodeUnavailable
    }

    func onRetry() {
        formService.reload()
    }

    func set(nodeAddress: String) {
        formService.set(nodeAddress: nodeAddress)
    }

    /// Back from the confirmation, or from another app, the node is read again. What it was refused for there is then
    /// explained here, a whole bond that has changed since included: that one until the amount is chosen again.
    func onShown() {
        guard shownBefore else {
            shownBefore = true
            return
        }

        formService.reload()
    }

    func confirmation() -> ThorChainBondRoute.Confirmation? {
        formService.sendData().map {
            .init(
                sendData: $0,
                title: action == .bond ? "thorchain.bond.confirm_bond".localized : "thorchain.bond.confirm_unbond".localized,
                closesBonding: true
            )
        }
    }

    struct NodeViewItem {
        let status: String
        let operatorFee: String
    }
}

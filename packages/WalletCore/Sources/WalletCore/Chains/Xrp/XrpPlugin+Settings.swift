import Combine
import MarketKit
import SwiftUI

extension XrpPlugin: NetworkSettingsCapability {
    func networkSettingsItems() -> [NetworkSettingsItem] {
        [
            NetworkSettingsItem(
                blockchainType: .xrp,
                title: nodeManager.node(network: kitManager.network).name,
                openStatEvent: .openBlockchainSettingsXrp,
                destination: { blockchain, isPresented in
                    AnyView(NodeNetworkView(blockchain: blockchain, isPresented: isPresented))
                }
            ),
        ]
    }

    var networkSettingsUpdated: AnyPublisher<Void, Never> {
        nodeManager.nodeUpdatedPublisher
            .map { _ in () }
            .eraseToAnyPublisher()
    }
}

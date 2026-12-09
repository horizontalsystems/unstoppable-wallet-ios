import EvmKit
import Foundation
import Testing
import TronKit
@testable import WalletCore

struct TronRpcSourceFactoryTests {
    private let gridKeys = ["grid-key-1", "grid-key-2"]

    private let unstoppable = EvmKit.RpcNode(url: URL(string: "https://tron-rpc.unstoppable.money")!, headers: ["X-API-Key": "hs-key"])
    private let publicNode = EvmKit.RpcNode(url: URL(string: "https://tron-rpc.publicnode.com")!)
    private let custom = EvmKit.RpcNode(url: URL(string: "https://tron-custom.example")!, auth: "user:secret", isUserAdded: true)
    private let customGrid = EvmKit.RpcNode(
        url: URL(string: "https://my.trongrid.io.proxy.example/")!, auth: "own-secret", headers: ["X-Own": "own"], isUserAdded: true
    )
    private let nile = EvmKit.RpcNode(url: URL(string: "https://nile.trongrid.io/")!, auth: "nile-key")
    private let gridPlain = EvmKit.RpcNode(url: URL(string: "https://api.trongrid.io")!)
    private let gridOtherSpelling = EvmKit.RpcNode(url: URL(string: "https://api.trongrid.io/jsonrpc/")!, isUserAdded: true)
    private let webSocketUrl = URL(string: "wss://tron-custom-ws.example")!
    private let mainNetGridUrl = URL(string: TronKit.Network.mainNet.tronGridUrl)!

    private func nodes(_ evmRpcSource: EvmKit.RpcSource, network: TronKit.Network = .mainNet) -> [TronKit.RpcNode] {
        TronRpcSourceFactory.rpcSource(evmRpcSource: evmRpcSource, network: network, tronGridApiKeys: gridKeys).nodes
    }

    @Test func poolKeepsOrderCredentialsAndUserAdded() {
        let result = nodes(.httpPool(nodes: [unstoppable, publicNode, custom]))

        #expect(result.map(\.url) == [unstoppable.url, publicNode.url, custom.url])

        #expect(result[0].headers == ["X-API-Key": "hs-key"])
        #expect(result[0].auth == nil)
        #expect(result[0].apiKeys.isEmpty)
        #expect(!result[0].isUserAdded)

        #expect(result[1].headers.isEmpty)
        #expect(result[1].auth == nil)
        #expect(result[1].apiKeys.isEmpty)

        #expect(result[2].auth == "user:secret")
        #expect(result[2].headers.isEmpty)
        #expect(result[2].apiKeys.isEmpty)
        #expect(result[2].isUserAdded)
    }

    @Test func tronGridNodeBecomesOfficialNodeWithKeysOnly() {
        let result = nodes(.httpPool(nodes: [unstoppable, customGrid]))

        #expect(result.count == 2)
        #expect(result[1].url == mainNetGridUrl)
        #expect(result[1].apiKeys == gridKeys)
        #expect(result[1].auth == nil)
        #expect(result[1].headers.isEmpty)
        #expect(result[1].isUserAdded)
        #expect(result.filter { !$0.apiKeys.isEmpty }.count == 1)
    }

    @Test func tronGridNodeFollowsNetwork() {
        let result = nodes(.httpPool(nodes: [nile]), network: .nileTestnet)

        #expect(result.map(\.url.absoluteString) == [TronKit.Network.nileTestnet.tronGridUrl])
        #expect(result.first?.apiKeys == gridKeys)
        #expect(result.first?.auth == nil)
    }

    @Test func twoTronGridSpellingsCollapseToOneNode() {
        let result = nodes(.httpPool(nodes: [gridPlain, publicNode, gridOtherSpelling]))

        #expect(result.map(\.url) == [mainNetGridUrl, publicNode.url])
        #expect(result.first?.isUserAdded == false)
    }

    @Test func singleNodePoolGivesOneNode() {
        let result = nodes(.httpPool(nodes: [publicNode]))

        #expect(result == [TronKit.RpcNode(url: publicNode.url)])
    }

    @Test func webSocketGivesOneNodeWithItsUrl() {
        let result = nodes(.webSocket(url: webSocketUrl, auth: "ws-secret"))

        #expect(result == [TronKit.RpcNode(url: webSocketUrl)])
    }
}

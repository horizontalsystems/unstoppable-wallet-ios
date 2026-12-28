import Foundation
import MarketKit
import SwiftUI
import Testing
import UIKit
@testable import Unstoppable
@testable import WalletBitcoin
@testable import WalletCore

/// Renders the replacement form of `BitcoinUI`. The logic behind it is pinned by WalletBitcoinTests' `BitcoinResendTests`.
struct BitcoinResendFormTests {
    private let token = Token(coin: Coin(uid: "bitcoin", name: "Bitcoin", code: "BTC"),
                              blockchain: Blockchain(type: .bitcoin, name: "Bitcoin", explorerUrl: nil), type: .native, decimals: 8)
    private let currency = Currency(code: "USD", symbol: "$", decimal: 2)

    private func data(type: ResendTransactionType) -> BitcoinResendData {
        let cancel = type == .cancel
        let record = BitcoinOutgoingTransactionRecord(
            token: token, source: .init(blockchainType: .bitcoin, meta: nil), uid: "replacement", transactionHash: String(repeating: "b", count: 64),
            transactionIndex: 0, blockHeight: nil, confirmationsThreshold: 3, date: Date(timeIntervalSince1970: 1_700_000_000),
            fee: Decimal(string: "0.000012"), failed: false, lockInfo: nil, conflictingHash: nil, showRawTransaction: false,
            amount: Decimal(string: "0.00123456")!, to: "bc1qrecipient000000000000000000000000000000", sentToSelf: cancel,
            memo: cancel ? nil : "Test memo", replaceable: true
        )
        return BitcoinResendData(record: record, type: type)
    }

    @MainActor @Test func renderBitcoinForms() async throws {
        let service = BitcoinResendTransactionService(originalSize: 200, feeRange: 1000 ..< 10000) { 6 }
        try await service.sync()
        for type in [ResendTransactionType.speedUp, .cancel] {
            let data = data(type: type)
            let sections = data.sections(baseToken: token, currency: currency, rates: ["bitcoin": 60000])
            let content = VStack(spacing: 16) {
                sections.sectionViews
                BitcoinResendFeeView(service: service)
            }
            .padding(16)
            .frame(width: 390)
            .background(Color.themeTyler)
            .environment(\.colorScheme, .light)

            // InputTextView wraps UITextField, which SwiftUI ImageRenderer cannot render.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            let controller = UIHostingController(rootView: content)
            window.rootViewController = controller
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
            window.isHidden = false
            defer { window.isHidden = true }
            controller.view.frame = window.bounds
            controller.view.layoutIfNeeded()
            let png = UIGraphicsImageRenderer(bounds: controller.view.bounds).pngData { _ in
                controller.view.drawHierarchy(in: controller.view.bounds, afterScreenUpdates: true)
            }
            if #available(iOS 26.0, *) {
                Attachment.record(png, named: "bitcoin-\(type.rawValue).png")
            }
        }
    }
}

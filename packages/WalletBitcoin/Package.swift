// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WalletBitcoin",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(name: "WalletBitcoin", targets: ["WalletBitcoin"]),
    ],
    dependencies: [
        .package(path: "../WalletCore"),
        // pinned to the versions the workspace already resolves (Wallet.xcworkspace Package.resolved); Checkpoints is
        // BitcoinCore's own dependency, declared only to pin the block checkpoints a new wallet starts from
        .package(url: "https://github.com/horizontalsystems/BitcoinCashKit.Swift", exact: "4.1.0"),
        .package(url: "https://github.com/horizontalsystems/BitcoinCore.Swift", exact: "4.1.0"),
        .package(url: "https://github.com/horizontalsystems/BitcoinKit.Swift", exact: "4.1.0"),
        .package(url: "https://github.com/horizontalsystems/Checkpoints", exact: "1.0.34"),
        .package(url: "https://github.com/horizontalsystems/DashKit.Swift", exact: "4.1.0"),
        .package(url: "https://github.com/horizontalsystems/ECashKit.Swift.git", exact: "4.1.0"),
        .package(url: "https://github.com/horizontalsystems/FeeRateKit.Swift", exact: "2.1.1"),
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "6.29.3"),
        .package(url: "https://github.com/horizontalsystems/HdWalletKit.Swift", exact: "1.4.0"),
        .package(url: "https://github.com/horizontalsystems/Hodler.Swift", exact: "3.0.0"),
        .package(url: "https://github.com/horizontalsystems/HsCryptoKit.Swift", exact: "1.4.0"),
        .package(url: "https://github.com/horizontalsystems/HsExtensions.Swift.git", exact: "1.0.6"),
        .package(url: "https://github.com/horizontalsystems/HsToolKit.Swift.git", exact: "2.0.7"),
        .package(url: "https://github.com/horizontalsystems/LitecoinKit.Swift", exact: "4.1.0"),
        .package(url: "https://github.com/horizontalsystems/MarketKit.Swift", exact: "3.6.24"),
        .package(url: "https://github.com/ReactiveX/RxSwift.git", from: "5.1.3"),
    ],
    targets: [
        .target(
            name: "WalletBitcoin",
            dependencies: [
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "BitcoinCashKit", package: "BitcoinCashKit.Swift"),
                .product(name: "BitcoinCore", package: "BitcoinCore.Swift"),
                .product(name: "BitcoinKit", package: "BitcoinKit.Swift"),
                .product(name: "Checkpoints", package: "Checkpoints"),
                .product(name: "DashKit", package: "DashKit.Swift"),
                .product(name: "ECashKit", package: "ECashKit.Swift"),
                .product(name: "FeeRateKit", package: "FeeRateKit.Swift"),
                .product(name: "HdWalletKit", package: "HdWalletKit.Swift"),
                .product(name: "Hodler", package: "Hodler.Swift"),
                .product(name: "HsExtensions", package: "HsExtensions.Swift"),
                .product(name: "HsToolKit", package: "HsToolKit.Swift"),
                .product(name: "LitecoinKit", package: "LitecoinKit.Swift"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "RxSwift", package: "RxSwift"),
            ],
            resources: [
                .process("Resources/Localizable.xcstrings"),
            ]
        ),
        .testTarget(
            name: "WalletBitcoinTests",
            dependencies: [
                "WalletBitcoin",
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "BitcoinCashKit", package: "BitcoinCashKit.Swift"),
                .product(name: "BitcoinCore", package: "BitcoinCore.Swift"),
                .product(name: "BitcoinKit", package: "BitcoinKit.Swift"),
                .product(name: "DashKit", package: "DashKit.Swift"),
                .product(name: "ECashKit", package: "ECashKit.Swift"),
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "HdWalletKit", package: "HdWalletKit.Swift"),
                .product(name: "Hodler", package: "Hodler.Swift"),
                .product(name: "HsCryptoKit", package: "HsCryptoKit.Swift"),
                .product(name: "HsToolKit", package: "HsToolKit.Swift"),
                .product(name: "LitecoinKit", package: "LitecoinKit.Swift"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
            ]
        ),
    ]
)

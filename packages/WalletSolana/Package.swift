// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WalletSolana",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(name: "WalletSolana", targets: ["WalletSolana"]),
    ],
    dependencies: [
        .package(path: "../WalletCore"),
        // pinned to the versions the workspace already resolves (Wallet.xcworkspace Package.resolved)
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "6.29.3"),
        .package(url: "https://github.com/horizontalsystems/HsCryptoKit.Swift", exact: "1.4.0"),
        .package(url: "https://github.com/horizontalsystems/HsToolKit.Swift.git", exact: "2.0.7"),
        .package(url: "https://github.com/horizontalsystems/MarketKit.Swift", exact: "3.6.24"),
        .package(url: "https://github.com/reown-com/reown-swift", exact: "2.0.0"),
        .package(url: "https://github.com/ReactiveX/RxSwift.git", from: "5.1.3"),
        .package(url: "https://github.com/horizontalsystems/solana-kit-ios.git", exact: "1.2.0"),
    ],
    targets: [
        .target(
            name: "WalletSolana",
            dependencies: [
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "HsCryptoKit", package: "HsCryptoKit.Swift"),
                .product(name: "HsToolKit", package: "HsToolKit.Swift"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "ReownWalletKit", package: "reown-swift"),
                .product(name: "RxSwift", package: "RxSwift"),
                .product(name: "SolanaKit", package: "solana-kit-ios"),
            ],
            resources: [
                .process("Resources/Localizable.xcstrings"),
            ]
        ),
        .testTarget(
            name: "WalletSolanaTests",
            dependencies: [
                "WalletSolana",
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "HsCryptoKit", package: "HsCryptoKit.Swift"),
                .product(name: "HsToolKit", package: "HsToolKit.Swift"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "SolanaKit", package: "solana-kit-ios"),
            ]
        ),
    ]
)

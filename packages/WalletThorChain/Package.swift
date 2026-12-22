// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WalletThorChain",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(name: "WalletThorChain", targets: ["WalletThorChain"]),
    ],
    dependencies: [
        .package(path: "../WalletCore"),
        // pinned to the versions the workspace already resolves (Wallet.xcworkspace Package.resolved)
        .package(url: "https://github.com/attaswift/BigInt.git", exact: "5.3.0"),
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "6.29.3"),
        .package(url: "https://github.com/horizontalsystems/HdWalletKit.Swift", exact: "1.3.2"),
        .package(url: "https://github.com/horizontalsystems/HsCryptoKit.Swift", exact: "1.3.2"),
        .package(url: "https://github.com/horizontalsystems/MarketKit.Swift", exact: "3.6.23"),
        .package(url: "https://github.com/ReactiveX/RxSwift.git", from: "5.1.3"),
        .package(url: "https://github.com/horizontalsystems/ThorChainKit.Swift", revision: "fb85e7a139e37d1bf4f0322a905d1cdbfeaa627f"),
    ],
    targets: [
        .target(
            name: "WalletThorChain",
            dependencies: [
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "BigInt", package: "BigInt"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "RxRelay", package: "RxSwift"),
                .product(name: "RxSwift", package: "RxSwift"),
                .product(name: "ThorChainKit", package: "ThorChainKit.Swift"),
            ]
        ),
        .testTarget(
            name: "WalletThorChainTests",
            dependencies: [
                "WalletThorChain",
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "BigInt", package: "BigInt"),
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "HdWalletKit", package: "HdWalletKit.Swift"),
                .product(name: "HsCryptoKit", package: "HsCryptoKit.Swift"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "ThorChainKit", package: "ThorChainKit.Swift"),
            ]
        ),
    ]
)

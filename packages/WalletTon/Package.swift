// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WalletTon",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
        .macCatalyst(.v17),
    ],
    products: [
        .library(name: "WalletTon", targets: ["WalletTon"]),
    ],
    dependencies: [
        .package(path: "../WalletCore"),
        // pinned to the versions the workspace already resolves (Wallet.xcworkspace Package.resolved); TonSwift,
        // TweetNacl, EventSource, StreamURLSessionTransport and HsExtensions are TonKit's own dependencies, declared
        // because the sources import them
        .package(url: "https://github.com/attaswift/BigInt.git", exact: "5.3.0"),
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "6.29.3"),
        .package(url: "https://github.com/horizontalsystems/HdWalletKit.Swift", exact: "1.3.2"),
        .package(url: "https://github.com/horizontalsystems/HsExtensions.Swift.git", exact: "1.0.6"),
        .package(url: "https://github.com/horizontalsystems/HsToolKit.Swift.git", exact: "2.0.7"),
        .package(url: "https://github.com/onevcat/Kingfisher.git", from: "8.6.2"),
        .package(url: "https://github.com/horizontalsystems/MarketKit.Swift", exact: "3.6.23"),
        .package(url: "https://github.com/ReactiveX/RxSwift.git", from: "5.1.3"),
        .package(url: "https://github.com/tonkeeper/ton-api-swift.git", exact: "0.5.0"),
        .package(url: "https://github.com/tonkeeper/ton-swift.git", exact: "1.0.36"),
        .package(url: "https://github.com/horizontalsystems/TonConnectAPI", exact: "1.0.0"),
        .package(url: "https://github.com/horizontalsystems/TonKit.Swift", exact: "1.2.1"),
        .package(url: "https://github.com/bitmark-inc/tweetnacl-swiftwrap", exact: "1.1.0"),
    ],
    targets: [
        .target(
            name: "WalletTon",
            dependencies: [
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "BigInt", package: "BigInt"),
                .product(name: "EventSource", package: "ton-api-swift"),
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "HdWalletKit", package: "HdWalletKit.Swift"),
                .product(name: "HsExtensions", package: "HsExtensions.Swift"),
                .product(name: "HsToolKit", package: "HsToolKit.Swift"),
                .product(name: "Kingfisher", package: "Kingfisher"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "RxSwift", package: "RxSwift"),
                .product(name: "StreamURLSessionTransport", package: "ton-api-swift"),
                .product(name: "TonConnectAPI", package: "TonConnectAPI"),
                .product(name: "TonKit", package: "TonKit.Swift"),
                .product(name: "TonSwift", package: "ton-swift"),
                .product(name: "TweetNacl", package: "tweetnacl-swiftwrap"),
            ],
            resources: [
                .process("Resources/Localizable.xcstrings"),
            ]
        ),
        .testTarget(
            name: "WalletTonTests",
            dependencies: [
                "WalletTon",
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "TonKit", package: "TonKit.Swift"),
                .product(name: "TonSwift", package: "ton-swift"),
            ]
        ),
    ]
)

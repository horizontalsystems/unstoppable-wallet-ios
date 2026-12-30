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
        // GRDB, HdWalletKit and HsCryptoKit are for the test target; Alamofire is HsToolKit's own dependency, declared because the sources import it
        .package(url: "https://github.com/Alamofire/Alamofire.git", exact: "5.11.1"),
        .package(url: "https://github.com/attaswift/BigInt.git", exact: "5.3.0"),
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "6.29.3"),
        .package(url: "https://github.com/horizontalsystems/HdWalletKit.Swift", exact: "1.4.0"),
        .package(url: "https://github.com/horizontalsystems/HsCryptoKit.Swift", exact: "1.4.0"),
        .package(url: "https://github.com/horizontalsystems/HsToolKit.Swift.git", exact: "2.0.7"),
        .package(url: "https://github.com/horizontalsystems/MarketKit.Swift", exact: "3.6.24"),
        .package(url: "https://github.com/ReactiveX/RxSwift.git", from: "5.1.3"),
        .package(url: "https://github.com/horizontalsystems/ThorChainKit.Swift", exact: "1.4.1"),
    ],
    targets: [
        .target(
            name: "WalletThorChain",
            dependencies: [
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "Alamofire", package: "Alamofire"),
                .product(name: "BigInt", package: "BigInt"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "RxRelay", package: "RxSwift"),
                .product(name: "RxSwift", package: "RxSwift"),
                .product(name: "ThorChainKit", package: "ThorChainKit.Swift"),
            ],
            resources: [.process("Resources/Localizable.xcstrings")]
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
                .product(name: "HsToolKit", package: "HsToolKit.Swift"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "ThorChainKit", package: "ThorChainKit.Swift"),
            ]
        ),
    ]
)

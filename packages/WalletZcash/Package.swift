// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WalletZcash",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(name: "WalletZcash", targets: ["WalletZcash"]),
    ],
    dependencies: [
        .package(path: "../WalletCore"),
        // pinned to the versions the workspace already resolves (Wallet.xcworkspace Package.resolved); Alamofire is
        // HsToolKit's own dependency, declared because the sources import it
        .package(url: "https://github.com/Alamofire/Alamofire.git", exact: "5.11.1"),
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "6.29.3"),
        .package(url: "https://github.com/horizontalsystems/HsCryptoKit.Swift", exact: "1.3.2"),
        .package(url: "https://github.com/horizontalsystems/HsExtensions.Swift.git", exact: "1.0.6"),
        .package(url: "https://github.com/horizontalsystems/HsToolKit.Swift.git", exact: "2.0.7"),
        .package(url: "https://github.com/horizontalsystems/MarketKit.Swift", exact: "3.6.24"),
        .package(url: "https://github.com/ReactiveX/RxSwift.git", from: "5.1.3"),
        .package(url: "https://github.com/jedisct1/swift-sodium", exact: "0.9.1"),
        // HS release: ZODL 9.0.0 with the static ping and birthday helpers and the transparent-funds report of a proposal.
        .package(url: "https://github.com/horizontalsystems/zodl-swift-wallet-sdk", exact: "9.0.0-hs.1"),
    ],
    targets: [
        .target(
            name: "WalletZcash",
            dependencies: [
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "Alamofire", package: "Alamofire"),
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "Clibsodium", package: "swift-sodium"),
                .product(name: "HsCryptoKit", package: "HsCryptoKit.Swift"),
                .product(name: "HsExtensions", package: "HsExtensions.Swift"),
                .product(name: "HsToolKit", package: "HsToolKit.Swift"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "RxSwift", package: "RxSwift"),
                .product(name: "ZODLSwiftWalletSDK", package: "zodl-swift-wallet-sdk"),
            ],
            resources: [
                .process("Resources/Localizable.xcstrings"),
            ]
        ),
        .testTarget(
            name: "WalletZcashTests",
            dependencies: [
                "WalletZcash",
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "HsToolKit", package: "HsToolKit.Swift"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "RxSwift", package: "RxSwift"),
                .product(name: "ZODLSwiftWalletSDK", package: "zodl-swift-wallet-sdk"),
            ]
        ),
    ]
)

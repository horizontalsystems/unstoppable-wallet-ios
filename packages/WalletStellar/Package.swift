// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WalletStellar",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
        .macCatalyst(.v17),
    ],
    products: [
        .library(name: "WalletStellar", targets: ["WalletStellar"]),
    ],
    dependencies: [
        .package(path: "../WalletCore"),
        // pinned to the versions the workspace already resolves (Wallet.xcworkspace Package.resolved)
        .package(url: "https://github.com/horizontalsystems/HdWalletKit.Swift", exact: "1.3.2"),
        .package(url: "https://github.com/horizontalsystems/MarketKit.Swift", exact: "3.6.23"),
        .package(url: "https://github.com/reown-com/reown-swift", exact: "2.0.0"),
        .package(url: "https://github.com/ReactiveX/RxSwift.git", from: "5.1.3"),
        .package(url: "https://github.com/Soneso/stellar-ios-mac-sdk.git", exact: "3.4.2"),
        .package(url: "https://github.com/horizontalsystems/StellarKit.Swift", exact: "1.2.1"),
    ],
    targets: [
        .target(
            name: "WalletStellar",
            dependencies: [
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "ReownWalletKit", package: "reown-swift"),
                .product(name: "RxSwift", package: "RxSwift"),
                .product(name: "stellarsdk", package: "stellar-ios-mac-sdk"),
                .product(name: "StellarKit", package: "StellarKit.Swift"),
            ],
            resources: [
                .process("Resources/Localizable.xcstrings"),
            ]
        ),
        .testTarget(
            name: "WalletStellarTests",
            dependencies: [
                "WalletStellar",
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "HdWalletKit", package: "HdWalletKit.Swift"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "stellarsdk", package: "stellar-ios-mac-sdk"),
                .product(name: "StellarKit", package: "StellarKit.Swift"),
            ]
        ),
    ]
)

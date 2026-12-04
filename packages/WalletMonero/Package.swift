// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WalletMonero",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(name: "WalletMonero", targets: ["WalletMonero"]),
    ],
    dependencies: [
        .package(path: "../WalletCore"),
        // pinned to the versions the workspace already resolves (Wallet.xcworkspace Package.resolved); MoneroKit and
        // WalletZano's ZanoKit are two products of one package, MoneroKit.Swift
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "6.29.3"),
        .package(url: "https://github.com/horizontalsystems/HsToolKit.Swift.git", exact: "2.0.7"),
        .package(url: "https://github.com/horizontalsystems/MarketKit.Swift", exact: "3.6.23"),
        .package(url: "https://github.com/horizontalsystems/MoneroKit.Swift", exact: "0.2.13"),
        .package(url: "https://github.com/ReactiveX/RxSwift.git", from: "5.1.3"),
    ],
    targets: [
        .target(
            name: "WalletMonero",
            dependencies: [
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "HsToolKit", package: "HsToolKit.Swift"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "MoneroKit", package: "MoneroKit.Swift"),
                .product(name: "RxRelay", package: "RxSwift"),
                .product(name: "RxSwift", package: "RxSwift"),
            ],
            resources: [
                .process("Resources/Localizable.xcstrings"),
            ]
        ),
        .testTarget(
            name: "WalletMoneroTests",
            dependencies: [
                "WalletMonero",
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "MoneroKit", package: "MoneroKit.Swift"),
            ]
        ),
    ]
)

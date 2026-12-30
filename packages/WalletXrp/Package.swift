// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WalletXrp",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(name: "WalletXrp", targets: ["WalletXrp"]),
    ],
    dependencies: [
        .package(path: "../WalletCore"),
        // pinned to the versions the workspace already resolves (Wallet.xcworkspace Package.resolved); GRDB and HsToolKit are for the test target
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "6.29.3"),
        .package(url: "https://github.com/horizontalsystems/HsToolKit.Swift.git", exact: "2.0.7"),
        .package(url: "https://github.com/horizontalsystems/MarketKit.Swift", exact: "3.6.24"),
        .package(url: "https://github.com/ReactiveX/RxSwift.git", from: "5.1.3"),
        .package(url: "https://github.com/horizontalsystems/XrpKit.Swift", exact: "1.1.0"),
    ],
    targets: [
        .target(
            name: "WalletXrp",
            dependencies: [
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "RxSwift", package: "RxSwift"),
                .product(name: "XrpKit", package: "XrpKit.Swift"),
            ],
            resources: [
                .process("Resources/Localizable.xcstrings"),
            ]
        ),
        .testTarget(
            name: "WalletXrpTests",
            dependencies: [
                "WalletXrp",
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "HsToolKit", package: "HsToolKit.Swift"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "XrpKit", package: "XrpKit.Swift"),
            ]
        ),
    ]
)

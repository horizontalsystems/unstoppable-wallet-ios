// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WalletNear",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(name: "WalletNear", targets: ["WalletNear"]),
    ],
    dependencies: [
        .package(path: "../WalletCore"),
        // pinned to the versions the workspace already resolves (Wallet.xcworkspace Package.resolved); GRDB and HsToolKit are for the test target
        .package(url: "https://github.com/attaswift/BigInt.git", exact: "5.3.0"),
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "6.29.3"),
        .package(url: "https://github.com/horizontalsystems/HsToolKit.Swift.git", exact: "2.0.7"),
        .package(url: "https://github.com/horizontalsystems/MarketKit.Swift", exact: "3.6.24"),
        .package(url: "https://github.com/horizontalsystems/NearKit.Swift.git", exact: "1.2.0"),
        .package(url: "https://github.com/ReactiveX/RxSwift.git", from: "5.1.3"),
    ],
    targets: [
        .target(
            name: "WalletNear",
            dependencies: [
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "BigInt", package: "BigInt"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "NearKit", package: "NearKit.Swift"),
                .product(name: "RxSwift", package: "RxSwift"),
            ],
            resources: [
                .process("Resources/Localizable.xcstrings"),
            ]
        ),
        .testTarget(
            name: "WalletNearTests",
            dependencies: [
                "WalletNear",
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "BigInt", package: "BigInt"),
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "HsToolKit", package: "HsToolKit.Swift"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "NearKit", package: "NearKit.Swift"),
                .product(name: "RxSwift", package: "RxSwift"),
            ]
        ),
    ]
)

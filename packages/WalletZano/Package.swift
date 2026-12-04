// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WalletZano",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(name: "WalletZano", targets: ["WalletZano"]),
    ],
    dependencies: [
        .package(path: "../WalletCore"),
        // pinned to the versions the workspace already resolves (Wallet.xcworkspace Package.resolved); ZanoKit is a
        // product of MoneroKit.Swift, and Alamofire is HsToolKit's own dependency, declared because the sources import it
        .package(url: "https://github.com/Alamofire/Alamofire.git", exact: "5.11.1"),
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "6.29.3"),
        .package(url: "https://github.com/horizontalsystems/HsToolKit.Swift.git", exact: "2.0.7"),
        .package(url: "https://github.com/onevcat/Kingfisher.git", from: "8.6.2"),
        .package(url: "https://github.com/horizontalsystems/MarketKit.Swift", exact: "3.6.23"),
        .package(url: "https://github.com/horizontalsystems/MoneroKit.Swift", exact: "0.2.13"),
        .package(url: "https://github.com/ReactiveX/RxSwift.git", from: "5.1.3"),
    ],
    targets: [
        .target(
            name: "WalletZano",
            dependencies: [
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "Alamofire", package: "Alamofire"),
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "HsToolKit", package: "HsToolKit.Swift"),
                .product(name: "Kingfisher", package: "Kingfisher"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "RxRelay", package: "RxSwift"),
                .product(name: "RxSwift", package: "RxSwift"),
                .product(name: "ZanoKit", package: "MoneroKit.Swift"),
            ],
            resources: [
                .process("Resources/Localizable.xcstrings"),
            ]
        ),
        .testTarget(
            name: "WalletZanoTests",
            dependencies: [
                "WalletZano",
                .product(name: "WalletCore", package: "WalletCore"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
            ]
        ),
    ]
)

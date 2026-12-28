// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WalletCore",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(name: "WalletCore", targets: ["WalletCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/horizontalsystems/Chart.Swift", exact: "3.0.2"),
        .package(url: "https://github.com/krzyzanowskim/CryptoSwift", from: "1.9.0"),
        .package(url: "https://github.com/johnxnguyen/Down", from: "0.11.0"),
        .package(url: "https://github.com/horizontalsystems/Eip20Kit.Swift", exact: "3.0.0"),
        .package(url: "https://github.com/horizontalsystems/EvmKit.Swift", exact: "3.0.2"),
        .package(url: "https://github.com/horizontalsystems/HCaptcha-ios-sdk.git", exact: "1.0.0"),
        .package(url: "https://github.com/horizontalsystems/HdWalletKit.Swift", exact: "1.3.2"),
        .package(url: "https://github.com/horizontalsystems/HsCryptoKit.Swift", exact: "1.3.2"),
        .package(url: "https://github.com/horizontalsystems/HsToolKit.Swift.git", exact: "2.0.7"),
        .package(url: "https://github.com/kishikawakatsumi/KeychainAccess.git", from: "4.0.0"),
        .package(url: "https://github.com/onevcat/Kingfisher.git", from: "8.6.2"),
        .package(url: "https://github.com/horizontalsystems/MarketKit.Swift", exact: "3.6.24"),
        .package(url: "https://github.com/tristanhimmelman/ObjectMapper", exact: "4.2.0"),
        .package(url: "https://github.com/horizontalsystems/OneInchKit.Swift", exact: "4.0.0"),
        .package(url: "https://github.com/reown-com/reown-swift", exact: "2.0.0"),
        .package(url: "https://github.com/ReactiveX/RxSwift.git", from: "5.1.3"),
        .package(url: "https://github.com/SnapKit/SnapKit.git", from: "5.7.1"),
        .package(url: "https://github.com/daltoniam/Starscream", from: "3.1.2"),
        .package(url: "https://github.com/greymass/swift-scrypt.git", exact: "1.0.2"),
        .package(url: "https://github.com/horizontalsystems/TronKit.Swift.git", exact: "1.10.0"),
        .package(url: "https://github.com/horizontalsystems/UIExtensions.Swift", exact: "1.0.2"),
        .package(url: "https://github.com/horizontalsystems/UniswapKit.Swift", exact: "4.0.0"),
    ],
    targets: [
        .target(
            name: "WalletCore",
            dependencies: [
                .product(name: "Chart", package: "Chart.Swift"),
                .product(name: "CryptoSwift", package: "CryptoSwift"),
                .product(name: "Down", package: "Down"),
                .product(name: "Eip20Kit", package: "Eip20Kit.Swift"),
                .product(name: "EvmKit", package: "EvmKit.Swift"),
                .product(name: "HCaptcha", package: "HCaptcha-ios-sdk"),
                .product(name: "HdWalletKit", package: "HdWalletKit.Swift"),
                .product(name: "HsCryptoKit", package: "HsCryptoKit.Swift"),
                .product(name: "HsToolKit", package: "HsToolKit.Swift"),
                .product(name: "KeychainAccess", package: "KeychainAccess"),
                .product(name: "Kingfisher", package: "Kingfisher"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "ObjectMapper", package: "ObjectMapper"),
                .product(name: "OneInchKit", package: "OneInchKit.Swift"),
                .product(name: "ReownWalletKit", package: "reown-swift"),
                .product(name: "RxSwift", package: "RxSwift"),
                .product(name: "RxCocoa", package: "RxSwift"),
                .product(name: "RxRelay", package: "RxSwift"),
                .product(name: "Scrypt", package: "swift-scrypt"),
                .product(name: "SnapKit", package: "SnapKit"),
                .product(name: "Starscream", package: "Starscream"),
                .product(name: "TronKit", package: "TronKit.Swift"),
                .product(name: "UIExtensions", package: "UIExtensions.Swift"),
                .product(name: "UniswapKit", package: "UniswapKit.Swift"),
            ],
            resources: [
                .process("Resources/Localizable.xcstrings"),
            ]
        ),
    ]
)

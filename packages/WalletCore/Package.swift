// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WalletCore",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
        .macCatalyst(.v17),
    ],
    products: [
        .library(name: "WalletCore", targets: ["WalletCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/horizontalsystems/BitcoinCashKit.Swift", exact: "3.0.1"),
        .package(url: "https://github.com/horizontalsystems/BitcoinCore.Swift", exact: "3.2.0"),
        .package(url: "https://github.com/horizontalsystems/BitcoinKit.Swift", exact: "3.0.1"),
        .package(url: "https://github.com/horizontalsystems/Chart.Swift", exact: "3.0.2"),
        .package(url: "https://github.com/horizontalsystems/Checkpoints", exact: "1.0.33"),
        .package(url: "https://github.com/krzyzanowskim/CryptoSwift", from: "1.9.0"),
        .package(url: "https://github.com/horizontalsystems/DashKit.Swift", exact: "3.1.0"),
        .package(url: "https://github.com/johnxnguyen/Down", from: "0.11.0"),
        .package(url: "https://github.com/horizontalsystems/ECashKit.Swift.git", exact: "3.0.3"),
        .package(url: "https://github.com/horizontalsystems/Eip20Kit.Swift", exact: "2.1.2"),
        .package(url: "https://github.com/horizontalsystems/EvmKit.Swift", exact: "2.9.0"),
        .package(url: "https://github.com/horizontalsystems/FeeRateKit.Swift", exact: "2.1.1"),
        .package(url: "https://github.com/horizontalsystems/HCaptcha-ios-sdk.git", exact: "1.0.0"),
        .package(url: "https://github.com/horizontalsystems/HdWalletKit.Swift", exact: "1.3.2"),
        .package(url: "https://github.com/horizontalsystems/Hodler.Swift", exact: "2.0.3"),
        .package(url: "https://github.com/horizontalsystems/HsCryptoKit.Swift", exact: "1.3.2"),
        .package(url: "https://github.com/horizontalsystems/HsToolKit.Swift.git", exact: "2.0.7"),
        .package(url: "https://github.com/kishikawakatsumi/KeychainAccess.git", from: "4.0.0"),
        .package(url: "https://github.com/onevcat/Kingfisher.git", from: "8.6.2"),
        .package(url: "https://github.com/horizontalsystems/LitecoinKit.Swift", exact: "3.0.2"),
        .package(url: "https://github.com/horizontalsystems/MarketKit.Swift", exact: "3.6.23"),
        .package(url: "https://github.com/horizontalsystems/MoneroKit.Swift", exact: "0.2.13"),
        .package(url: "https://github.com/tristanhimmelman/ObjectMapper", exact: "4.2.0"),
        .package(url: "https://github.com/horizontalsystems/OneInchKit.Swift", exact: "3.1.0"),
        .package(url: "https://github.com/reown-com/reown-swift", exact: "2.0.0"),
        .package(url: "https://github.com/ReactiveX/RxSwift.git", from: "5.1.3"),
        .package(url: "https://github.com/SnapKit/SnapKit.git", from: "5.7.1"),
        .package(url: "https://github.com/daltoniam/Starscream", from: "3.1.2"),
        .package(url: "https://github.com/horizontalsystems/ThorChainKit.Swift", exact: "1.2.2"),
        .package(url: "https://github.com/horizontalsystems/TronKit.Swift.git", exact: "1.7.0"),
        .package(url: "https://github.com/horizontalsystems/UIExtensions.Swift", exact: "1.0.2"),
        .package(url: "https://github.com/horizontalsystems/UniswapKit.Swift", exact: "3.3.0"),
        // Upstream zodl 7.0.0 + HS static birthday estimation and lightwalletd ping APIs;
        // binary FFI from the upstream 7.0.0 release
        .package(url: "https://github.com/horizontalsystems/zodl-swift-wallet-sdk", exact: "7.0.0-hs.2"),
    ],
    targets: [
        .target(
            name: "WalletCore",
            dependencies: [
                .product(name: "BitcoinCashKit", package: "BitcoinCashKit.Swift"),
                .product(name: "BitcoinCore", package: "BitcoinCore.Swift"),
                .product(name: "BitcoinKit", package: "BitcoinKit.Swift"),
                .product(name: "Chart", package: "Chart.Swift"),
                .product(name: "Checkpoints", package: "Checkpoints"),
                .product(name: "CryptoSwift", package: "CryptoSwift"),
                .product(name: "DashKit", package: "DashKit.Swift", condition: .when(platforms: [.iOS])), // no Mac Catalyst build of this library
                .product(name: "Down", package: "Down"),
                .product(name: "ECashKit", package: "ECashKit.Swift"),
                .product(name: "Eip20Kit", package: "Eip20Kit.Swift"),
                .product(name: "EvmKit", package: "EvmKit.Swift"),
                .product(name: "FeeRateKit", package: "FeeRateKit.Swift"),
                .product(name: "HCaptcha", package: "HCaptcha-ios-sdk"),
                .product(name: "HdWalletKit", package: "HdWalletKit.Swift"),
                .product(name: "Hodler", package: "Hodler.Swift"),
                .product(name: "HsCryptoKit", package: "HsCryptoKit.Swift"),
                .product(name: "HsToolKit", package: "HsToolKit.Swift"),
                .product(name: "KeychainAccess", package: "KeychainAccess"),
                .product(name: "Kingfisher", package: "Kingfisher"),
                .product(name: "LitecoinKit", package: "LitecoinKit.Swift"),
                .product(name: "MarketKit", package: "MarketKit.Swift"),
                .product(name: "MoneroKit", package: "MoneroKit.Swift", condition: .when(platforms: [.iOS])), // no Mac Catalyst build of this library
                .product(name: "ObjectMapper", package: "ObjectMapper"),
                .product(name: "OneInchKit", package: "OneInchKit.Swift"),
                .product(name: "ReownWalletKit", package: "reown-swift"),
                .product(name: "RxSwift", package: "RxSwift"),
                .product(name: "RxCocoa", package: "RxSwift"),
                .product(name: "RxRelay", package: "RxSwift"),
                .product(name: "SnapKit", package: "SnapKit"),
                .product(name: "Starscream", package: "Starscream"),
                .product(name: "ThorChainKit", package: "ThorChainKit.Swift"),
                .product(name: "TronKit", package: "TronKit.Swift"),
                .product(name: "UIExtensions", package: "UIExtensions.Swift"),
                .product(name: "UniswapKit", package: "UniswapKit.Swift"),
                .product(name: "ZODLSwiftWalletSDK", package: "zodl-swift-wallet-sdk", condition: .when(platforms: [.iOS])), // no Mac Catalyst build of this library
            ],
            resources: [
                .process("Resources/Localizable.xcstrings"),
            ]
        ),
    ]
)

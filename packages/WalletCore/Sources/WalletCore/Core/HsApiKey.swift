import Alamofire

enum HsApiKey {
    static let headerName = "X-API-Key"

    static var headers: [String: String] {
        AppConfig.hsProviderApiKey.map { [headerName: $0] } ?? [:]
    }

    static var httpHeaders: HTTPHeaders? {
        AppConfig.hsProviderApiKey.map { HTTPHeaders([HTTPHeader(name: headerName, value: $0)]) }
    }
}

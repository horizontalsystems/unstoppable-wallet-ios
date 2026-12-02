import XrpKit

extension XrpKit.NoEndpointAvailable: ConvertibleError {
    public var convertedError: Error {
        underlying?.isNoConnection == true ? AppError.noConnection : self
    }
}

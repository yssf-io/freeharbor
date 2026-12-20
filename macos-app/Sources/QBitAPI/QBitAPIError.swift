import Foundation

public enum QBitAPIError: Error, Equatable {
    case invalidBaseURL
    case invalidResponse
    case requestEncodingFailed
    case authenticationFailed
    case httpStatus(Int, String)

    public var errorDescription: String? {
        switch self {
        case .invalidBaseURL:
            "The server URL must use HTTP or HTTPS and include a host."
        case .invalidResponse:
            "The server returned an invalid response."
        case .requestEncodingFailed:
            "The request could not be encoded."
        case .authenticationFailed:
            "qBittorrent rejected the WebAPI credentials."
        case let .httpStatus(status, message):
            message.isEmpty ? "The server returned HTTP \(status)." : "HTTP \(status): \(message)"
        }
    }
}

extension QBitAPIError: LocalizedError {}

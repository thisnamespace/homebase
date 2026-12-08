import Foundation
import HomebaseCore
#if canImport(FoundationModels)
import FoundationModels
#endif

enum OnDeviceBrain {
    /// Apple's on-device model needs a device with Apple Intelligence switched on.
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        return SystemLanguageModel.default.isAvailable
        #else
        return false
        #endif
    }

    static var unavailableReason: String {
        "This device can't run Apple's on-device model. It needs Apple Intelligence switched on in Settings. You can choose another brain, or keep using Homebase without one."
    }

    static func respond(system: String, user: String) async throws -> String {
        #if canImport(FoundationModels)
        let session = LanguageModelSession(instructions: system)
        let response = try await session.respond(to: user)
        return response.content
        #else
        throw BrainError.unreadableResponse(unavailableReason)
        #endif
    }
}

/// Every network request in the app goes through here, and here only.
enum GuardedHTTP {
    struct Result {
        let data: Data
        let host: String
        let bytesSent: Int
    }

    static func send(_ request: URLRequest, networkGuard: NetworkGuard) async throws -> Result {
        guard let url = request.url, let host = url.host else { throw NetworkGuardError.noHost }
        try networkGuard.check(url)
        // Ephemeral: no cookies, cache or credentials written to disk.
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let message = String(data: data.prefix(300), encoding: .utf8) ?? ""
            throw BrainError.provider(status: http.statusCode, message: message)
        }
        return Result(data: data, host: host, bytesSent: request.httpBody?.count ?? 0)
    }
}

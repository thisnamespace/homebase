import Foundation
import InglenookCore
#if canImport(FoundationModels)
import FoundationModels
#endif

enum OnDeviceBrain {
    /// Apple's on-device model needs iOS 26 on an iPhone 15 Pro or newer, with Apple Intelligence
    /// switched on. Inglenook runs from iOS 18, so every use is checked at run time.
    static var isAvailable: Bool { status == .ready }

    /// Apple's availability value, mapped onto Inglenook's own so the wording is tested in InglenookCore.
    static var status: OnDeviceStatus {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .ready
            case .unavailable(.deviceNotEligible):
                return .deviceNotEligible
            case .unavailable(.appleIntelligenceNotEnabled):
                return .switchedOff
            case .unavailable(.modelNotReady):
                return .notReady
            default:
                return .unknown
            }
        }
        #endif
        return .deviceNotEligible
    }

    static var unavailableReason: String { status.message }

    /// How many events, reminders and facts go into one question. The window differs by phone:
    /// on iOS 27 an iPhone 17 Pro reports about twice the window of an iPhone 16, so ask the model.
    static var contextItemLimit: Int {
        #if canImport(FoundationModels)
        if #available(iOS 26.4, macOS 26.4, *) {
            return OnDeviceBudget.itemLimit(contextSize: SystemLanguageModel.default.contextSize)
        }
        #endif
        return OnDeviceBudget.itemLimit(contextSize: nil)
    }

    static func respond(system: String, user: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            let session = LanguageModelSession(instructions: system)
            let response = try await session.respond(to: user)
            return response.content
        }
        #endif
        throw BrainError.unreadableResponse(unavailableReason)
    }

    /// An answer in `BrainReply`'s shape through guided generation, so it can't be malformed.
    static func reply(system: String, user: String) async throws -> BrainReply {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            let session = LanguageModelSession(instructions: system)
            return try await session.respond(to: user, generating: GuidedReply.self, options: GuidedReply.options)
                .content.brainReply
        }
        #endif
        throw BrainError.unreadableResponse(unavailableReason)
    }
}

/// Apple's larger model on Private Cloud Compute (iOS 27). Apple's framework makes the connection,
/// as iOS does for iCloud, so nothing here calls URLSession and the network guard allows no new host.
/// It needs Apple's managed entitlement on the developer account; without it Apple refuses, and the
/// family sees PrivateCloudStatus.unknown.
enum PrivateCloudBrain {
    static var isAvailable: Bool { status == .ready }

    static var status: PrivateCloudStatus {
        #if canImport(FoundationModels)
        if #available(iOS 27.0, macOS 27.0, *) {
            let model = PrivateCloudComputeLanguageModel()
            switch model.availability {
            case .available:
                return model.quotaUsage.isLimitReached ? .dailyLimitReached : .ready
            case .unavailable(let reason):
                switch reason {
                case .deviceNotEligible: return .deviceNotEligible
                case .systemNotReady: return .notReady
                default: return .unknown
                }
            }
        }
        #endif
        return .needsNewerSystem
    }

    static var unavailableReason: String {
        #if canImport(FoundationModels)
        if #available(iOS 27.0, macOS 27.0, *), status == .dailyLimitReached {
            return PrivateCloudStatus.dailyLimitMessage(resetsAt: PrivateCloudComputeLanguageModel().quotaUsage.resetDate, now: Date())
        }
        #endif
        return status.message
    }

    /// How many events, reminders and facts go into one question, from the window Apple reports.
    /// Apple asks the service for the window, so this waits, and falls back to the safe size if it can't tell.
    static func contextItemLimit() async -> Int {
        #if canImport(FoundationModels)
        if #available(iOS 27.0, macOS 27.0, *) {
            let size = try? await PrivateCloudComputeLanguageModel().contextSize
            return OnDeviceBudget.itemLimit(contextSize: size)
        }
        #endif
        return OnDeviceBudget.itemLimit(contextSize: nil)
    }

    static func respond(system: String, user: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 27.0, macOS 27.0, *) {
            return try await withSession(system: system) { session in try await session.respond(to: user).content }
        }
        #endif
        throw BrainError.unreadableResponse(PrivateCloudStatus.needsNewerSystem.message)
    }

    /// An answer in `BrainReply`'s shape through guided generation, so it can't be malformed.
    static func reply(system: String, user: String) async throws -> BrainReply {
        #if canImport(FoundationModels)
        if #available(iOS 27.0, macOS 27.0, *) {
            return try await withSession(system: system) { session in
                try await session.respond(to: user, generating: GuidedReply.self, options: GuidedReply.options)
                    .content.brainReply
            }
        }
        #endif
        throw BrainError.unreadableResponse(PrivateCloudStatus.needsNewerSystem.message)
    }

    #if canImport(FoundationModels)
    /// Runs one request on Private Cloud Compute, turning Apple's errors into words for the family.
    @available(iOS 27.0, macOS 27.0, *)
    private static func withSession<T>(system: String, _ body: (LanguageModelSession) async throws -> T) async throws -> T {
        let model = PrivateCloudComputeLanguageModel()
        let session = LanguageModelSession(model: model, instructions: system)
        do {
            return try await body(session)
        } catch let error as PrivateCloudComputeLanguageModel.Error {
            let status: PrivateCloudStatus
            switch error {
            case .quotaLimitReached:
                throw BrainError.unreadableResponse(
                    PrivateCloudStatus.dailyLimitMessage(resetsAt: model.quotaUsage.resetDate, now: Date()))
            case .networkFailure: status = .networkFailure
            case .serviceUnavailable: status = .serviceUnavailable
            default: status = .unknown
            }
            throw BrainError.unreadableResponse(status.message)
        }
    }
    #endif
}

/// Refuses every HTTP redirect, so a request only ever reaches the host `NetworkGuard` checked.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        nil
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
        // The guard checked this host only, so a redirect is never followed: it would send the
        // body, and a key in a header, to a host nobody switched on. The 3xx reply comes back
        // as it is and is reported below like any other failure.
        let (data, response) = try await session.data(for: request, delegate: NoRedirects())
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let message = String(data: data.prefix(300), encoding: .utf8) ?? ""
            throw BrainError.provider(status: http.statusCode, message: message)
        }
        return Result(data: data, host: host, bytesSent: request.httpBody?.count ?? 0)
    }
}

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum BrainKind: String, Codable, Sendable, CaseIterable {
    case onDevice
    /// Apple's larger model on Private Cloud Compute (iOS 27). Apple's framework makes the
    /// connection, so Inglenook opens none and declares no host, but it counts as leaving the device.
    case privateCloud
    case claude
    case openAI
    case gemini
    case ollama

    public var name: String {
        switch self {
        case .onDevice: "On this device (Apple)"
        case .privateCloud: "Apple Private Cloud Compute"
        case .claude: "Claude (Anthropic)"
        case .openAI: "ChatGPT (OpenAI)"
        case .gemini: "Gemini (Google)"
        case .ollama: "Ollama on your network"
        }
    }

    /// True for every brain except Apple's on-device model.
    public var leavesDevice: Bool { self != .onDevice }

    /// True for Apple's two models, which the app reaches through Apple's framework, not HTTP.
    /// They take one prompt per question, so earlier turns are written into it.
    public var runsOnAppleModels: Bool { self == .onDevice || self == .privateCloud }

    /// What the Sent log names as the destination when the brain has no host of its own.
    public static let privateCloudDestination = "Apple Private Cloud Compute"

    /// True for a brain on the user's own account: Claude, ChatGPT or Gemini with their key.
    /// These may see a source up to `ownKeyMaxCloudVisibility`, because the user chose that account.
    public var usesYourKey: Bool { needsAPIKey }

    public var needsAPIKey: Bool {
        switch self {
        case .claude, .openAI, .gemini: true
        case .onDevice, .privateCloud, .ollama: false
        }
    }

    /// A starting model the user can change in Settings. Checked against each provider's docs on 7 Dec 2026.
    public var defaultModel: String {
        switch self {
        case .onDevice, .privateCloud: "system"
        case .claude: "claude-sonnet-5-5"
        case .openAI: "gpt-6.2-sol"
        case .gemini: "gemini-flash-latest"
        case .ollama: "llama3.3"
        }
    }
}

public struct BrainSettings: Codable, Sendable, Hashable {
    public var kind: BrainKind
    public var model: String
    /// Only for Ollama, for example "192.168.1.20:11434".
    public var ollamaHost: String

    public init(kind: BrainKind = .onDevice, model: String? = nil, ollamaHost: String = "") {
        self.kind = kind
        self.model = model ?? kind.defaultModel
        self.ollamaHost = ollamaHost
    }

    public static let onDevice = BrainSettings()

    /// The hosts this brain may reach. Empty for Apple's two models: iOS makes the Private Cloud
    /// Compute connection itself, as it does for iCloud, so the network guard allows nothing new.
    public var hosts: [String] {
        switch kind {
        case .onDevice, .privateCloud: []
        case .claude: ["api.anthropic.com"]
        case .openAI: ["api.openai.com"]
        case .gemini: ["generativelanguage.googleapis.com"]
        case .ollama: HostName.host(of: ollamaHost).map { [$0] } ?? []
        }
    }
}

public enum BrainError: Error, Equatable, Sendable {
    case missingAPIKey
    case badHost
    case onDeviceHasNoRequest
    case privateCloudHasNoRequest
    case unreadableResponse(String)
    case provider(status: Int, message: String)
}

/// Builds the HTTP request for a cloud brain. Pure, so tests can check exactly what would be sent.
public enum BrainRequest {
    /// - Parameter history: earlier turns of the conversation, oldest first. Only the latest
    ///   question carries the context block, read fresh.
    public static func make(settings: BrainSettings, apiKey: String?, system: String, user: String,
                            history: [ConversationTurn] = []) throws -> URLRequest {
        let earlier: [[String: String]] = history.map { ["role": $0.role.rawValue, "content": $0.promptText] }
        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if settings.kind.needsAPIKey && key.isEmpty { throw BrainError.missingAPIKey }

        var request: URLRequest
        let body: [String: Any]

        switch settings.kind {
        case .onDevice:
            throw BrainError.onDeviceHasNoRequest

        case .privateCloud:
            throw BrainError.privateCloudHasNoRequest

        case .claude:
            request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            body = [
                "model": settings.model,
                "max_tokens": 2048,
                "system": system,
                "messages": earlier + [["role": "user", "content": user]]
            ]

        case .openAI:
            request = URLRequest(url: URL(string: "https://api.openai.com/v1/chat/completions")!)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            body = [
                "model": settings.model,
                "store": false,
                "messages": [["role": "system", "content": system]] + earlier + [["role": "user", "content": user]]
            ]

        case .gemini:
            let model = settings.model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? settings.model
            request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")!)
            request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            body = [
                // Google stores generateContent requests by default on new paid projects; this opts out.
                "store": false,
                "systemInstruction": ["parts": [["text": system]]],
                // Gemini calls Inglenook's side "model".
                "contents": history.map { ["role": $0.role == .user ? "user" : "model", "parts": [["text": $0.promptText]]] }
                    + [["role": "user", "parts": [["text": user]]]]
            ]

        case .ollama:
            guard let host = HostName.host(of: settings.ollamaHost),
                  let url = URL(string: "\(HostName.scheme(of: settings.ollamaHost))://\(HostName.hostAndPort(of: settings.ollamaHost) ?? host)/api/chat") else {
                throw BrainError.badHost
            }
            request = URLRequest(url: url)
            body = [
                "model": settings.model,
                "stream": false,
                "messages": [["role": "system", "content": system]] + earlier + [["role": "user", "content": user]]
            ]
        }

        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        request.timeoutInterval = 60
        return request
    }

    /// Pulls the reply text out of each provider's response.
    public static func text(from data: Data, kind: BrainKind) throws -> String {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BrainError.unreadableResponse("not JSON")
        }
        let text: String?
        switch kind {
        case .onDevice, .privateCloud:
            text = nil
        case .claude:
            let blocks = json["content"] as? [[String: Any]]
            text = blocks?.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined()
        case .openAI:
            let choices = json["choices"] as? [[String: Any]]
            let message = choices?.first?["message"] as? [String: Any]
            text = message?["content"] as? String
        case .gemini:
            let candidates = json["candidates"] as? [[String: Any]]
            let content = candidates?.first?["content"] as? [String: Any]
            let parts = content?["parts"] as? [[String: Any]]
            text = parts?.compactMap { $0["text"] as? String }.joined()
        case .ollama:
            let message = json["message"] as? [String: Any]
            text = message?["content"] as? String
        }
        guard let text, !text.isEmpty else { throw BrainError.unreadableResponse("no text in reply") }
        return text
    }
}

/// Small helpers for user-typed hosts such as "192.168.1.20:11434" or "http://homeassistant.local:8123".
public enum HostName {
    /// "https" when the user typed it, otherwise "http", which iOS allows on the home network only.
    public static func scheme(of input: String) -> String {
        input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("https://") ? "https" : "http"
    }

    public static func hostAndPort(of input: String) -> String? {
        var value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return nil }
        if !value.contains("://") { value = "http://" + value }
        guard let components = URLComponents(string: value), let host = components.host, !host.isEmpty else { return nil }
        if let port = components.port { return "\(host):\(port)" }
        return host
    }

    public static func host(of input: String) -> String? {
        var value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return nil }
        if !value.contains("://") { value = "http://" + value }
        guard let host = URLComponents(string: value)?.host, !host.isEmpty else { return nil }
        return host.lowercased()
    }
}

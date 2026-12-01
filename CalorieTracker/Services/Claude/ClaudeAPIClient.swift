import Foundation

/// Per-request settings resolved from the SwiftData `AppSettings` row.
struct ClaudeRequestConfig: Sendable {
    let apiKey: String
    let model: String
    let effort: AIEffort
    var maxTokens: Int = 16_000
}

enum ClaudeContent: Sendable, Equatable {
    case text(String)
    case jpegImage(Data)
}

enum ClaudeError: LocalizedError, Equatable {
    case missingAPIKey
    case invalidAPIKey
    case permissionDenied(String)
    case rateLimited
    case overloaded
    case badRequest(String)
    case server(status: Int, message: String)
    case refusal(category: String?, explanation: String?)
    case truncated
    case emptyResponse
    case malformedJSON(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            "Add your Anthropic API key in Settings to use AI features."
        case .invalidAPIKey:
            "Your Anthropic API key was rejected. Check it in Settings."
        case .permissionDenied(let message):
            "Permission denied: \(message)"
        case .rateLimited:
            "Claude is rate-limiting requests. Try again in a moment."
        case .overloaded:
            "Claude is temporarily overloaded. Try again shortly."
        case .badRequest(let message):
            "Request rejected: \(message)"
        case .server(let status, let message):
            "Claude server error (\(status)): \(message)"
        case .refusal(_, let explanation):
            explanation.map { "Claude declined this request: \($0)" } ?? "Claude declined this request."
        case .truncated:
            "Claude's response was cut off. Try a shorter description."
        case .emptyResponse:
            "Claude returned an empty response."
        case .malformedJSON(let detail):
            "Couldn't read Claude's response (\(detail))."
        case .network(let message):
            "Network error: \(message)"
        }
    }

    var isRetryable: Bool {
        switch self {
        case .rateLimited, .overloaded: true
        case .server(let status, _): status >= 500
        default: false
        }
    }
}

/// Thin raw-HTTP client for the Anthropic Messages API (no official Swift SDK exists).
final class ClaudeAPIClient: Sendable {
    static let apiVersion = "2026-10-21"
    private static let messagesURL = URL(string: "https://api.anthropic.com/v1/messages")!
    private static let modelsURL = URL(string: "https://api.anthropic.com/v1/models?limit=100")!
    /// Models that accept the server-side refusal `fallbacks` parameter.
    private static let fallbackModels: Set<String> = [
        "claude-fable-5-2", "claude-fable-5-1", "claude-opus-5-5", "claude-opus-5", "claude-sonnet-5-5",
    ]

    private let session: URLSession
    private let maxRetries: Int

    init(session: URLSession = ClaudeAPIClient.makeSession(), maxRetries: Int = 2) {
        self.session = session
        self.maxRetries = maxRetries
    }

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 120
        configuration.timeoutIntervalForResource = 300
        return URLSession(configuration: configuration)
    }

    // MARK: Structured output

    /// Sends one Messages request constrained to `schema` and decodes the JSON text block into `Output`.
    func structuredResponse<Output: Decodable & Sendable>(
        system: String,
        content: [ClaudeContent],
        schema: JSONValue,
        config: ClaudeRequestConfig,
        as type: Output.Type = Output.self
    ) async throws -> Output {
        let body = try Self.makeRequestBody(system: system, content: content, schema: schema, config: config)
        let data = try await sendWithRetry(body: body, config: config)
        let text = try Self.extractText(from: data)
        return try Self.decodeJSON(text, as: Output.self)
    }

    static func makeRequestBody(
        system: String,
        content: [ClaudeContent],
        schema: JSONValue,
        config: ClaudeRequestConfig
    ) throws -> Data {
        let request = MessagesRequest(
            model: config.model,
            maxTokens: config.maxTokens,
            system: system,
            messages: [.init(role: "user", content: content.map(ContentBlock.init))],
            outputConfig: .init(effort: config.effort.rawValue, format: .init(type: "json_schema", schema: schema)),
            fallbacks: fallbackModels.contains(config.model) ? "default" : nil
        )
        return try JSONEncoder().encode(request)
    }

    static func extractText(from data: Data) throws -> String {
        let response: MessagesResponse
        do {
            response = try JSONDecoder().decode(MessagesResponse.self, from: data)
        } catch {
            throw ClaudeError.malformedJSON("unexpected response envelope")
        }
        if response.stopReason == "refusal" {
            throw ClaudeError.refusal(category: response.stopDetails?.category, explanation: response.stopDetails?.explanation)
        }
        if response.stopReason == "max_tokens" {
            throw ClaudeError.truncated
        }
        let text = response.content
            .filter { $0.type == "text" }
            .compactMap(\.text)
            .joined()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ClaudeError.emptyResponse
        }
        return text
    }

    static func decodeJSON<Output: Decodable>(_ text: String, as type: Output.Type) throws -> Output {
        do {
            return try JSONDecoder().decode(Output.self, from: Data(text.utf8))
        } catch let DecodingError.keyNotFound(key, _) {
            throw ClaudeError.malformedJSON("missing \(key.stringValue)")
        } catch let DecodingError.typeMismatch(_, context) {
            throw ClaudeError.malformedJSON("wrong type at \(context.codingPath.map(\.stringValue).joined(separator: "."))")
        } catch {
            throw ClaudeError.malformedJSON("invalid JSON")
        }
    }

    // MARK: Models list (used to validate the key — free, no tokens)

    struct ModelInfo: Decodable, Identifiable, Hashable, Sendable {
        let id: String
        let displayName: String

        enum CodingKeys: String, CodingKey {
            case id
            case displayName = "display_name"
        }
    }

    func listModels(apiKey: String) async throws -> [ModelInfo] {
        guard !apiKey.isEmpty else { throw ClaudeError.missingAPIKey }
        var request = URLRequest(url: Self.modelsURL)
        request.httpMethod = "GET"
        applyHeaders(to: &request, apiKey: apiKey, beta: nil)
        let data = try await perform(request)
        struct Page: Decodable { let data: [ModelInfo] }
        do {
            return try JSONDecoder().decode(Page.self, from: data).data
        } catch {
            throw ClaudeError.malformedJSON("model list")
        }
    }

    // MARK: Transport

    private func sendWithRetry(body: Data, config: ClaudeRequestConfig) async throws -> Data {
        guard !config.apiKey.isEmpty else { throw ClaudeError.missingAPIKey }

        var request = URLRequest(url: Self.messagesURL)
        request.httpMethod = "POST"
        request.httpBody = body
        let beta = Self.fallbackModels.contains(config.model) ? "server-side-fallback-2026-07-01" : nil
        applyHeaders(to: &request, apiKey: config.apiKey, beta: beta)

        var attempt = 0
        while true {
            do {
                return try await perform(request)
            } catch let error as ClaudeError where error.isRetryable && attempt < maxRetries {
                attempt += 1
                let delay = UInt64(pow(2.0, Double(attempt))) * 1_000_000_000
                try await Task.sleep(nanoseconds: delay)
            }
        }
    }

    private func applyHeaders(to request: inout URLRequest, apiKey: String, beta: String?) {
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        if let beta {
            request.setValue(beta, forHTTPHeaderField: "anthropic-beta")
        }
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw ClaudeError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw ClaudeError.network("No HTTP response")
        }
        try Self.validate(status: http.statusCode, data: data)
        return data
    }

    static func validate(status: Int, data: Data) throws {
        guard !(200..<300).contains(status) else { return }
        let message = (try? JSONDecoder().decode(APIErrorEnvelope.self, from: data))?.error.message ?? "Unknown error"
        switch status {
        case 400, 404, 413, 422: throw ClaudeError.badRequest(message)
        case 401: throw ClaudeError.invalidAPIKey
        case 403: throw ClaudeError.permissionDenied(message)
        case 429: throw ClaudeError.rateLimited
        case 529: throw ClaudeError.overloaded
        default: throw ClaudeError.server(status: status, message: message)
        }
    }
}

// MARK: - Wire types

private struct MessagesRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: [ContentBlock]
    }

    struct OutputConfig: Encodable {
        struct Format: Encodable {
            let type: String
            let schema: JSONValue
        }

        let effort: String
        let format: Format
    }

    let model: String
    let maxTokens: Int
    let system: String
    let messages: [Message]
    let outputConfig: OutputConfig
    let fallbacks: String?

    enum CodingKeys: String, CodingKey {
        case model, system, messages, fallbacks
        case maxTokens = "max_tokens"
        case outputConfig = "output_config"
    }
}

private enum ContentBlock: Encodable {
    case text(String)
    case image(mediaType: String, base64: String)

    init(_ content: ClaudeContent) {
        switch content {
        case .text(let text): self = .text(text)
        case .jpegImage(let data): self = .image(mediaType: "image/jpeg", base64: data.base64EncodedString())
        }
    }

    private enum CodingKeys: String, CodingKey { case type, text, source }
    private enum SourceKeys: String, CodingKey { case type, mediaType = "media_type", data }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .text(let text):
            try container.encode("text", forKey: .type)
            try container.encode(text, forKey: .text)
        case .image(let mediaType, let base64):
            try container.encode("image", forKey: .type)
            var source = container.nestedContainer(keyedBy: SourceKeys.self, forKey: .source)
            try source.encode("base64", forKey: .type)
            try source.encode(mediaType, forKey: .mediaType)
            try source.encode(base64, forKey: .data)
        }
    }
}

private struct MessagesResponse: Decodable {
    struct Block: Decodable {
        let type: String
        let text: String?
    }

    struct StopDetails: Decodable {
        let category: String?
        let explanation: String?
    }

    let content: [Block]
    let stopReason: String?
    let stopDetails: StopDetails?

    enum CodingKeys: String, CodingKey {
        case content
        case stopReason = "stop_reason"
        case stopDetails = "stop_details"
    }
}

private struct APIErrorEnvelope: Decodable {
    struct Detail: Decodable {
        let type: String
        let message: String
    }

    let error: Detail
}

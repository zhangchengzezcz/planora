import Foundation
import Observation
#if os(macOS) || os(iOS)
import Security
#if canImport(FoundationModels)
import FoundationModels
#endif
#endif

nonisolated enum AILocalized {
    static func text(_ english: String, _ chinese: String) -> String {
        PlanoraLocalization.preferredLocale.language.languageCode?.identifier == "zh" ? chinese : english
    }
}

// MARK: - Active Backend & External API Models

nonisolated enum AIExternalAPIPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case deepSeek
    case openAI
    case gemini
    case qwen
    case kimi
    case zhipu
    case ollama
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .deepSeek: "DeepSeek"
        case .openAI: "OpenAI (GPT)"
        case .gemini: "Google Gemini"
        case .qwen: "通义千问 (Qwen)"
        case .kimi: "Kimi (Moonshot)"
        case .zhipu: "智谱 GLM (Z.AI)"
        case .ollama: "Ollama (本机)"
        case .custom: "OpenAI 兼容 API"
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .deepSeek: "https://api.deepseek.com/v1"
        case .openAI: "https://api.openai.com/v1"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai"
        case .qwen: "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .kimi: "https://api.moonshot.cn/v1"
        case .zhipu: "https://open.bigmodel.cn/api/paas/v4"
        case .ollama: "http://127.0.0.1:11434/v1"
        case .custom: "https://api.openai.com/v1"
        }
    }

    var defaultModel: String {
        switch self {
        case .deepSeek: "deepseek-flash"
        case .openAI: "gpt-6.2-sol"
        case .gemini: "gemini-3.8-flash"
        case .qwen: "qwen3.6-plus"
        case .kimi: "kimi-k3"
        case .zhipu: "glm-5"
        case .ollama: "qwen3.5:9b"
        case .custom: "gpt-6.2-sol"
        }
    }

    var suggestedModels: [String] {
        switch self {
        case .deepSeek: ["deepseek-flash", "deepseek-v4-pro"]
        case .openAI: ["gpt-6.2-sol", "gpt-6.2-astra", "gpt-6.1-terra", "gpt-6-luna", "gpt-5.6-sol"]
        case .gemini: ["gemini-3.8-flash", "gemini-4-argon", "gemini-4-carbon", "gemini-4-hydrogen"]
        case .qwen: ["qwen3.6-plus", "qwen4-max", "qwen3.8-max", "qwen3.8-flash", "qwen-plus", "qwen-max"]
        case .kimi: ["kimi-k3", "kimi-k2.5", "kimi-k2-thinking"]
        case .zhipu: ["glm-5", "glm-5.4", "glm-4.7", "glm-4.7-flash", "glm-4.5-air"]
        case .ollama: ["qwen3.5:9b", "qwen3:8b", "minicpm5:1b", "gemma3:4b", "llama3.3"]
        case .custom: []
        }
    }

    var providerKind: AIProviderKind {
        switch self {
        case .deepSeek: .deepSeek
        case .openAI: .openAI
        case .gemini: .gemini
        case .qwen: .qwen
        case .kimi: .kimi
        case .zhipu: .zai
        case .ollama, .custom: .custom
        }
    }

    var requiresAPIKey: Bool { self != .ollama }

    func modelTitle(_ id: String) -> String {
        switch id {
        case "deepseek-flash": "DeepSeek V4.1 Flash"
        case "deepseek-v4-pro": "DeepSeek V4 Pro"
        case "deepseek-chat": "DeepSeek Chat (Legacy)"
        case "deepseek-reasoner": "DeepSeek Reasoner (Legacy)"
        case "gpt-6.2-sol": "GPT-6.2 Sol"
        case "gpt-6.2-astra": "GPT-6.2 Astra"
        case "gpt-6.1-terra": "GPT-6.1 Terra"
        case "gpt-6-luna": "GPT-6 Luna"
        case "gpt-5.6-sol": "GPT-5.6 Sol"
        case "gemini-3.8-flash": "Gemini 3.8 Flash"
        case "gemini-4-argon": "Gemini 4 Argon"
        case "gemini-4-carbon": "Gemini 4 Carbon"
        case "gemini-4-hydrogen": "Gemini 4 Hydrogen"
        default: id
        }
    }
}

nonisolated enum AIExternalThinking: String, Codable, CaseIterable, Identifiable, Sendable {
    case off, low, high, max
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: AILocalized.text("Off", "关闭")
        case .low: AILocalized.text("Low", "低")
        case .high: AILocalized.text("High", "高")
        case .max: AILocalized.text("Maximum", "最高")
        }
    }
}

nonisolated struct AIExternalAPIProfile: Codable, Identifiable, Equatable, Hashable, Sendable {
    var id = UUID()
    var preset: AIExternalAPIPreset
    var name: String
    var baseURL: String
    var modelName: String
    var usesProxy: Bool = true
    var thinking: AIExternalThinking? = nil
    var contextWindow: Int? = nil

    var isOfficialDeepSeek: Bool {
        preset == .deepSeek && OpenAICompatibleClient.endpointURL(baseURL: baseURL)?.host?.lowercased() == "api.deepseek.com"
    }

    var supportsThinking: Bool {
        switch preset {
        case .deepSeek, .gemini, .qwen, .kimi, .zhipu:
            return true
        case .openAI:
            let id = requestModelID.lowercased()
            return id.hasPrefix("o1") || id.hasPrefix("o3") || id.hasPrefix("o4")
                || id.hasPrefix("gpt-5") || id.hasPrefix("gpt-6")
        case .ollama:
            let id = requestModelID.lowercased()
            return id.contains("qwen3") || id.contains("minicpm5") || id.contains("r1") || id.contains("think")
        case .custom:
            return true
        }
    }

    var requestModelID: String {
        let trimmed = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? preset.defaultModel : trimmed
    }

    var effectiveThinking: AIExternalThinking {
        if let thinking { return thinking }
        let lower = requestModelID.lowercased()
        return (lower.contains("reasoner") || lower.contains("r1") || lower.hasPrefix("o3") || lower.hasPrefix("o4")) ? .high : .off
    }

    var knownContextWindow: Int {
        if let contextWindow { return min(1_048_576, max(2_048, contextWindow)) }
        let lower = requestModelID.lowercased()
        if lower == "deepseek-flash" || lower.hasPrefix("deepseek-v4") { return 1_048_576 }
        if isOfficialDeepSeek { return 128_000 }
        if lower.hasPrefix("gpt-6") || lower.hasPrefix("gpt-5.6") || lower.hasPrefix("gpt-4.1") { return 1_048_576 }
        if lower.hasPrefix("gpt-5") { return 400_000 }
        if lower.hasPrefix("o3") || lower.hasPrefix("o4") { return 200_000 }
        if lower.hasPrefix("gpt-4o") { return 128_000 }
        if lower.hasPrefix("gemini-") || preset == .gemini { return 1_048_576 }
        if lower.hasPrefix("qwen4") || lower.hasPrefix("qwen3") || lower == "qwen-plus" || lower == "qwen-max" || lower == "qwen-flash" {
            return 1_000_000
        }
        if lower.hasPrefix("qwq") { return 131_072 }
        if lower.hasPrefix("kimi-k3") { return 1_000_000 }
        if lower.hasPrefix("kimi-k2") { return 262_144 }
        if lower == "moonshot-v1-32k" { return 32_768 }
        if lower == "moonshot-v1-8k" { return 8_192 }
        if lower.hasPrefix("glm-5") || lower.hasPrefix("glm-4.7") { return 200_000 }
        if lower.hasPrefix("glm-4") { return 128_000 }
        if preset == .ollama {
            if lower.contains("minicpm5") || lower.contains("qwen3") || lower.contains("llama3.3") {
                return 131_072
            }
            return 32_768
        }
        return 128_000
    }
}

nonisolated enum AIActiveBackend: Codable, Equatable, Hashable, Sendable {
    case localMLX
    case appleSiriLocal
    case appleChinaMainland
    case externalAPI(UUID)
}

nonisolated enum AppleFoundationAvailability: Equatable, Sendable {
    case available
    case appleIntelligenceNotEnabled
    case modelNotReady
    case deviceNotEligible
    case unsupportedOS

    var isAvailable: Bool { self == .available }
}

nonisolated enum AIExternalBackendError: LocalizedError, Sendable {
    case missingAPIKey(String)
    case invalidEndpoint(String)
    case appleUnavailable(String)
    case httpError(Int, String)
    case emptyReply
    case incompleteReply

    var errorDescription: String? {
        switch self {
        case .missingAPIKey(let name):
            "「\(name)」尚未填写 API Key，请在本地模型与 API 设置中补充。"
        case .invalidEndpoint(let url):
            "无效的 API 地址：\(url)"
        case .appleUnavailable(let reason):
            reason
        case .httpError(let code, let detail):
            "模型接口返回错误（HTTP \(code)）：\(detail)"
        case .emptyReply:
            "模型未返回有效文本内容。"
        case .incompleteReply:
            AILocalized.text("The model reached its output limit. Try a narrower request or a lower thinking setting.",
                             "模型达到输出上限。请缩小问题范围，或降低思考档位。")
        }
    }
}

// MARK: - Keychain Storage for User API Keys

nonisolated enum AIAPIKeychain {
    private static let service = "com.zhangchengze.planora.mac.ai-keys"
    static let chinaMainlandAccount = "apple-china-mainland-qwen"

    static func save(key: String, account: String) {
        #if os(macOS) || os(iOS)
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            delete(account: account)
            return
        }
        let data = Data(trimmed.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
        #endif
    }

    static func load(account: String) -> String? {
        #if os(macOS) || os(iOS)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data,
              let value = String(data: data, encoding: .utf8), !value.isEmpty else {
            return nil
        }
        return value
        #else
        return nil
        #endif
    }

    static func delete(account: String) {
        #if os(macOS) || os(iOS)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        #endif
    }
}

// MARK: - OpenAI-Compatible Streaming Client (DeepSeek, GPT, Qwen, Kimi, GLM, Ollama, Custom)

nonisolated enum OpenAICompatibleClient {
    static let domesticDirectHosts: Set<String> = [
        "127.0.0.1", "localhost", "::1",
        "api.deepseek.com",
        "dashscope.aliyuncs.com",
        "api.moonshot.cn",
        "open.bigmodel.cn",
        "ark.cn-beijing.volces.com",
        "api.siliconflow.cn"
    ]

    static func endpointURL(baseURL: String) -> URL? {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var components = URLComponents(string: trimmed) else { return nil }
        guard let scheme = components.scheme?.lowercased(), (scheme == "https" || scheme == "http"),
              let host = components.host, !host.isEmpty else { return nil }
        var cleanPath = components.path
        while cleanPath.hasSuffix("/") { cleanPath.removeLast() }
        if cleanPath.isEmpty {
            cleanPath = "/v1/chat/completions"
        } else if !cleanPath.hasSuffix("/chat/completions") {
            cleanPath += "/chat/completions"
        }
        components.path = cleanPath
        return components.url
    }

    static func shouldRouteThroughProxy(url: URL, profileUsesProxy: Bool) -> Bool {
        guard profileUsesProxy, let host = url.host?.lowercased() else { return false }
        if domesticDirectHosts.contains(host) || host.hasSuffix(".local") {
            return false
        }
        return true
    }

    private static let thinkingTags = ["think", "thought"]

    static func stripReasoningTags(_ raw: String, trimPartialPrefix: Bool = false) -> String {
        var text = raw
        for tag in thinkingTags {
            let pattern = "<\(tag)\\b[^>]*>[\\s\\S]*?</\(tag)>"
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(text.startIndex..., in: text)
                text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
            }
            if let open = text.range(of: "<\(tag)", options: .caseInsensitive) {
                text = String(text[..<open.lowerBound])
            }
        }
        if trimPartialPrefix, let lastLt = text.lastIndex(of: "<") {
            let tail = String(text[lastLt...]).lowercased()
            if thinkingTags.contains(where: { "<\($0)".hasPrefix(tail) || "</\($0)".hasPrefix(tail) }) {
                text = String(text[..<lastLt])
            }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func extractInlineReasoning(_ raw: String) -> String? {
        var best: String?
        for tag in thinkingTags {
            guard let open = raw.range(of: "<\(tag)>", options: .caseInsensitive) else { continue }
            let afterOpen = raw[open.upperBound...]
            let segment: Substring
            if let close = afterOpen.range(of: "</\(tag)>", options: .caseInsensitive) {
                segment = afterOpen[..<close.lowerBound]
            } else {
                segment = afterOpen
            }
            let trimmed = segment.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { best = trimmed; break }
        }
        return best
    }

    private enum SSELineResult {
        case done
        case error(String)
        case choice(content: String?, reasoning: String?, finish: String?)
    }

    static func parseSSEDelta(from line: String) -> String? { parseSSEChoice(from: line)?.content }

    private static func parseSSEChoice(from line: String) -> (content: String?, reasoning: String?, finish: String?)? {
        if case .choice(let content, let reasoning, let finish) = parseSSELine(line) {
            return (content, reasoning, finish)
        }
        return nil
    }

    private static func parseSSELine(_ line: String) -> SSELineResult? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let payload: String
        if trimmed.hasPrefix("data:") {
            payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
        } else if trimmed.hasPrefix("{") {
            payload = trimmed
        } else {
            return nil
        }
        guard !payload.isEmpty else { return nil }
        if payload == "[DONE]" { return .done }
        guard let data = payload.data(using: .utf8) else { return nil }
        struct Chunk: Decodable {
            struct ErrorEnvelope: Decodable { let message: String? }
            struct Choice: Decodable {
                struct Delta: Decodable {
                    let content: String?
                    let reasoning_content: String?
                    let reasoning: String?
                }
                struct Message: Decodable {
                    let content: String?
                    let reasoning_content: String?
                    let reasoning: String?
                }
                let delta: Delta?
                let message: Message?
                let finish_reason: String?
            }
            let error: ErrorEnvelope?
            let choices: [Choice]?
        }
        guard let chunk = try? JSONDecoder().decode(Chunk.self, from: data) else { return nil }
        if let errMsg = chunk.error?.message, !errMsg.isEmpty {
            return .error(String(errMsg.prefix(220)))
        }
        guard let choice = chunk.choices?.first else { return nil }
        let content = choice.delta?.content ?? choice.message?.content
        let reasoning = choice.delta?.reasoning_content ?? choice.delta?.reasoning ?? choice.message?.reasoning_content ?? choice.message?.reasoning
        return .choice(content: content, reasoning: reasoning, finish: choice.finish_reason)
    }

    static func parseNonStreamReply(from data: Data) -> String? { parseNonStreamChoice(from: data)?.content }

    private static func parseNonStreamChoice(from data: Data) -> (content: String?, reasoning: String?, finish: String?)? {
        struct Payload: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable {
                    let content: String?
                    let reasoning_content: String?
                    let reasoning: String?
                }
                let message: Message?
                let finish_reason: String?
            }
            let choices: [Choice]?
        }
        guard let decoded = try? JSONDecoder().decode(Payload.self, from: data) else { return nil }
        guard let choice = decoded.choices?.first else { return nil }
        return (choice.message?.content, choice.message?.reasoning_content ?? choice.message?.reasoning, choice.finish_reason)
    }

    static func parseErrorMessage(from data: Data) -> String {
        struct ErrorEnvelope: Decodable {
            struct Inner: Decodable { let message: String? }
            let error: Inner?
            let message: String?
        }
        if let decoded = try? JSONDecoder().decode(ErrorEnvelope.self, from: data) {
            if let msg = decoded.error?.message, !msg.isEmpty { return String(msg.prefix(220)) }
            if let msg = decoded.message, !msg.isEmpty { return String(msg.prefix(220)) }
        }
        let raw = String(decoding: data.prefix(220), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? "Request failed" : raw
    }

    static func generate(
        request: AIRequest,
        baseURL: String,
        modelName: String,
        apiKey: String?,
        displayName: String,
        providerKind: AIProviderKind,
        preset: AIExternalAPIPreset? = nil,
        usesProxy: Bool,
        thinking: AIExternalThinking = .off,
        defaults: UserDefaults = .standard
    ) async throws -> AIResponse {
        guard let url = endpointURL(baseURL: baseURL) else {
            throw AIExternalBackendError.invalidEndpoint(baseURL)
        }
        let trimmedKey = (apiKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedKey.isEmpty, let host = url.host?.lowercased(),
           host != "127.0.0.1", host != "localhost", host != "::1", host != "[::1]" {
            throw AIExternalBackendError.missingAPIKey(displayName)
        }

        let deepSeek = providerKind == .deepSeek && url.host?.lowercased() == "api.deepseek.com"
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = deepSeek ? 90 : 45
        config.timeoutIntervalForResource = deepSeek ? 180 : 120
        #if os(macOS)
        if shouldRouteThroughProxy(url: url, profileUsesProxy: usesProxy) {
            if let dict = DownloadProxyResolver.resolve(defaults: defaults).dictionary {
                config.connectionProxyDictionary = dict
            }
        }
        #endif
        let session = URLSession(configuration: config)
        var shouldAbortSession = false
        defer {
            if shouldAbortSession {
                session.invalidateAndCancel()
            } else {
                session.finishTasksAndInvalidate()
            }
        }

        let stream = request.onPartial != nil
        let body = requestBody(
            for: request,
            modelName: modelName,
            providerKind: providerKind,
            preset: preset,
            officialDeepSeek: deepSeek,
            thinking: thinking
        )

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !trimmedKey.isEmpty {
            urlRequest.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        }
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body)

        let promptTokenEst = max(1, (request.systemPrompt.utf8.count + request.input.utf8.count
            + request.history.reduce(0) { $0 + $1.text.utf8.count }) / 3)
        let start = CFAbsoluteTimeGetCurrent()
        #if (os(macOS) || os(iOS)) && arch(arm64) && !targetEnvironment(simulator) && canImport(MLXLLM)
        if stream {
            await MainActor.run { MLXLiveTelemetry.shared.beginChatGeneration(promptTokens: promptTokenEst) }
        }
        #endif

        if stream {
            do {
                let (bytes, response) = try await session.bytes(for: urlRequest)
                guard let http = response as? HTTPURLResponse else { throw LocalAIError.invalidResponse }
                if !(200...299).contains(http.statusCode) {
                    var errBytes = Data()
                    for try await b in bytes {
                        errBytes.append(b)
                        if errBytes.count >= 16_384 { break }
                    }
                    throw AIExternalBackendError.httpError(http.statusCode, parseErrorMessage(from: errBytes))
                }

                var accumulated = ""
                var accumulatedReasoning = ""
                var firstTokenTime: CFAbsoluteTime?
                var chunkCount = 0
                var finishReason: String?
                var lastPublishedSize = 0
                var lastPublishedReasoningSize = 0
                var lastPublishedVisibleEmpty = true
                for try await line in bytes.lines {
                    try Task.checkCancellation()
                    guard let event = parseSSELine(line) else { continue }
                    if case .done = event { break }
                    if case .error(let msg) = event {
                        throw AIExternalBackendError.httpError(http.statusCode, msg)
                    }
                    guard case .choice(let contentDelta, let reasonDelta, let finish) = event else { continue }
                    finishReason = finish ?? finishReason

                    if let reasonDelta, !reasonDelta.isEmpty {
                        let now = CFAbsoluteTimeGetCurrent()
                        if firstTokenTime == nil { firstTokenTime = now }
                        accumulatedReasoning += reasonDelta
                        if accumulatedReasoning.utf8.count - lastPublishedReasoningSize >= 32 || lastPublishedReasoningSize == 0 {
                            request.onPartialReasoning?(accumulatedReasoning.trimmingCharacters(in: .whitespacesAndNewlines))
                            lastPublishedReasoningSize = accumulatedReasoning.utf8.count
                        }
                    }

                    guard let delta = contentDelta, !delta.isEmpty else { continue }
                    let now = CFAbsoluteTimeGetCurrent()
                    if firstTokenTime == nil { firstTokenTime = now }
                    accumulated += delta
                    chunkCount += 1
                    if chunkCount == 1 || accumulated.utf8.count - lastPublishedSize >= 48 {
                        let visible = stripReasoningTags(accumulated, trimPartialPrefix: true)
                        if !visible.isEmpty || !lastPublishedVisibleEmpty {
                            request.onPartial?(visible)
                            lastPublishedVisibleEmpty = visible.isEmpty
                        }
                        if accumulatedReasoning.isEmpty, let inlineReason = extractInlineReasoning(accumulated) {
                            request.onPartialReasoning?(inlineReason)
                        }
                        lastPublishedSize = accumulated.utf8.count
                    }
                    #if (os(macOS) || os(iOS)) && arch(arm64) && !targetEnvironment(simulator) && canImport(MLXLLM)
                    if chunkCount == 2 || chunkCount.isMultiple(of: 6) {
                        let estTokens = max(chunkCount, accumulated.utf8.count / 3)
                        let genElapsed = max(0.02, now - (firstTokenTime ?? start))
                        let tps = Double(estTokens) / genElapsed
                        let ttft = max(0, (firstTokenTime ?? now) - start)
                        await MainActor.run {
                            MLXLiveTelemetry.shared.updateStreaming(outputTokens: estTokens, tokensPerSecond: tps, firstTokenSeconds: ttft)
                        }
                    }
                    #endif
                }
                let cleaned = stripReasoningTags(accumulated)
                let finalReasoning = {
                    let explicit = accumulatedReasoning.trimmingCharacters(in: .whitespacesAndNewlines)
                    return explicit.isEmpty ? extractInlineReasoning(accumulated) : explicit
                }()
                #if (os(macOS) || os(iOS)) && arch(arm64) && !targetEnvironment(simulator) && canImport(MLXLLM)
                let end = CFAbsoluteTimeGetCurrent()
                let estOut = max(chunkCount, cleaned.utf8.count / 3)
                let totalTPS = Double(estOut) / max(0.05, end - (firstTokenTime ?? start))
                let diag = AIInferenceDiagnostics(
                    modelID: modelName, modelVersion: "api", loadSeconds: 0,
                    firstTokenSeconds: max(0, (firstTokenTime ?? end) - start),
                    inputTokens: promptTokenEst, outputTokens: estOut,
                    tokensPerSecond: totalTPS, activeMemoryBytes: 0, peakMemoryBytes: 0
                )
                await MainActor.run { MLXLiveTelemetry.shared.finishChatGeneration(diag) }
                #endif
                if finishReason == "length" {
                    return try limitedReply(cleaned, reasoning: finalReasoning, request: request, provider: providerKind, model: modelName)
                }
                guard !cleaned.isEmpty else { throw AIExternalBackendError.emptyReply }
                return AIResponse(text: cleaned, provider: providerKind, modelID: modelName, reasoning: finalReasoning)
            } catch {
                shouldAbortSession = true
                #if (os(macOS) || os(iOS)) && arch(arm64) && !targetEnvironment(simulator) && canImport(MLXLLM)
                await MainActor.run { MLXLiveTelemetry.shared.cancelChatGeneration() }
                #endif
                throw error
            }
        } else {
            do {
                let (data, response) = try await session.data(for: urlRequest)
                guard let http = response as? HTTPURLResponse else { throw LocalAIError.invalidResponse }
                guard (200...299).contains(http.statusCode) else {
                    throw AIExternalBackendError.httpError(http.statusCode, parseErrorMessage(from: data))
                }
                guard let choice = parseNonStreamChoice(from: data) else { throw AIExternalBackendError.emptyReply }
                let rawContent = choice.content ?? ""
                let cleaned = stripReasoningTags(rawContent)
                let explicitReasoning = choice.reasoning?.trimmingCharacters(in: .whitespacesAndNewlines)
                let finalReasoning = (explicitReasoning?.isEmpty == false) ? explicitReasoning : extractInlineReasoning(rawContent)
                if choice.finish == "length" {
                    return try limitedReply(cleaned, reasoning: finalReasoning, request: request, provider: providerKind, model: modelName)
                }
                guard !cleaned.isEmpty else { throw AIExternalBackendError.emptyReply }
                return AIResponse(text: cleaned, provider: providerKind, modelID: modelName, reasoning: finalReasoning)
            } catch {
                shouldAbortSession = true
                throw error
            }
        }
    }

    static func isOpenAIReasoningModel(_ modelName: String) -> Bool {
        let lower = modelName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.hasPrefix("o1") || lower.hasPrefix("o3") || lower.hasPrefix("o4")
            || lower.hasPrefix("gpt-5") || lower.hasPrefix("gpt-6")
    }

    static func requestBody(for request: AIRequest, modelName: String,
                            providerKind: AIProviderKind = .deepSeek,
                            preset: AIExternalAPIPreset? = nil,
                            officialDeepSeek: Bool,
                            thinking: AIExternalThinking) -> [String: Any] {
        let messages = [["role": "system", "content": request.systemPrompt]]
            + request.history.map { ["role": $0.role.rawValue, "content": $0.text] }
            + [["role": "user", "content": request.input]]
        let lowerModel = modelName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isOpenAIReasoning = providerKind == .openAI && isOpenAIReasoningModel(lowerModel)
        let effort = (request.sampling == .conversational && !request.requiresJSONObject) ? thinking : .off
        let reasoningReserve = effort == .max ? 8_192 : (effort == .high ? 4_096 : (effort == .low ? 1_024 : 0))
        var maxTokens = max(16, min(16_384, request.maximumOutputTokens + reasoningReserve))
        if lowerModel == "deepseek-chat" {
            maxTokens = min(8_192, maxTokens)
        } else if lowerModel.contains("-8k") {
            maxTokens = min(4_096, maxTokens)
        }

        var body: [String: Any] = [
            "model": modelName, "messages": messages, "stream": request.onPartial != nil
        ]
        if isOpenAIReasoning {
            body["max_completion_tokens"] = maxTokens
        } else {
            body["max_tokens"] = maxTokens
        }

        if officialDeepSeek {
            body["thinking"] = ["type": effort == .off ? "disabled" : "enabled"]
            if effort != .off { body["reasoning_effort"] = effort.rawValue }
            if request.requiresJSONObject { body["response_format"] = ["type": "json_object"] }
        } else if providerKind == .qwen {
            if effort != .off {
                body["enable_thinking"] = true
                if effort == .low { body["thinking_budget"] = 1_024 }
                else if effort == .high { body["thinking_budget"] = 4_096 }
            } else if !lowerModel.hasPrefix("qwq") {
                body["enable_thinking"] = false
            }
        } else if isOpenAIReasoning || providerKind == .gemini {
            if effort != .off {
                body["reasoning_effort"] = effort == .max ? "high" : effort.rawValue
            }
        } else if preset == .ollama {
            if effort != .off {
                body["think"] = true
            }
        } else if providerKind == .zai || providerKind == .kimi {
            if effort != .off {
                body["thinking"] = ["type": "enabled"]
            }
        }
        if effort == .off && !isOpenAIReasoning {
            body["temperature"] = request.sampling == .greedy ? 0.0 : 0.55
        }
        return body
    }

    private static func limitedReply(_ text: String, reasoning: String? = nil, request: AIRequest, provider: AIProviderKind,
                                     model: String) throws -> AIResponse {
        guard request.sampling == .conversational, !request.requiresJSONObject, !text.isEmpty else {
            throw AIExternalBackendError.incompleteReply
        }
        let note = AILocalized.text("Response cut short by the output limit.", "回复达到输出上限，以下内容不完整。")
        return AIResponse(text: "> " + note + "\n\n" + text, provider: provider, modelID: model, reasoning: reasoning)
    }

    static func testConnection(profile: AIExternalAPIProfile, apiKey: String?) async -> Result<String, Error> {
        let start = CFAbsoluteTimeGetCurrent()
        let lower = profile.requestModelID.lowercased()
        let isReasoning = profile.preset == .openAI && isOpenAIReasoningModel(lower)
            || lower.contains("reasoner") || lower.hasPrefix("qwq") || lower.contains("r1")
        do {
            let req = AIRequest(
                systemPrompt: "Reply with OK only.",
                input: "Ping",
                maximumOutputTokens: isReasoning ? 128 : 24,
                sampling: .greedy
            )
            do {
                _ = try await generate(
                    request: req,
                    baseURL: profile.baseURL,
                    modelName: profile.requestModelID,
                    apiKey: apiKey,
                    displayName: profile.name,
                    providerKind: profile.preset.providerKind,
                    preset: profile.preset,
                    usesProxy: profile.usesProxy,
                    thinking: profile.effectiveThinking
                )
            } catch AIExternalBackendError.incompleteReply where isReasoning {
                // Reasoning models may consume the tiny ping budget in internal thoughts and hit finish_reason="length".
            }
            let ms = Int((CFAbsoluteTimeGetCurrent() - start) * 1_000)
            return .success("\(ms) ms")
        } catch {
            return .failure(error)
        }
    }
}

// MARK: - Apple On-Device Foundation Models

#if os(macOS) || os(iOS)
enum AppleFoundationModelEngine {
    static var displayName: String {
        AILocalized.text("Apple On-Device Model", "Apple 端侧模型")
    }

    static func availability() -> AppleFoundationAvailability {
        #if canImport(FoundationModels)
        switch SystemLanguageModel.default.availability {
        case .available:
            return .available
        case .unavailable(let reason):
            switch reason {
            case .appleIntelligenceNotEnabled: return .appleIntelligenceNotEnabled
            case .modelNotReady: return .modelNotReady
            case .deviceNotEligible: return .deviceNotEligible
            @unknown default: return .deviceNotEligible
            }
        @unknown default:
            return .unsupportedOS
        }
        #else
        return .unsupportedOS
        #endif
    }

    static func supportsCurrentLocale() -> Bool {
        #if canImport(FoundationModels)
        let model = SystemLanguageModel.default
        return model.supportsLocale(PlanoraLocalization.preferredLocale)
        #else
        return false
        #endif
    }

    static func contextWindowTokens() -> Int? {
        #if canImport(FoundationModels)
        return SystemLanguageModel.default.isAvailable ? SystemLanguageModel.default.contextSize : nil
        #else
        return nil
        #endif
    }

    static func availabilityDescription(_ status: AppleFoundationAvailability) -> String {
        let t = AILocalized.text
        switch status {
        case .available:
            let localeNote = supportsCurrentLocale()
                ? ""
                : t(" (current locale may have limited support)", "（当前系统语言支持有限）")
            let ctxNote = contextWindowTokens().map { " · \($0) tok" } ?? ""
            return t("Ready on this device. No key required.", "已在此设备就绪，无需密钥。") + ctxNote + localeNote
        case .appleIntelligenceNotEnabled:
            return t("If available, turn on Apple Intelligence in device settings.",
                     "如果设置中已有「Apple 智能与 Siri」，请开启 Apple 智能。")
        case .modelNotReady:
            return t("The on-device model is not ready. Check its status in Apple Intelligence settings.",
                     "端侧模型尚未就绪，请在「Apple 智能与 Siri」中查看状态。")
        case .deviceNotEligible:
            return t("Apple has not made the on-device model available on this device. Availability depends on hardware, system version and region.",
                     "Apple 尚未在此设备上开放端侧模型。可用性取决于硬件、系统版本和地区。")
        case .unsupportedOS:
            return t("Requires iOS 26 / macOS 26 or later.", "需要 iOS 26 / macOS 26 或更新版本。")
        }
    }

    static func generate(request: AIRequest) async throws -> AIResponse {
        #if canImport(FoundationModels)
        let status = availability()
        guard status == .available else {
            throw AIExternalBackendError.appleUnavailable(availabilityDescription(status))
        }

        let instructionsText = request.systemPrompt

        var entries: [Transcript.Entry] = [
            .instructions(.init(segments: [.text(.init(content: instructionsText))], toolDefinitions: []))
        ]
        for msg in request.history {
            if msg.role == .user {
                entries.append(.prompt(.init(segments: [.text(.init(content: msg.text))])))
            } else {
                entries.append(.response(.init(assetIDs: [], segments: [.text(.init(content: msg.text))])))
            }
        }
        let model = SystemLanguageModel.default
        if #available(iOS 26.4, macOS 26.4, *) {
            let prompt = Transcript.Entry.prompt(.init(segments: [.text(.init(content: request.input))]))
            let reserve = min(2_048, request.maximumOutputTokens) + 96
            while try await model.tokenCount(for: entries + [prompt]) + reserve > model.contextSize {
                guard entries.count > 1 else { throw LocalAIError.contextTooLong }
                entries.remove(at: 1)
                if entries.count > 1, case .response = entries[1] { entries.remove(at: 1) }
            }
        }
        let session = LanguageModelSession(model: model, transcript: Transcript(entries: entries))
        let samplingMode: GenerationOptions.SamplingMode = request.sampling == .greedy
            ? .greedy
            : .random(probabilityThreshold: 0.85)
        let options = GenerationOptions(
            samplingMode: samplingMode,
            temperature: request.sampling == .greedy ? nil : 0.45,
            maximumResponseTokens: max(64, min(2_048, request.maximumOutputTokens))
        )

        let promptTokenEst = max(1, (instructionsText.utf8.count + request.input.utf8.count
            + request.history.reduce(0) { $0 + $1.text.utf8.count }) / 3)
        let start = CFAbsoluteTimeGetCurrent()
        let isStream = request.onPartial != nil
        #if (os(macOS) || os(iOS)) && arch(arm64) && !targetEnvironment(simulator) && canImport(MLXLLM)
        if isStream {
            await MainActor.run { MLXLiveTelemetry.shared.beginChatGeneration(promptTokens: promptTokenEst) }
        }
        #endif

        do {
            if isStream {
                var latest = ""
                var firstTokenTime: CFAbsoluteTime?
                var steps = 0
                let stream = session.streamResponse(to: request.input, options: options)
                for try await snapshot in stream {
                    try Task.checkCancellation()
                    let now = CFAbsoluteTimeGetCurrent()
                    if firstTokenTime == nil, !snapshot.content.isEmpty { firstTokenTime = now }
                    latest = snapshot.content
                    steps += 1
                    request.onPartial?(latest)
                    #if (os(macOS) || os(iOS)) && arch(arm64) && !targetEnvironment(simulator) && canImport(MLXLLM)
                    if steps == 2 || steps.isMultiple(of: 5) {
                        let estTokens = max(steps, latest.utf8.count / 3)
                        let elapsed = max(0.02, now - (firstTokenTime ?? start))
                        let tps = Double(estTokens) / elapsed
                        let ttft = max(0, (firstTokenTime ?? now) - start)
                        await MainActor.run {
                            MLXLiveTelemetry.shared.updateStreaming(outputTokens: estTokens, tokensPerSecond: tps, firstTokenSeconds: ttft)
                        }
                    }
                    #endif
                }
                #if (os(macOS) || os(iOS)) && arch(arm64) && !targetEnvironment(simulator) && canImport(MLXLLM)
                let end = CFAbsoluteTimeGetCurrent()
                let estOut = max(steps, latest.utf8.count / 3)
                let diag = AIInferenceDiagnostics(
                    modelID: "apple-foundation",
                    modelVersion: "system", loadSeconds: 0,
                    firstTokenSeconds: max(0, (firstTokenTime ?? end) - start),
                    inputTokens: promptTokenEst, outputTokens: estOut,
                    tokensPerSecond: Double(estOut) / max(0.05, end - (firstTokenTime ?? start)),
                    activeMemoryBytes: 0, peakMemoryBytes: 0
                )
                await MainActor.run { MLXLiveTelemetry.shared.finishChatGeneration(diag) }
                #endif
                let trimmed = latest.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { throw AIExternalBackendError.emptyReply }
                return AIResponse(text: trimmed, provider: .appleFoundation, modelID: "apple-foundation")
            } else {
                let response = try await session.respond(to: request.input, options: options)
                let trimmed = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { throw AIExternalBackendError.emptyReply }
                return AIResponse(text: trimmed, provider: .appleFoundation, modelID: "apple-foundation")
            }
        } catch {
            #if (os(macOS) || os(iOS)) && arch(arm64) && !targetEnvironment(simulator) && canImport(MLXLLM)
            if isStream {
                await MainActor.run { MLXLiveTelemetry.shared.cancelChatGeneration() }
            }
            #endif
            throw mapFoundationError(error)
        }
        #else
        throw AIExternalBackendError.appleUnavailable(availabilityDescription(.unsupportedOS))
        #endif
    }

    #if canImport(FoundationModels)
    private static func mapFoundationError(_ error: any Error) -> any Error {
        let t = AILocalized.text
        if let genError = error as? LanguageModelSession.GenerationError {
            switch genError {
            case .exceededContextWindowSize:
                return LocalAIError.contextTooLong
            case .guardrailViolation, .refusal:
                return AIExternalBackendError.appleUnavailable(
                    t("Apple Foundation Model declined this prompt due to safety guardrails.",
                      "Apple 本地模型因内容安全策略拒绝了此请求，请换一种表达再试。")
                )
            case .unsupportedLanguageOrLocale:
                return AIExternalBackendError.appleUnavailable(
                    t("Apple Foundation Model does not yet support this language or locale on this device.",
                      "当前设备上的 Apple 本地模型暂不支持此语言或地区。")
                )
            case .rateLimited:
                return AIExternalBackendError.appleUnavailable(
                    t("Apple Foundation Model is temporarily busy. Please try again in a moment.",
                      "Apple 本地模型当前繁忙或超时，请稍后重试。")
                )
            default:
                break
            }
        }
        if #available(iOS 27.0, macOS 27.0, *), let lmError = error as? LanguageModelError {
            switch lmError {
            case .contextSizeExceeded:
                return LocalAIError.contextTooLong
            case .guardrailViolation, .refusal:
                return AIExternalBackendError.appleUnavailable(
                    t("Apple Foundation Model declined this prompt due to safety guardrails.",
                      "Apple 本地模型因内容安全策略拒绝了此请求，请换一种表达再试。")
                )
            case .unsupportedLanguageOrLocale:
                return AIExternalBackendError.appleUnavailable(
                    t("Apple Foundation Model does not yet support this language or locale on this device.",
                      "当前设备上的 Apple 本地模型暂不支持此语言或地区。")
                )
            case .rateLimited, .timeout:
                return AIExternalBackendError.appleUnavailable(
                    t("Apple Foundation Model is temporarily busy. Please try again in a moment.",
                      "Apple 本地模型当前繁忙或超时，请稍后重试。")
                )
            default:
                return lmError
            }
        }
        return error
    }
    #endif
}

// MARK: - Observable Backend Registry

@MainActor @Observable
final class AIBackendStore {
    static let shared = AIBackendStore()

    private static let activeKey = "planora.ai.activeBackend.v1"
    private static let profilesKey = "planora.ai.externalProfiles.v1"
    #if os(iOS)
    private static let defaultBackend: AIActiveBackend = .appleSiriLocal
    #else
    private static let defaultBackend: AIActiveBackend = .localMLX
    #endif

    private let defaults: UserDefaults
    private(set) var activeBackend = AIBackendStore.defaultBackend
    private(set) var profiles: [AIExternalAPIProfile] = []
    private(set) var appleAvailability: AppleFoundationAvailability = .unsupportedOS

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
        refreshAppleAvailability()
    }

    func refreshAppleAvailability() {
        appleAvailability = AppleFoundationModelEngine.availability()
    }

    func select(_ backend: AIActiveBackend) {
        if case .externalAPI(let id) = backend, !profiles.contains(where: { $0.id == id }) {
            activeBackend = Self.defaultBackend
        } else {
            activeBackend = backend == .appleChinaMainland ? .appleSiriLocal : backend
        }
        save()
    }

    func upsert(_ profile: AIExternalAPIProfile, apiKey: String?) {
        if let idx = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[idx] = profile
        } else {
            profiles.append(profile)
        }
        if let apiKey {
            AIAPIKeychain.save(key: apiKey, account: profile.id.uuidString)
        }
        save()
    }

    func delete(_ id: UUID) {
        profiles.removeAll { $0.id == id }
        AIAPIKeychain.delete(account: id.uuidString)
        if activeBackend == .externalAPI(id) {
            activeBackend = Self.defaultBackend
        }
        save()
    }

    /// Switches the model ID inside an existing API profile without requiring a duplicate API entry.
    func updateProfileModel(id: UUID, modelName: String) {
        guard let idx = profiles.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        profiles[idx].modelName = trimmed
        activeBackend = .externalAPI(id)
        save()
    }

    /// Updates thinking / reasoning depth on an existing API profile in-place.
    func updateProfileThinking(id: UUID, thinking: AIExternalThinking) {
        guard let idx = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[idx].thinking = thinking
        activeBackend = .externalAPI(id)
        save()
    }

    func apiKey(for profileID: UUID) -> String? {
        AIAPIKeychain.load(account: profileID.uuidString)
    }

    var activeExternalProfile: AIExternalAPIProfile? {
        guard case .externalAPI(let id) = activeBackend else { return nil }
        return profiles.first { $0.id == id }
    }

    var isUsingCloudAPI: Bool {
        switch activeBackend {
        case .localMLX, .appleSiriLocal, .appleChinaMainland:
            return false
        case .externalAPI(let id):
            if let p = profiles.first(where: { $0.id == id }),
               let host = URL(string: p.baseURL)?.host?.lowercased(),
               host == "127.0.0.1" || host == "localhost" {
                return false
            }
            return true
        }
    }

    var chatBudget: AIChatBudget {
        switch activeBackend {
        case .localMLX:
            #if (os(macOS) || os(iOS)) && arch(arm64) && !targetEnvironment(simulator) && canImport(MLXLLM)
            .mini(window: MLXLiveTelemetry.shared.maxContextTokens)
            #else
            .mini
            #endif
        case .appleSiriLocal, .appleChinaMainland:
            .apple(window: AppleFoundationModelEngine.contextWindowTokens() ?? 4_096)
        case .externalAPI:
            .external(window: activeExternalProfile?.knownContextWindow ?? 128_000)
        }
    }

    func activeTitleParts(installedLocal: InstalledAIModel? = nil) -> (name: String, tag: String, isReady: Bool) {
        let t = AILocalized.text
        let apple = (AppleFoundationModelEngine.displayName,
            appleAvailability.isAvailable ? t("No key required", "无需密钥") : t("Unavailable", "不可用"),
            appleAvailability.isAvailable)
        switch activeBackend {
        case .localMLX:
            guard let manifest = installedLocal?.manifest else {
                return (t("Planora Mini", "Planora Mini"), t("Not Installed", "未安装"), false)
            }
            if let open = manifest.displayName.firstIndex(of: "("),
               let close = manifest.displayName.lastIndex(of: ")"), open < close {
                let base = manifest.displayName[..<open].trimmingCharacters(in: .whitespaces)
                let detail = manifest.displayName[manifest.displayName.index(after: open)..<close].trimmingCharacters(in: .whitespaces)
                return (base, detail, true)
            }
            return (manifest.displayName, manifest.parameterCount, true)
        case .appleSiriLocal, .appleChinaMainland:
            return apple
        case .externalAPI(let id):
            if let profile = profiles.first(where: { $0.id == id }) {
                return (profile.name, profile.preset.modelTitle(profile.requestModelID), true)
            }
            return (t("External API", "外部模型"), t("Not Found", "未配置"), false)
        }
    }

    private func load() {
        if let data = defaults.data(forKey: Self.profilesKey),
           let decoded = try? JSONDecoder().decode([AIExternalAPIProfile].self, from: data) {
            profiles = decoded
        }
        if let data = defaults.data(forKey: Self.activeKey),
           let decoded = try? JSONDecoder().decode(AIActiveBackend.self, from: data) {
            if case .externalAPI(let id) = decoded, !profiles.contains(where: { $0.id == id }) { return }
            activeBackend = decoded == .appleChinaMainland ? .appleSiriLocal : decoded
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(profiles) {
            defaults.set(data, forKey: Self.profilesKey)
        }
        if let data = try? JSONEncoder().encode(activeBackend) {
            defaults.set(data, forKey: Self.activeKey)
        }
    }
}
#endif

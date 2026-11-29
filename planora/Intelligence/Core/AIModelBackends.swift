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
        case .qwen: "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .kimi: "https://api.moonshot.cn/v1"
        case .zhipu: "https://open.bigmodel.cn/api/paas/v4"
        case .ollama: "http://127.0.0.1:11434/v1"
        case .custom: "https://api.openai.com/v1"
        }
    }

    var defaultModel: String {
        switch self {
        case .deepSeek: "deepseek-chat"
        case .openAI: "gpt-4o-mini"
        case .qwen: "qwen-plus"
        case .kimi: "moonshot-v1-8k"
        case .zhipu: "glm-4-flash"
        case .ollama: "qwen2.5:7b"
        case .custom: "gpt-4o-mini"
        }
    }

    var suggestedModels: [String] {
        switch self {
        case .deepSeek: ["deepseek-chat", "deepseek-reasoner"]
        case .openAI: ["gpt-4o-mini", "gpt-4o", "gpt-4.1-mini", "gpt-4.1"]
        case .qwen: ["qwen-plus", "qwen-turbo", "qwen-max"]
        case .kimi: ["moonshot-v1-8k", "kimi-k2-0711-preview"]
        case .zhipu: ["glm-4-flash", "glm-4-plus"]
        case .ollama: ["qwen2.5:7b", "qwen3:4b", "llama3.2"]
        case .custom: []
        }
    }

    var providerKind: AIProviderKind {
        switch self {
        case .deepSeek: .deepSeek
        case .openAI: .openAI
        case .qwen: .qwen
        case .kimi: .kimi
        case .zhipu: .zai
        case .ollama, .custom: .custom
        }
    }

    var requiresAPIKey: Bool { self != .ollama }
}

nonisolated struct AIExternalAPIProfile: Codable, Identifiable, Equatable, Hashable, Sendable {
    var id = UUID()
    var preset: AIExternalAPIPreset
    var name: String
    var baseURL: String
    var modelName: String
    var usesProxy: Bool = true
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
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmed.isEmpty else { return nil }
        let full = trimmed.hasSuffix("/chat/completions") ? trimmed : "\(trimmed)/chat/completions"
        guard let url = URL(string: full),
              let scheme = url.scheme?.lowercased(), (scheme == "https" || scheme == "http"),
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    static func shouldRouteThroughProxy(url: URL, profileUsesProxy: Bool) -> Bool {
        guard profileUsesProxy, let host = url.host?.lowercased() else { return false }
        if domesticDirectHosts.contains(host) || host.hasSuffix(".local") {
            return false
        }
        return true
    }

    static func stripReasoningTags(_ raw: String) -> String {
        var text = raw
        if let regex = try? NSRegularExpression(pattern: #"<think>[\s\S]*?</think>"#, options: [.caseInsensitive]) {
            let range = NSRange(text.startIndex..., in: text)
            text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
        }
        if let open = text.range(of: "<think>", options: .caseInsensitive) {
            text = String(text[..<open.lowerBound])
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parseSSEDelta(from line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("data:") else { return nil }
        let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard !payload.isEmpty, payload != "[DONE]", let data = payload.data(using: .utf8) else { return nil }
        struct Chunk: Decodable {
            struct Choice: Decodable {
                struct Delta: Decodable { let content: String? }
                struct Message: Decodable { let content: String? }
                let delta: Delta?
                let message: Message?
            }
            let choices: [Choice]?
        }
        guard let chunk = try? JSONDecoder().decode(Chunk.self, from: data),
              let choice = chunk.choices?.first else { return nil }
        return choice.delta?.content ?? choice.message?.content
    }

    static func parseNonStreamReply(from data: Data) -> String? {
        struct Payload: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String? }
                let message: Message?
            }
            let choices: [Choice]?
        }
        guard let decoded = try? JSONDecoder().decode(Payload.self, from: data) else { return nil }
        return decoded.choices?.first?.message?.content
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
        usesProxy: Bool,
        defaults: UserDefaults = .standard
    ) async throws -> AIResponse {
        guard let url = endpointURL(baseURL: baseURL) else {
            throw AIExternalBackendError.invalidEndpoint(baseURL)
        }
        let trimmedKey = (apiKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedKey.isEmpty, let host = url.host?.lowercased(), host != "127.0.0.1", host != "localhost" {
            throw AIExternalBackendError.missingAPIKey(displayName)
        }

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 45
        config.timeoutIntervalForResource = 120
        #if os(macOS)
        if shouldRouteThroughProxy(url: url, profileUsesProxy: usesProxy) {
            if let dict = DownloadProxyResolver.resolve(defaults: defaults).dictionary {
                config.connectionProxyDictionary = dict
            }
        }
        #endif
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        var messages: [[String: String]] = [["role": "system", "content": request.systemPrompt]]
        for item in request.history {
            messages.append(["role": item.role.rawValue, "content": item.text])
        }
        messages.append(["role": "user", "content": request.input])

        let stream = request.onPartial != nil
        var body: [String: Any] = [
            "model": modelName,
            "messages": messages,
            "max_tokens": max(64, min(2_048, request.maximumOutputTokens)),
            "stream": stream
        ]
        if request.sampling == .greedy {
            body["temperature"] = 0.0
        } else {
            body["temperature"] = 0.55
        }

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
        #if os(macOS) && arch(arm64)
        if stream {
            await MainActor.run { MLXLiveTelemetry.shared.beginChatGeneration(promptTokens: promptTokenEst) }
        }
        #endif

        if stream {
            let (bytes, response) = try await session.bytes(for: urlRequest)
            guard let http = response as? HTTPURLResponse else { throw LocalAIError.invalidResponse }
            if !(200...299).contains(http.statusCode) {
                var errBytes = Data()
                for try await b in bytes {
                    errBytes.append(b)
                    if errBytes.count >= 1_024 { break }
                }
                #if os(macOS) && arch(arm64)
                await MainActor.run { MLXLiveTelemetry.shared.cancelChatGeneration() }
                #endif
                throw AIExternalBackendError.httpError(http.statusCode, parseErrorMessage(from: errBytes))
            }

            var accumulated = ""
            var firstTokenTime: CFAbsoluteTime?
            var chunkCount = 0
            for try await line in bytes.lines {
                try Task.checkCancellation()
                guard let delta = parseSSEDelta(from: line), !delta.isEmpty else { continue }
                let now = CFAbsoluteTimeGetCurrent()
                if firstTokenTime == nil { firstTokenTime = now }
                accumulated += delta
                chunkCount += 1
                let visible = stripReasoningTags(accumulated)
                if !visible.isEmpty {
                    request.onPartial?(visible)
                }
                #if os(macOS) && arch(arm64)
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
            #if os(macOS) && arch(arm64)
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
            guard !cleaned.isEmpty else { throw AIExternalBackendError.emptyReply }
            return AIResponse(text: cleaned, provider: providerKind, modelID: modelName)
        } else {
            let (data, response) = try await session.data(for: urlRequest)
            guard let http = response as? HTTPURLResponse else { throw LocalAIError.invalidResponse }
            guard (200...299).contains(http.statusCode) else {
                throw AIExternalBackendError.httpError(http.statusCode, parseErrorMessage(from: data))
            }
            guard let raw = parseNonStreamReply(from: data) else { throw AIExternalBackendError.emptyReply }
            let cleaned = stripReasoningTags(raw)
            guard !cleaned.isEmpty else { throw AIExternalBackendError.emptyReply }
            return AIResponse(text: cleaned, provider: providerKind, modelID: modelName)
        }
    }

    static func testConnection(profile: AIExternalAPIProfile, apiKey: String?) async -> Result<String, Error> {
        let start = CFAbsoluteTimeGetCurrent()
        do {
            let req = AIRequest(
                systemPrompt: "Reply with OK only.",
                input: "Ping",
                maximumOutputTokens: 16,
                sampling: .greedy
            )
            _ = try await generate(
                request: req,
                baseURL: profile.baseURL,
                modelName: profile.modelName,
                apiKey: apiKey,
                displayName: profile.name,
                providerKind: profile.preset.providerKind,
                usesProxy: profile.usesProxy
            )
            let ms = Int((CFAbsoluteTimeGetCurrent() - start) * 1_000)
            return .success("\(ms) ms")
        } catch {
            return .failure(error)
        }
    }
}

// MARK: - Apple Native Foundation Models Engine (Siri AI & China Mainland AI)

#if os(macOS) || os(iOS)
enum AppleFoundationModelEngine {
    static var isChinaMainlandRegion: Bool {
        Locale.current.region?.identifier.uppercased() == "CN"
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

    static func supportsCurrentLocale(isChinaMode: Bool) -> Bool {
        #if canImport(FoundationModels)
        let model = SystemLanguageModel.default
        if isChinaMode {
            return model.supportsLocale(Locale(identifier: "zh-Hans")) || model.supportsLocale(Locale.current)
        }
        return model.supportsLocale(Locale.current)
        #else
        return false
        #endif
    }

    static func contextWindowTokens() -> Int? {
        #if canImport(FoundationModels)
        if #available(iOS 27.0, macOS 27.0, *) {
            return SystemLanguageModel.default.contextSize
        }
        #endif
        return nil
    }

    static func availabilityDescription(_ status: AppleFoundationAvailability, isChinaMode: Bool) -> String {
        let t = AILocalized.text
        switch status {
        case .available:
            let localeNote = supportsCurrentLocale(isChinaMode: isChinaMode)
                ? ""
                : t(" (current locale may have limited support)", "（当前系统语言支持有限）")
            let ctxNote = contextWindowTokens().map { " · \($0) tok" } ?? ""
            return (isChinaMode
                ? t("System China Apple Intelligence Ready (On-Device)", "国行 Apple 智能本地模型已就绪")
                : t("Apple Foundation Model Ready (On-Device)", "Apple 本地 Foundation 模型已就绪")) + ctxNote + localeNote
        case .appleIntelligenceNotEnabled:
            return isChinaMode
                ? t("Apple Intelligence is off or restricted on this device. Enable it in Settings or configure Alibaba Qwen API below.",
                    "系统 Apple 智能未开启或当前国行系统暂未开放；可在下方填入通义千问密钥直连。")
                : t("Enable Apple Intelligence in Settings → Apple Intelligence & Siri.",
                    "请在「系统设置 → Apple 智能与 Siri」中开启 Apple 智能。")
        case .modelNotReady:
            return t("The system is downloading the on-device Apple Foundation Model.",
                     "系统正在后台下载 Apple 本地基础模型，请稍候。")
        case .deviceNotEligible:
            return t("This device does not support Apple Intelligence Foundation Models.",
                     "此设备暂不支持 Apple 智能端侧模型。")
        case .unsupportedOS:
            return t("Requires iOS 26 / macOS 26 or later.", "需要 iOS 26 / macOS 26 或更新版本。")
        }
    }

    static func generate(request: AIRequest, isChinaMode: Bool) async throws -> AIResponse {
        #if canImport(FoundationModels)
        let status = availability()
        guard status == .available else {
            throw AIExternalBackendError.appleUnavailable(availabilityDescription(status, isChinaMode: isChinaMode))
        }

        let extraInstruction = isChinaMode
            ? "\n优先使用自然、地道的简体中文回答（除非用户明确使用英文），回答条理清晰、紧扣用户最新问题。"
            : ""
        let instructionsText = request.systemPrompt + extraInstruction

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
        let session = LanguageModelSession(model: .default, transcript: Transcript(entries: entries))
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
        #if os(macOS) && arch(arm64)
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
                    #if os(macOS) && arch(arm64)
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
                #if os(macOS) && arch(arm64)
                let end = CFAbsoluteTimeGetCurrent()
                let estOut = max(steps, latest.utf8.count / 3)
                let diag = AIInferenceDiagnostics(
                    modelID: isChinaMode ? "apple-china-foundation" : "apple-foundation",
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
                return AIResponse(
                    text: trimmed,
                    provider: isChinaMode ? .appleChinaAI : .appleFoundation,
                    modelID: isChinaMode ? "apple-china-ai" : "apple-foundation"
                )
            } else {
                let response = try await session.respond(to: request.input, options: options)
                let trimmed = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { throw AIExternalBackendError.emptyReply }
                return AIResponse(
                    text: trimmed,
                    provider: isChinaMode ? .appleChinaAI : .appleFoundation,
                    modelID: isChinaMode ? "apple-china-ai" : "apple-foundation"
                )
            }
        } catch {
            #if os(macOS) && arch(arm64)
            if isStream {
                await MainActor.run { MLXLiveTelemetry.shared.cancelChatGeneration() }
            }
            #endif
            throw mapFoundationError(error)
        }
        #else
        throw AIExternalBackendError.appleUnavailable(availabilityDescription(.unsupportedOS, isChinaMode: isChinaMode))
        #endif
    }

    #if canImport(FoundationModels)
    private static func mapFoundationError(_ error: any Error) -> any Error {
        let t = AILocalized.text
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
    private static let chinaQwenModelKey = "planora.ai.chinaMainland.qwenModel"

    private let defaults: UserDefaults
    #if os(iOS)
    private(set) var activeBackend: AIActiveBackend = .appleSiriLocal
    #else
    private(set) var activeBackend: AIActiveBackend = .localMLX
    #endif
    private(set) var profiles: [AIExternalAPIProfile] = []
    private(set) var appleAvailability: AppleFoundationAvailability = .unsupportedOS
    var chinaQwenModel: String {
        didSet { defaults.set(chinaQwenModel, forKey: Self.chinaQwenModelKey) }
    }
    private(set) var hasChinaQwenKey = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.chinaQwenModel = defaults.string(forKey: Self.chinaQwenModelKey) ?? "qwen-plus"
        load()
        refreshAppleAvailability()
    }

    func refreshAppleAvailability() {
        appleAvailability = AppleFoundationModelEngine.availability()
        hasChinaQwenKey = AIAPIKeychain.load(account: AIAPIKeychain.chinaMainlandAccount) != nil
    }

    func select(_ backend: AIActiveBackend) {
        if case .externalAPI(let id) = backend, !profiles.contains(where: { $0.id == id }) {
            activeBackend = .localMLX
        } else {
            activeBackend = backend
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
            activeBackend = .localMLX
        }
        save()
    }

    func apiKey(for profileID: UUID) -> String? {
        AIAPIKeychain.load(account: profileID.uuidString)
    }

    func saveChinaQwenKey(_ key: String) {
        AIAPIKeychain.save(key: key, account: AIAPIKeychain.chinaMainlandAccount)
        hasChinaQwenKey = AIAPIKeychain.load(account: AIAPIKeychain.chinaMainlandAccount) != nil
    }

    func chinaQwenKey() -> String? {
        AIAPIKeychain.load(account: AIAPIKeychain.chinaMainlandAccount)
    }

    var activeExternalProfile: AIExternalAPIProfile? {
        guard case .externalAPI(let id) = activeBackend else { return nil }
        return profiles.first { $0.id == id }
    }

    var isUsingCloudAPI: Bool {
        switch activeBackend {
        case .localMLX, .appleSiriLocal:
            return false
        case .appleChinaMainland:
            return true
        case .externalAPI(let id):
            if let p = profiles.first(where: { $0.id == id }),
               let host = URL(string: p.baseURL)?.host?.lowercased(),
               host == "127.0.0.1" || host == "localhost" {
                return false
            }
            return true
        }
    }

    /// Larger/stronger backends handle deeper multi-turn history without losing focus.
    var supportsRichMultiTurnHistory: Bool {
        activeBackend != .localMLX
    }

    func activeTitleParts(installedLocal: InstalledAIModel? = nil) -> (name: String, tag: String, isReady: Bool) {
        let t = AILocalized.text
        switch activeBackend {
        case .localMLX:
            #if os(iOS)
            return (t("Apple Siri AI", "Apple 本地模型"),
                    appleAvailability.isAvailable ? "Foundation" : t("Unavailable", "未开启"),
                    appleAvailability.isAvailable)
            #else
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
            #endif
        case .appleSiriLocal:
            return (t("Apple Siri AI", "Apple 本地模型"),
                    appleAvailability.isAvailable ? "Foundation" : t("Unavailable", "未开启"),
                    appleAvailability.isAvailable)
        case .appleChinaMainland:
            if hasChinaQwenKey {
                return (t("China AI (Qwen)", "中国大陆 AI · 通义千问"), chinaQwenModel, true)
            }
            return (t("China AI (Qwen)", "中国大陆 AI · 通义千问"), t("No API Key", "未配置密钥"), false)
        case .externalAPI(let id):
            if let profile = profiles.first(where: { $0.id == id }) {
                return (profile.name, profile.modelName, true)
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
            if case .externalAPI(let id) = decoded, !profiles.contains(where: { $0.id == id }) {
                activeBackend = .localMLX
            } else {
                activeBackend = decoded
            }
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

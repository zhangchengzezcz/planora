import Foundation

nonisolated struct AIModelCapabilities: Codable, Equatable, Sendable {
    var text = true
    var summary = true
    var taskExtraction = true
    var planning = true
    var conversation = true
}

nonisolated enum AIProviderKind: String, Codable, Sendable {
    case local, appleFoundation, appleChinaAI, openAI, gemini, kimi, zai, qwen, deepSeek, custom
}

nonisolated struct AIRequest: Sendable {
    let systemPrompt: String
    let input: String
    let maximumOutputTokens: Int
    var expectedModelID: String? = nil
    var expectedModelVersion: String? = nil
    var sampling: AISamplingProfile = .greedy
    var requiresJSONObject = false
    var history: [AIChatMessage] = []
    var onPartial: (@Sendable (String) -> Void)? = nil
    var onPartialReasoning: (@Sendable (String) -> Void)? = nil
}

nonisolated struct AIChatMessage: Codable, Identifiable, Equatable, Sendable {
    enum Role: String, Codable, Sendable { case user, assistant }
    var id = UUID()
    let role: Role
    let text: String
    var sources: [AIWebSource]? = nil
    var reasoning: String? = nil
}

nonisolated enum AISamplingProfile: String, Codable, Sendable {
    case greedy
    case conversational
    case qwenNonThinking
}

nonisolated struct AIResponse: Sendable {
    let text: String
    let provider: AIProviderKind
    let modelID: String
    var reasoning: String? = nil
}

nonisolated protocol PlanoraAIProvider: Sendable {
    var id: String { get }
    var displayName: String { get }
    var capabilities: AIModelCapabilities { get }
    func generate(request: AIRequest) async throws -> AIResponse
}

nonisolated enum AIRuntimeState: Equatable, Sendable {
    case unloaded, loading, ready, running
    case failed(String)
}

nonisolated protocol LocalAIRuntime: Sendable {
    var state: AIRuntimeState { get async }
    func load(model: InstalledAIModel) async throws
    func unload() async
    func generate(request: AIRequest) async throws -> String
}

nonisolated struct LocalModelProvider: PlanoraAIProvider {
    let model: InstalledAIModel
    let runtime: any LocalAIRuntime
    var id: String { model.manifest.id }
    var displayName: String { model.manifest.displayName }
    var capabilities: AIModelCapabilities { model.manifest.capabilities }

    func generate(request: AIRequest) async throws -> AIResponse {
        guard request.maximumOutputTokens > 0, request.maximumOutputTokens <= 4_096,
              !request.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LocalAIError.invalidRequest
        }
        try Task.checkCancellation()
        try await runtime.load(model: model)
        var boundRequest = request
        boundRequest.expectedModelID = model.manifest.id
        boundRequest.expectedModelVersion = model.manifest.version
        let text = try await runtime.generate(request: boundRequest)
        try Task.checkCancellation()
        return AIResponse(text: text, provider: .local, modelID: id)
    }
}

nonisolated struct AIProviderRouter: Sendable {
    let local: (any PlanoraAIProvider)?

    func generate(request: AIRequest) async throws -> AIResponse {
        guard let local else { throw LocalAIError.runtimeUnavailable }
        // No cloud provider is invoked, including on failure or low confidence.
        return try await local.generate(request: request)
    }
}

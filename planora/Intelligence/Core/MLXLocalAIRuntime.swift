import Foundation
import Observation

nonisolated enum LocalAIDeviceSupportStatus: Equatable, Sendable {
    case supported
    case simulator
    case insufficientMemory(requiredGB: Int, availableGB: Double)
}

nonisolated enum LocalAIDeviceSupport {
    static var physicalMemoryBytes: UInt64 { ProcessInfo.processInfo.physicalMemory }
    static var physicalMemoryGB: Double { Double(physicalMemoryBytes) / 1_073_741_824.0 }

    static func hasSufficientMemory(minimumMemoryGB: Int = 8) -> Bool {
        #if os(iOS)
        // Allow for system-reserved memory on nominal 8 GB iPhones and iPads.
        let minimum = max(1, minimumMemoryGB - 1)
        #else
        let minimum = max(0, minimumMemoryGB)
        #endif
        return physicalMemoryBytes >= UInt64(minimum) * 1_073_741_824
    }

    static func mlxStatus(minimumMemoryGB: Int = 8) -> LocalAIDeviceSupportStatus {
        #if targetEnvironment(simulator)
        return .simulator
        #elseif (os(macOS) || os(iOS)) && arch(arm64)
        if hasSufficientMemory(minimumMemoryGB: minimumMemoryGB) {
            return .supported
        }
        return .insufficientMemory(requiredGB: minimumMemoryGB, availableGB: physicalMemoryGB)
        #else
        return .insufficientMemory(requiredGB: minimumMemoryGB, availableGB: physicalMemoryGB)
        #endif
    }
}

#if (os(macOS) || os(iOS)) && arch(arm64) && !targetEnvironment(simulator) && canImport(MLXLLM)
import MLX
import MLXLLM
import MLXLMCommon
import Tokenizers
#if os(iOS)
import UIKit
#endif

@MainActor @Observable
final class MLXLiveTelemetry {
    static let shared = MLXLiveTelemetry()
    #if os(iOS)
    nonisolated static let defaultMaxContextTokens = 32_768
    #else
    nonisolated static let defaultMaxContextTokens = 131_072
    #endif
    private(set) var maxContextTokens: Int = defaultMaxContextTokens

    private(set) var isGenerating = false
    private(set) var tokensPerSecond: Double?
    private(set) var inputTokens: Int = 0
    private(set) var outputTokens: Int = 0
    private(set) var firstTokenSeconds: Double?
    private(set) var peakMemoryBytes: Int = 0

    var contextTokens: Int { inputTokens + outputTokens }
    var contextUsageFraction: Double {
        min(1.0, max(0.0, Double(contextTokens) / Double(max(1, maxContextTokens))))
    }

    func updateMaxContextTokens(_ value: Int) {
        maxContextTokens = max(4_096, value)
    }

    func beginChatGeneration(promptTokens: Int) {
        isGenerating = true
        inputTokens = max(0, promptTokens)
        outputTokens = 0
        tokensPerSecond = nil
        firstTokenSeconds = nil
    }

    func updateStreaming(outputTokens: Int, tokensPerSecond: Double, firstTokenSeconds: Double) {
        self.outputTokens = outputTokens
        if tokensPerSecond.isFinite && tokensPerSecond > 0 {
            self.tokensPerSecond = tokensPerSecond
        }
        if firstTokenSeconds.isFinite && firstTokenSeconds >= 0 {
            self.firstTokenSeconds = firstTokenSeconds
        }
    }

    func finishChatGeneration(_ diagnostics: AIInferenceDiagnostics) {
        isGenerating = false
        inputTokens = diagnostics.inputTokens
        outputTokens = diagnostics.outputTokens
        tokensPerSecond = diagnostics.tokensPerSecond > 0 ? diagnostics.tokensPerSecond : tokensPerSecond
        firstTokenSeconds = diagnostics.firstTokenSeconds
        peakMemoryBytes = diagnostics.peakMemoryBytes
    }

    func cancelChatGeneration() {
        isGenerating = false
    }
}

nonisolated struct QwenNonThinkingSampler: LogitSampler {
    private let nucleus = TopPSampler(temperature: 0.7, topP: 0.8)

    func filteredLogits(_ logits: MLXArray) -> MLXArray {
        let values = logits.asType(.float32)
        let ordered = sorted(values, axis: -1)
        let threshold = ordered[.ellipsis, (values.dim(-1) - min(20, values.dim(-1)))]
            .expandedDimensions(axis: -1)
        return MLX.where(values .>= threshold, values, MLXArray(-Float.infinity))
    }

    func sample(logits: MLXArray) -> MLXArray {
        nucleus.sample(logits: filteredLogits(logits))
    }
}

nonisolated struct AIInferenceDiagnostics: Codable, Sendable {
    let modelID: String
    let modelVersion: String
    let loadSeconds: Double
    let firstTokenSeconds: Double
    let inputTokens: Int
    let outputTokens: Int
    let tokensPerSecond: Double
    let activeMemoryBytes: Int
    let peakMemoryBytes: Int
}

actor MLXLocalAIRuntime: LocalAIRuntime {
    static let shared = MLXLocalAIRuntime()
    private(set) var state: AIRuntimeState = .unloaded
    private(set) var diagnostics: AIInferenceDiagnostics?
    private var container: ModelContainer?
    private var loadedModel: InstalledAIModel?
    private var loadedContextWindow: Int = MLXLiveTelemetry.defaultMaxContextTokens
    private var chatTemplateOverride: String?
    private var loading: Task<ModelContainer, Error>?
    private var loadingID: UUID?
    private var generating: Task<(String, AIInferenceDiagnostics), Error>?
    private var generationID: UUID?
    private var idleTask: Task<Void, Never>?
    private var pressureSource: DispatchSourceMemoryPressure?
    private var lifecycleTokens: [NSObjectProtocol] = []
    private var unloading = false
    private var unloadOperation: Task<Void, Never>?
    private var loadSeconds = 0.0
    private let idleSeconds: UInt64

    init(idleSeconds: UInt64 = 120) { self.idleSeconds = idleSeconds }

    func load(model: InstalledAIModel) async throws {
        try Task.checkCancellation()
        guard !unloading, loading == nil, generating == nil else { throw LocalAIError.runtimeBusy }
        if loadedModel == model, container != nil { return }
        try model.manifest.validate()
        guard LocalAIRuntimeFactory.supports(model.manifest) else {
            throw LocalAIError.runtimeUnavailable
        }
        // Reverify before loading; the factory receives a local directory, never a Hub model ID.
        let storage = LocalAIStorage(root: model.directory.deletingLastPathComponent().deletingLastPathComponent())
        guard try await storage.installed(model.manifest.id) == model else { throw LocalAIError.modelNotInstalled }
        guard !unloading, loading == nil, generating == nil else { throw LocalAIError.runtimeBusy }
        let templateOverride: String?
        if LocalAIModelCatalog.isPinnedMiniCPM5(model.manifest) {
            let template = try String(contentsOf: model.directory.appendingPathComponent("chat_template.jinja"), encoding: .utf8)
            // Python's Jinja drops the template file's final newline; Swift Jinja retains it.
            templateOverride = template.hasSuffix("\n") ? String(template.dropLast()) : template
        } else {
            templateOverride = nil
        }
        idleTask?.cancel()
        container = nil
        loadedModel = nil
        chatTemplateOverride = nil
        state = .loading
        let operationID = UUID()
        loadingID = operationID
        #if os(iOS)
        Memory.cacheLimit = 16 * 1_024 * 1_024
        observeIOSLifecycle()
        #else
        Memory.cacheLimit = 32 * 1_024 * 1_024
        #endif
        observeMemoryPressure()
        let start = Date()
        let worker = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let value = try await LLMModelFactory.shared.loadContainer(configuration: .init(directory: model.directory))
            try Task.checkCancellation()
            return value
        }
        loading = worker
        do {
            let value = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: { worker.cancel() }
            try Task.checkCancellation()
            guard !unloading else { throw CancellationError() }
            guard loadingID == operationID else { throw CancellationError() }
            let detectedWindow = Self.resolveContextWindow(directory: model.directory)
            loading = nil
            loadingID = nil
            container = value
            loadedModel = model
            loadedContextWindow = detectedWindow
            chatTemplateOverride = templateOverride
            loadSeconds = Date().timeIntervalSince(start)
            await MainActor.run { MLXLiveTelemetry.shared.updateMaxContextTokens(detectedWindow) }
            state = .ready
            scheduleIdleUnload()
        } catch {
            if loadingID == operationID {
                loading = nil
                loadingID = nil
                if !unloading { state = error is CancellationError ? .unloaded : .failed(error.localizedDescription) }
            }
            throw error
        }
    }

    func generate(request: AIRequest) async throws -> String {
        guard !unloading, loading == nil, generating == nil else { throw LocalAIError.runtimeBusy }
        guard let container, let model = loadedModel else { throw LocalAIError.modelNotInstalled }
        guard request.expectedModelID == nil || request.expectedModelID == model.manifest.id,
              request.expectedModelVersion == nil || request.expectedModelVersion == model.manifest.version else {
            throw LocalAIError.runtimeBusy
        }
        guard (1...4_096).contains(request.maximumOutputTokens), !request.input.isEmpty else { throw LocalAIError.invalidRequest }
        guard request.history.count <= 128, request.input.utf8.count + request.systemPrompt.utf8.count
                + request.history.reduce(0, { $0 + $1.text.utf8.count }) <= 400_000 else { throw LocalAIError.contextTooLong }
        try Task.checkCancellation()
        idleTask?.cancel()
        state = .running
        let operationID = UUID()
        generationID = operationID
        let loadSeconds = self.loadSeconds
        let maxContextTokens = self.loadedContextWindow
        let templateOverride = self.chatTemplateOverride
        let worker = Task.detached(priority: .userInitiated) {
            try await container.perform { context in
                try Task.checkCancellation()
                let input: LMInput
                if let templateOverride {
                    let tokens = try context.tokenizer.applyChatTemplate(messages: [
                        ["role": "system", "content": request.systemPrompt]
                    ] + request.history.map { ["role": $0.role.rawValue, "content": $0.text] }
                      + [["role": "user", "content": request.input]],
                       chatTemplate: .literal(templateOverride), addGenerationPrompt: true,
                       truncation: false, maxLength: nil, tools: nil, additionalContext: ["enable_thinking": false])
                    input = LMInput(tokens: MLXArray(tokens))
                } else {
                    input = try await context.processor.prepare(input: UserInput(
                        chat: [.system(request.systemPrompt)]
                            + request.history.map { $0.role == .user ? .user($0.text) : .assistant($0.text) }
                            + [.user(request.input)],
                        additionalContext: ["enable_thinking": false]))
                }
                guard input.text.tokens.size <= maxContextTokens else { throw LocalAIError.contextTooLong }
                let promptTokenCount = input.text.tokens.size
                let isChatStream = request.onPartial != nil
                if isChatStream {
                    await MainActor.run { MLXLiveTelemetry.shared.beginChatGeneration(promptTokens: promptTokenCount) }
                }
                try Task.checkCancellation()
                let sampler: any LogitSampler
                let logitProcessor: (any LogitProcessor)?
                switch request.sampling {
                case .greedy:
                    sampler = ArgMaxSampler()
                    logitProcessor = nil
                case .conversational:
                    // Natural MiniCPM5 sampling tuned for warm, coherent, and factually accurate multi-turn responses.
                    sampler = TopPSampler(temperature: 0.55, topP: 0.88)
                    logitProcessor = RepetitionContext(repetitionPenalty: 1.08, repetitionContextSize: 64)
                case .qwenNonThinking:
                    sampler = QwenNonThinkingSampler()
                    logitProcessor = RepetitionContext(repetitionPenalty: 1.10, repetitionContextSize: 64)
                }
                let iterator = try TokenIterator(input: input, model: context.model,
                    processor: logitProcessor, sampler: sampler, maxTokens: request.maximumOutputTokens)
                let requestStart = CFAbsoluteTimeGetCurrent()
                var firstTokenTime: CFAbsoluteTime?
                let result = MLXLMCommon.generate(input: input, context: context,
                    iterator: iterator) { (tokens: [Int]) in
                    guard !Task.isCancelled else { return .stop }
                    let now = CFAbsoluteTimeGetCurrent()
                    if firstTokenTime == nil, !tokens.isEmpty { firstTokenTime = now }
                    if let publish = request.onPartial, tokens.count == 4 || tokens.count.isMultiple(of: 8) {
                        let text = context.tokenizer.decode(tokens: tokens)
                        if !text.hasSuffix("\u{FFFD}") {
                            if let onReasoning = request.onPartialReasoning,
                               let inlineReasoning = OpenAICompatibleClient.extractInlineReasoning(text) {
                                onReasoning(inlineReasoning)
                            }
                            let visible = OpenAICompatibleClient.stripReasoningTags(text, trimPartialPrefix: true)
                            if !visible.isEmpty { publish(visible) }
                        }
                        let genStart = firstTokenTime ?? requestStart
                        let elapsed = max(0.01, now - genStart)
                        let liveTPS = tokens.count > 1 ? Double(tokens.count - 1) / elapsed : Double(tokens.count) / max(0.01, now - requestStart)
                        let ttft = max(0, (firstTokenTime ?? now) - requestStart)
                        let count = tokens.count
                        Task { @MainActor in
                            MLXLiveTelemetry.shared.updateStreaming(outputTokens: count, tokensPerSecond: liveTPS, firstTokenSeconds: ttft)
                        }
                    }
                    return .more
                }
                try Task.checkCancellation()
                let diag = AIInferenceDiagnostics(modelID: model.manifest.id, modelVersion: model.manifest.version,
                    loadSeconds: loadSeconds, firstTokenSeconds: result.promptTime,
                    inputTokens: result.promptTokenCount, outputTokens: result.generationTokenCount,
                    tokensPerSecond: result.tokensPerSecond, activeMemoryBytes: Memory.activeMemory,
                    peakMemoryBytes: Memory.peakMemory)
                if isChatStream {
                    await MainActor.run { MLXLiveTelemetry.shared.finishChatGeneration(diag) }
                }
                if let onReasoning = request.onPartialReasoning,
                   let inlineReasoning = OpenAICompatibleClient.extractInlineReasoning(result.output) {
                    onReasoning(inlineReasoning)
                }
                let cleaned = OpenAICompatibleClient.stripReasoningTags(result.output)
                return (cleaned.isEmpty ? result.output : cleaned, diag)
            }
        }
        generating = worker
        do {
            let result = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: { worker.cancel() }
            try Task.checkCancellation()
            guard !unloading else { throw CancellationError() }
            guard generationID == operationID else { throw CancellationError() }
            generating = nil
            generationID = nil
            diagnostics = result.1
            state = .ready
            scheduleIdleUnload()
            return result.0
        } catch {
            if request.onPartial != nil {
                await MainActor.run { MLXLiveTelemetry.shared.cancelChatGeneration() }
            }
            if generationID == operationID {
                generating = nil
                generationID = nil
                if !unloading, self.container != nil {
                    state = .ready
                    scheduleIdleUnload()
                }
            }
            throw error
        }
    }

    private nonisolated static func resolveContextWindow(directory: URL) -> Int {
        #if os(iOS)
        let platformCeiling = 32_768
        #else
        let platformCeiling = 131_072
        #endif
        let configURL = directory.appendingPathComponent("config.json")
        guard let data = try? Data(contentsOf: configURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let maxPos = (json["max_position_embeddings"] as? NSNumber)?.intValue,
              maxPos >= 4_096 else {
            return min(platformCeiling, 32_768)
        }
        return min(platformCeiling, maxPos)
    }

    func unload() async {
        if let operation = unloadOperation { await operation.value; return }
        unloading = true
        idleTask?.cancel()
        idleTask = nil
        let load = loading
        let generation = generating
        load?.cancel()
        generation?.cancel()
        let operation = Task { [weak self] in
            _ = try? await load?.value
            _ = try? await generation?.value
            await self?.finishUnload()
        }
        unloadOperation = operation
        await operation.value
    }

    private func finishUnload() {
        loading = nil
        loadingID = nil
        generating = nil
        generationID = nil
        container = nil
        loadedModel = nil
        chatTemplateOverride = nil
        Memory.clearCache()
        state = .unloaded
        unloading = false
        unloadOperation = nil
    }

    private func scheduleIdleUnload() {
        let delay = idleSeconds
        idleTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: delay * 1_000_000_000) } catch { return }
            await self?.unload()
        }
    }

    private func observeMemoryPressure() {
        guard pressureSource == nil else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .global())
        source.setEventHandler { [weak self] in Task { await self?.handleMemoryPressure() } }
        source.resume()
        pressureSource = source
    }

    #if os(iOS)
    private func observeIOSLifecycle() {
        guard lifecycleTokens.isEmpty else { return }
        let names: [Notification.Name] = [
            UIApplication.willResignActiveNotification,
            UIApplication.didEnterBackgroundNotification,
            UIApplication.didReceiveMemoryWarningNotification
        ]
        lifecycleTokens = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { await self?.unload() }
            }
        }
    }
    #endif

    func handleMemoryPressure() async { await unload() }
}
#endif

nonisolated enum LocalAIRuntimeFactory {
    static var shared: (any LocalAIRuntime)? {
        #if (os(macOS) || os(iOS)) && arch(arm64) && !targetEnvironment(simulator) && canImport(MLXLLM)
        MLXLocalAIRuntime.shared
        #else
        nil
        #endif
    }

    static func supports(_ model: LocalAIModelManifest) -> Bool {
        guard shared != nil else { return false }
        return LocalAIDeviceSupport.hasSufficientMemory(minimumMemoryGB: model.minimumMemoryGB)
    }
}

import XCTest
#if os(macOS) && arch(arm64)
import MLX
#endif
@testable import planora

@MainActor
final class AIInferenceTests: XCTestCase {
    #if os(macOS) && arch(arm64)
    func testInstalledMiniCPM5UsesRealAppContracts() async throws {
        let manifest = LocalAIModelCatalog.miniCPM5
        let userStorage = LocalAIStorage(root: LocalAIStorage.defaultRoot)
        guard let installed = try await userStorage.installed(manifest.id) else {
            throw XCTSkip("Import the pinned MiniCPM5 v5 model into Planora before running this smoke test.")
        }
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("Planora-MiniCPM5-Smoke-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = LocalAIStorage(root: root)
        _ = try await storage.importModel(manifest, from: installed.directory) { _, _, _ in }
        let runtime = MLXLocalAIRuntime(idleSeconds: 60)
        let manager = LocalAIModelManager(storage: storage, runtime: runtime)
        await manager.refreshModels()
        XCTAssertEqual(manager.modelForRequest(needsEnhancedUnderstanding: false)?.manifest.id, manifest.id)
        let service = PlanoraIntelligence(manager: manager, runtime: runtime)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let reference = try XCTUnwrap(AITaskValidator.parseDate("2026-11-28", calendar: calendar))
        let drafts = try await service.extractTasks(
            source: "数学：完成二次函数练习第1至10题，截止日期2026-12-02。",
            subjects: ["数学"], referenceDate: reference, calendar: calendar)
        let task = try XCTUnwrap(drafts.first)
        XCTAssertEqual(drafts.count, 1)
        XCTAssertEqual(task.subject, "数学")
        XCTAssertEqual(task.type, "assignment")
        XCTAssertEqual(task.deadline, AITaskValidator.parseDate("2026-12-02", calendar: calendar))
        let constraint = try await service.planningConstraint("I can study no more than 90 minutes per day.")
        XCTAssertEqual(constraint.maximumDailyMinutes, 90)
        XCTAssertTrue(constraint.unsupported.isEmpty)
        let reply = try await service.answer(question: "What is 2 + 2? Reply with only the number.", context: "")
        XCTAssertEqual(reply.trimmingCharacters(in: .whitespacesAndNewlines), "4")
        let english = try await service.answer(question: "What fruit name did I tell you? Reply only with that word.", context: "",
            history: [.init(role: .user, text: "Remember the word apricot."), .init(role: .assistant, text: "I will remember it.")])
        XCTAssertTrue(english.localizedCaseInsensitiveContains("apricot"), english)
        let chinese = try await service.answer(question: "我刚才提到了哪一门课？只回答科目。", context: "",
            history: [.init(role: .user, text: "我明天想复习化学。"), .init(role: .assistant, text: "好的。")])
        XCTAssertTrue(chinese.contains("化学"), chinese)
        let assessment = try await service.assessPriority(.init(taskID: UUID(), title: "Physics lab report",
            requirements: "You must submit the lab report. This is mandatory, not an optional exercise.",
            type: "assignment", deadline: nil, minutes: 60, progress: 0, currentPriority: 0))
        XCTAssertEqual(assessment.model?.signal, .mandatory)
        XCTAssertEqual(assessment.local.priority, 0)
        XCTAssertEqual(assessment.recommendedPriority, 1)
        let diagnostics = await runtime.diagnostics
        XCTAssertEqual(diagnostics?.modelID, manifest.id)
        XCTAssertGreaterThan(diagnostics?.outputTokens ?? 0, 0)
        await runtime.unload()
    }

    func testRealMiniInferenceFromExplicitEvaluationDownload() async throws {
        let root = URL(fileURLWithPath: "/private/tmp/planora-ai-evaluation/AI", isDirectory: true)
        guard FileManager.default.fileExists(atPath: root.appendingPathComponent("Models/planora-mini/manifest.json").path) else {
            throw XCTSkip("Run the explicit development model preparation command to evaluate real inference.")
        }
        let storage = LocalAIStorage(root: root)
        let installed = try await storage.installed("planora-mini")
        let model = try XCTUnwrap(installed)
        let runtime = MLXLocalAIRuntime(idleSeconds: 1)
        try await runtime.load(model: model)
        let answer = try await runtime.generate(request: AIRequest(systemPrompt: "You are a helpful assistant.",
            input: "What is 2 + 2?", maximumOutputTokens: 32))
        XCTAssertTrue(answer.contains("4"), "Actual model output: \(answer)")
        let diagnostics = await runtime.diagnostics
        XCTAssertGreaterThan(diagnostics?.outputTokens ?? 0, 0)
        XCTAssertLessThan(diagnostics?.inputTokens ?? 9_999, 4_096)
        print("REAL MINI: \(answer); diagnostics: \(String(describing: diagnostics))")
        let second = try await runtime.generate(request: AIRequest(systemPrompt: "You are a helpful assistant.",
            input: "Hello! Please say hello.", maximumOutputTokens: 64))
        print("SYNTHETIC GREETING: \(second)")
        let manager = LocalAIModelManager(storage: storage, models: [model.manifest], runtime: runtime)
        await manager.refreshModels()
        let recorder = InferenceOutputRecorder(runtime: runtime)
        let intelligence = PlanoraIntelligence(manager: manager, runtime: recorder)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let reference = AITaskValidator.parseDate("2026-10-05", calendar: calendar)!
        let drafts: [AIValidatedTask]
        do {
            drafts = try await intelligence.extractTasks(
                source: "Mathematics: Complete algebra exercises 1 to 10. Due 2026-10-08.",
                subjects: ["Mathematics"], referenceDate: reference, calendar: calendar)
        } catch {
            print("SYNTHETIC RAW EXTRACTION: \(await recorder.output)")
            throw error
        }
        XCTAssertEqual(drafts.count, 1)
        XCTAssertEqual(drafts.first?.subject, "Mathematics")
        XCTAssertEqual(drafts.first?.type, "assignment")
        XCTAssertEqual(drafts.first?.deadline, AITaskValidator.parseDate("2026-10-08", calendar: calendar))
        print("SYNTHETIC EXTRACTION: \(drafts)")
        let constraint = try await intelligence.planningConstraint("今天轻松一点。")
        XCTAssertTrue(constraint.reduceTodayWorkload)
        XCTAssertTrue(constraint.unsupported.isEmpty)
        let allocated = Memory.activeMemory
        try await Task.sleep(nanoseconds: 1_500_000_000)
        let state = await runtime.state
        XCTAssertEqual(state, .unloaded)
        XCTAssertLessThan(Memory.activeMemory, allocated)
    }
    #endif
}

private actor InferenceOutputRecorder: LocalAIRuntime {
    let runtime: any LocalAIRuntime
    private(set) var output = ""
    init(runtime: any LocalAIRuntime) { self.runtime = runtime }
    var state: AIRuntimeState { get async { await runtime.state } }
    func load(model: InstalledAIModel) async throws { try await runtime.load(model: model) }
    func unload() async { await runtime.unload() }
    func generate(request: AIRequest) async throws -> String {
        output = try await runtime.generate(request: request)
        return output
    }
}

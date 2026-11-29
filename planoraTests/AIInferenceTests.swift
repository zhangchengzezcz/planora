import XCTest
import SwiftData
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
        let current = try await userStorage.installed(manifest.id)
        let source: URL
        if let path = ProcessInfo.processInfo.environment["PLANORA_MODEL_SMOKE_SOURCE"] {
            source = URL(fileURLWithPath: path, isDirectory: true)
        } else if let current, current.manifest.containsSameArtifact(as: manifest) {
            source = current.directory
        } else {
            throw XCTSkip("Import the current catalog model or set PLANORA_MODEL_SMOKE_SOURCE to its verified folder.")
        }
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("Planora-MiniCPM5-Smoke-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = LocalAIStorage(root: root)
        let runtime = MLXLocalAIRuntime(idleSeconds: 60)
        let manager = LocalAIModelManager(storage: storage, runtime: runtime)
        let legacy = LocalAIModelCatalog.previousMiniCPM5
        if let current, current.manifest.containsSameArtifact(as: legacy) {
            _ = try await storage.importModel(legacy, from: current.directory) { _, _, _ in }
            await manager.refreshModels()
            XCTAssertEqual(manager.states[manifest.id], .updateAvailable)
            XCTAssertEqual(manager.modelForRequest(needsEnhancedUnderstanding: false)?.manifest.version, legacy.version)
            await manager.cancelDownload(manifest.id)
            XCTAssertEqual(manager.states[manifest.id], .updateAvailable)
            let oldService = PlanoraIntelligence(manager: manager, runtime: runtime)
            let reply = try await oldService.answer(question: "What is 3 + 3? Reply with only the number.", context: "")
            XCTAssertEqual(reply.trimmingCharacters(in: .whitespacesAndNewlines), "6")
            let oldDrafts = try await oldService.extractTasks(
                source: "Physics: Finish page 8 of the worksheet. Due 2026-12-02.",
                subjects: ["Physics"])
            XCTAssertEqual(oldDrafts.count, 1)
            XCTAssertEqual(oldDrafts.first?.type, "assignment")
            XCTAssertEqual(oldDrafts.first?.subject, "Physics")
            let legacyDiagnostics = await runtime.diagnostics
            XCTAssertEqual(legacyDiagnostics?.modelVersion, legacy.version)
        }
        _ = try await storage.importModel(manifest, from: source, beforeCommit: { await runtime.unload() }) { _, _, _ in }
        await manager.refreshModels()
        XCTAssertEqual(manager.states[manifest.id], .installed)
        XCTAssertEqual(manager.modelForRequest(needsEnhancedUnderstanding: false)?.manifest.version, manifest.version)
        let recorder = InferenceOutputRecorder(runtime: runtime)
        let service = PlanoraIntelligence(manager: manager, runtime: recorder)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let reference = try XCTUnwrap(AITaskValidator.parseDate("2026-11-28", calendar: calendar))
        let drafts: [AIValidatedTask]
        do {
            drafts = try await service.extractTasks(
                source: "数学：完成二次函数练习第1至10题，截止日期2026-12-02。",
                subjects: ["数学"], referenceDate: reference, calendar: calendar)
        } catch {
            XCTFail("Absolute date extraction failed: \(error); raw response: \(await recorder.output)")
            throw error
        }
        let task = try XCTUnwrap(drafts.first)
        XCTAssertEqual(drafts.count, 1)
        XCTAssertEqual(task.subject, "数学")
        XCTAssertEqual(task.type, "assignment")
        XCTAssertEqual(task.deadline, AITaskValidator.parseDate("2026-12-02", calendar: calendar))
        let weekday = try await service.extractTasks(
            source: "物理作业：完成课本第 52 页的习题，下周一下午3点半前交。",
            subjects: ["Physics"], referenceDate: reference, calendar: calendar)
        XCTAssertEqual(weekday.count, 1)
        XCTAssertEqual(weekday.first?.subject, "Physics")
        XCTAssertEqual(weekday.first?.deadline, ISO8601DateFormatter().date(from: "2026-11-30T15:30:00+08:00"))
        XCTAssertFalse(weekday.first?.warnings.contains(where: { $0.contains("disagreed") }) ?? true)
        let club = try await service.extractTasks(
            source: "校广播社招新：请填写并提交社团报名表。这是社团招新，不是课程作业。",
            subjects: [], referenceDate: reference, calendar: calendar)
        XCTAssertEqual(club.count, 1)
        XCTAssertEqual(club.first?.type, "custom")
        XCTAssertTrue(club.first?.customTypeName?.contains("社") ?? false, String(describing: club.first))
        XCTAssertTrue(club.first?.needsReview ?? false)
        let competition = try await service.extractTasks(
            source: "数学建模竞赛报名：参赛同学需提交竞赛报名表和作品摘要。这是竞赛报名，不是课程作业。",
            subjects: [], referenceDate: reference, calendar: calendar)
        XCTAssertEqual(competition.count, 1)
        let namedCompetition = try XCTUnwrap(competition.first)
        XCTAssertEqual(namedCompetition.type, "custom")
        XCTAssertTrue(namedCompetition.customTypeName?.contains("赛") ?? false, String(describing: namedCompetition))
        XCTAssertTrue(namedCompetition.needsReview)
        let container = try ModelContainer(for: Schema(PlanoraPersistence.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let namedClub = try XCTUnwrap(club.first)
        let unreviewed = [namedClub, namedCompetition]
        XCTAssertThrowsError(try AIProposalPersistence.create(unreviewed, courses: [], container: container))
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<PlanoraTask>()), 0)
        let reviewed = unreviewed.map {
            var draft = $0
            draft.isReviewed = true
            return draft
        }
        try AIProposalPersistence.create(reviewed, courses: [], container: container)
        let saved = try container.mainContext.fetch(FetchDescriptor<PlanoraTask>())
        XCTAssertEqual(saved.count, 2)
        XCTAssertTrue(saved.allSatisfy { $0.type == .custom && $0.customTypeName != nil })
        XCTAssertEqual(Set(saved.map(\.typeTitle)), Set(reviewed.compactMap(\.customTypeName)))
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
        let recalled = try await service.answer(question: "我上一条消息说想复习哪门课？只回答科目。",
            context: #"{"tasks":[{"title":"数学练习","subject":"数学"}]}"#,
            history: [.init(role: .user, text: "我今天准备复习物理。"), .init(role: .assistant, text: "好，我们可以一起复习。")])
        XCTAssertTrue(recalled.contains("物理"), recalled)
        XCTAssertFalse(recalled.contains("数学"), recalled)
        let assessment = try await service.assessPriority(.init(taskID: UUID(), title: "Physics lab report",
            requirements: "You must submit the lab report. This is mandatory, not an optional exercise.",
            type: "assignment", deadline: nil, minutes: 60, progress: 0, currentPriority: 0))
        XCTAssertEqual(assessment.model?.signal, .mandatory)
        XCTAssertEqual(assessment.local.priority, 0)
        XCTAssertEqual(assessment.recommendedPriority, 1)
        let diagnostics = await runtime.diagnostics
        XCTAssertEqual(diagnostics?.modelID, manifest.id)
        XCTAssertEqual(diagnostics?.modelVersion, manifest.version)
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

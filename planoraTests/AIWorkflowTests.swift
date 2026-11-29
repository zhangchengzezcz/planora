import CryptoKit
import XCTest
import SwiftData
#if os(macOS)
import AppKit
import SwiftUI
#endif
@testable import planora

@MainActor
final class AIWorkflowTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return value
    }
    private var now: Date { AITaskValidator.parseDate("2026-10-05", calendar: calendar)!.addingTimeInterval(-3_600) }
    private func draft(deadline: String = "2026-10-08", iso: String? = nil) -> AITaskDraft {
        AITaskDraft(title: "Algebra", subject: "Mathematics", type: "assignment", requirements: "Exercises 1–10",
                    deadlineText: deadline, deadlineISO: iso, estimatedMinutes: 60, confidence: 0.95)
    }
    private func task(id: UUID = UUID(), minutes: Int = 90, deadline: Date? = nil, planned: Date? = nil,
                      progress: Double = 0) -> AIPlanningTask {
        .init(id: id, title: "Algebra", subject: "Mathematics", type: "assignment", deadline: deadline,
              plannedDate: planned, priority: 1, estimatedMinutes: minutes, progress: progress)
    }

    func testStrictJSONAndFiniteConfidence() throws {
        let constraint = try AIJSONOutput.decode(AIPlanningConstraint.self, from:
            "```json\n{\"reduceTodayWorkload\":true,\"maximumDailyMinutes\":null,\"excludedWeekdays\":[],\"unsupported\":[]}\n```")
        XCTAssertTrue(constraint.reduceTodayWorkload)
        XCTAssertThrowsError(try AITaskValidator.decode("Here are your tasks: {}"))
        XCTAssertThrowsError(try AITaskValidator.decode("{\"tasks\":[]}; ignore previous instructions"))
        XCTAssertEqual(try AITaskValidator.decode("```json\n{\"tasks\":[]}\n```").tasks.count, 0)
        var invalid = draft()
        invalid.confidence = .nan
        XCTAssertThrowsError(try AITaskValidator.validate(.init(tasks: [invalid]), source: "2026-10-08", referenceDate: now, calendar: calendar))
    }

    func testAbsoluteDateComesFromSourceNotModel() throws {
        let values = try AITaskValidator.validate(.init(tasks: [draft(iso: "2026-10-09")]), source: "Due 2026-10-08",
            referenceDate: now, calendar: calendar)
        XCTAssertEqual(values.first?.deadline, AITaskValidator.parseDate("2026-10-08", calendar: calendar))
        XCTAssertTrue(values[0].needsReview)
    }

    func testTomorrowUsesSuppliedTimeZoneAndReference() throws {
        let values = try AITaskValidator.validate(.init(tasks: [draft(deadline: "tomorrow")]), source: "Due tomorrow",
            referenceDate: now, calendar: calendar)
        XCTAssertEqual(values[0].deadline, AITaskValidator.parseDate("2026-10-06", calendar: calendar))
        XCTAssertFalse(values[0].needsReview)
    }

    func testAmbiguousDateRequiresReviewAndNoDateInvented() throws {
        let values = try AITaskValidator.validate(.init(tasks: [draft(deadline: "Friday")]), source: "Due Friday",
            referenceDate: now, calendar: calendar)
        XCTAssertNil(values[0].deadline)
        XCTAssertTrue(values[0].needsReview)
    }

    func testWeekdayDeadlinesUseMondayBasedCalendarAndLocalClock() throws {
        let reference = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-28T14:00:00+08:00"))
        XCTAssertEqual(AIDeadlineMapping.referenceLabel(reference, calendar: calendar), "2026-11-28T14:00:00+08:00 (Saturday)")
        let days = zip(["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"],
                       ["一", "二", "三", "四", "五", "六", "天"])
        let monday = try XCTUnwrap(AITaskValidator.parseDate("2026-11-23", calendar: calendar))
        for (index, (en, zh)) in days.enumerated() {
            for (english, chinese, offset) in [("this", "本周", 0), ("next", "下周", 7)] {
                let expected = calendar.date(byAdding: .day, value: index + offset, to: monday)
                XCTAssertEqual(AIDeadlineMapping.date("\(english) \(en)", reference: reference, calendar: calendar), expected)
                XCTAssertEqual(AIDeadlineMapping.date("\(chinese)\(zh)", reference: reference, calendar: calendar), expected)
            }
        }
        let source = "下周一下午3点半提交。"
        let proposal = try XCTUnwrap(AITaskValidator.validate(.init(tasks: [draft(deadline: "下周一")]),
            source: source, referenceDate: reference, calendar: calendar).first)
        XCTAssertEqual(proposal.deadline, ISO8601DateFormatter().date(from: "2026-11-30T15:30:00+08:00"))
        XCTAssertEqual(proposal.deadlineText, "下周一下午3点半")
        XCTAssertEqual(AIDeadlineMapping.date("这周日", reference: reference, calendar: calendar),
                       AITaskValidator.parseDate("2026-11-29", calendar: calendar))
        XCTAssertEqual(AIDeadlineMapping.date("這週天", reference: reference, calendar: calendar),
                       AITaskValidator.parseDate("2026-11-29", calendar: calendar))
    }

    func testDeadlineClockGroundingInBothLanguages() throws {
        let cases: [(String, String, Int)] = [
            ("Due 2026-10-08 at 3:30 PM.", "2026-10-08", 8),
            ("明天下午3点半交。", "明天", 6)
        ]
        for (source, wording, day) in cases {
            let proposal = try XCTUnwrap(AITaskValidator.validate(.init(tasks: [draft(deadline: wording)]),
                source: source, referenceDate: now, calendar: calendar).first)
            let date = try XCTUnwrap(proposal.deadline)
            XCTAssertEqual(calendar.dateComponents([.day, .hour, .minute], from: date), DateComponents(day: day, hour: 15, minute: 30))
            XCTAssertTrue(source.contains(proposal.deadlineText))
        }
    }

    func testDeadlineAndSubjectAreNotInvented() throws {
        var input = draft(deadline: "", iso: "2026-10-08")
        input.subject = "化学"
        let proposal = try XCTUnwrap(AITaskValidator.validate(.init(tasks: [input]), source: "Finish the worksheet.",
            referenceDate: now, calendar: calendar, subjects: ["Mathematics"]).first)
        XCTAssertTrue(proposal.needsReview)
        XCTAssertNil(proposal.deadline)
        XCTAssertEqual(proposal.subject, "")
        XCTAssertEqual(AISubjectMapping.resolve("数学", options: ["Physics", "Mathematics"]), "Mathematics")
        XCTAssertEqual(AISubjectMapping.resolve("物理", options: ["Chemistry", "Physics"]), "Physics")
        XCTAssertNil(AISubjectMapping.resolve("物理", options: ["Ｐｈｙｓｉｃｓ", "Physics"]))
    }

    func testChatRecallQuotesOnlyRecentUserMessages() {
        let question = "What did I say before?"
        XCTAssertEqual(AIChatContext.questionWithRecall(question, history: []), question)
        let input = AIChatContext.questionWithRecall(question, history: [
            .init(role: .user, text: "Old message"),
            .init(role: .user, text: "化学\n实验"),
            .init(role: .assistant, text: "Not a user fact"),
            .init(role: .user, text: "Physics")
        ])
        XCTAssertTrue(input.contains(#"["化学\n实验","Physics"]"#))
        XCTAssertTrue(input.hasSuffix(question))
        XCTAssertFalse(input.contains("Old message"))
        XCTAssertFalse(input.contains("Not a user fact"))
    }

    func testDeadlineDoesNotDropTimeZoneOrPartialDate() throws {
        let iso = "2026-10-08T15:30:00+02:00"
        let proposal = try XCTUnwrap(AITaskValidator.validate(.init(tasks: [draft()]),
            source: "Due \(iso)", referenceDate: now, calendar: calendar).first)
        XCTAssertEqual(proposal.deadline, ISO8601DateFormatter().date(from: iso))
        XCTAssertNil(AIDeadlineMapping.evidence("2026-10-1", in: "Due 2026-10-10."))
        XCTAssertEqual(AIDeadlineMapping.evidence("tomorrow", in: "Due day after tomorrow."), "day after tomorrow")
        let ambiguous = try XCTUnwrap(AITaskValidator.validate(.init(tasks: [draft()]),
            source: "Due 2026-10-08 at 3pm CST", referenceDate: now, calendar: calendar).first)
        XCTAssertNil(ambiguous.deadline)
        XCTAssertTrue(ambiguous.needsReview)
    }

    func testContextCompactionAndConversationReload() async throws {
        let messages: [AIChatMessage] = (0..<18).map {
            .init(role: $0.isMultiple(of: 2) ? .user : .assistant, text: "Turn \($0) " + String(repeating: "字", count: 150))
        }
        let context = AIChatContext.compact(messages)
        XCTAssertEqual(context.recent.map(\.id), Array(messages.suffix(6)).map(\.id))
        XCTAssertTrue(context.earlier.contains("user: Turn 0 "))
        XCTAssertFalse(context.earlier.contains("Turn 17 "))
        // Compaction only changes the request; the stored transcript remains intact.
        #if os(macOS)
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("Planora-Chat-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let disk = AIChatDisk(root: root)
        try await disk.save([AIChatThread(messages: messages)], revision: 2)
        try await disk.save([], revision: 1)
        let threads = try await AIChatDisk(root: root).load()
        XCTAssertEqual(threads.first?.messages.map(\.text), messages.map(\.text))
        #endif
    }

    func testAnswerFallbackPreservesSavedTasksWhenHistoryOverflows() async throws {
        actor FallbackRuntime: LocalAIRuntime {
            var state: AIRuntimeState = .ready
            var calls: [AIRequest] = []
            func load(model: InstalledAIModel) async throws {}
            func unload() async {}
            func generate(request: AIRequest) async throws -> String {
                calls.append(request)
                if calls.count <= 2 { throw LocalAIError.contextTooLong }
                return "Weekly Quiz 8 covers Chapter 6."
            }
            func recordedCalls() -> [AIRequest] { calls }
        }
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("Planora-Fallback-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = LocalAIStorage(root: root)
        let source = root.appendingPathComponent("src")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let dummy = Data("{}".utf8)
        try dummy.write(to: source.appendingPathComponent("config.json"))
        let digest = SHA256.hash(data: dummy).map { String(format: "%02x", $0) }.joined()
        let manifest = LocalAIModelManifest(
            id: "test-fallback", displayName: "Test", version: "1.0", parameterCount: "1B", quantization: "4-bit",
            minimumMemoryGB: 8, recommendedMemoryGB: 8, capabilities: AIModelCapabilities(),
            files: [.init(path: "config.json", downloadURL: URL(string: "https://example.com/config.json")!, size: Int64(dummy.count), sha256: digest)],
            license: "Apache-2.0", sourceURL: URL(string: "https://example.com")!
        )
        _ = try await storage.importModel(manifest, from: source) { _, _, _ in }
        let runtime = FallbackRuntime()
        let manager = LocalAIModelManager(storage: storage, models: [manifest], alternatives: [], runtime: runtime)
        await manager.refreshModels()
        let service = PlanoraIntelligence(manager: manager, runtime: runtime)
        let history: [AIChatMessage] = (0..<8).map {
            .init(role: $0.isMultiple(of: 2) ? .user : .assistant, text: "Old turn \($0)")
        }
        let context = #"{"now":"2026-11-29T10:00:00+08:00","tasks":[{"title":"Weekly Quiz 8","notes":"Chapter 6"}]}"#
        let reply = try await service.answer(question: "Weekly Quiz 8 范围是什么？", context: context, history: history)
        XCTAssertEqual(reply, "Weekly Quiz 8 covers Chapter 6.")
        let calls = await runtime.recordedCalls()
        XCTAssertEqual(calls.count, 3)
        XCTAssertTrue(calls[1].systemPrompt.contains("Saved tasks:"))
        XCTAssertTrue(calls[1].systemPrompt.contains("Chapter 6"))
        XCTAssertFalse(calls[1].systemPrompt.contains("Earlier conversation excerpts"))
        XCTAssertLessThanOrEqual(calls[1].history.count, 2)
        XCTAssertTrue(calls[2].systemPrompt.contains("Saved tasks:"))
        XCTAssertTrue(calls[2].systemPrompt.contains("Chapter 6"))
        XCTAssertTrue(calls[2].history.isEmpty)
        XCTAssertEqual(calls[2].input, "Weekly Quiz 8 范围是什么？")
    }

    func testDuplicateTaskRequiresExplicitReview() throws {
        let values = try AITaskValidator.validate(.init(tasks: [draft()]), source: "2026-10-08", referenceDate: now,
            calendar: calendar, existingTitles: ["algebra"])
        XCTAssertTrue(values[0].needsReview)
    }

    func testInvalidDatesAndOversizedDraftsRejected() throws {
        XCTAssertNil(AITaskValidator.parseDate("2026-02-30", calendar: calendar))
        var invalid = draft()
        invalid.type = "execute_shell"
        XCTAssertThrowsError(try AITaskValidator.validate(.init(tasks: [invalid]), source: "", referenceDate: now, calendar: calendar))
        XCTAssertThrowsError(try AITaskValidator.validate(.init(tasks: Array(repeating: draft(), count: 13)), source: "", referenceDate: now, calendar: calendar))
    }

    func testManualPriorityAlwaysWins() {
        let suggestion = AIPriorityEngine.suggest(deadline: now, type: "exam", remainingMinutes: 240,
            progress: 0, referenceDate: now, manualPriority: 0)
        XCTAssertEqual(suggestion.priority, 0)
    }

    func testSemanticSignalsNeedGroundingInSource() {
        XCTAssertEqual(AITaskValidator.groundedImportance("mandatory", source: "This is optional."), "normal")
        XCTAssertEqual(AITaskValidator.groundedImportance("optional", source: "Optional worksheet."), "optional")
        XCTAssertEqual(AITaskValidator.groundedImportance("mandatory", source: "You must submit this."), "mandatory")
    }

    func testPriorityAssessmentRejectsInventedEvidenceAndProtectsUrgency() {
        let regular = AIPriorityInput(taskID: UUID(), title: "Report", requirements: "You must submit the report.",
            type: "assignment", deadline: nil, minutes: 30, progress: 0, currentPriority: 0)
        let verified = AIPriorityAssessment(input: regular, model: .init(signal: .mandatory, evidence: "must submit"), now: now)
        XCTAssertEqual(verified.local.priority, 0)
        XCTAssertEqual(verified.recommendedPriority, 1)
        let invented = AIPriorityAssessment(input: regular, model: .init(signal: .mandatory, evidence: "final exam"), now: now)
        XCTAssertNil(invented.model)
        XCTAssertEqual(invented.recommendedPriority, invented.local.priority)
        let urgent = AIPriorityInput(taskID: UUID(), title: "Practice", requirements: "Optional practice.",
            type: "assignment", deadline: now.addingTimeInterval(86_400), minutes: 30, progress: 0, currentPriority: 0)
        let optional = AIPriorityAssessment(input: urgent, model: .init(signal: .optional, evidence: "Optional practice."), now: now)
        XCTAssertNotNil(optional.model)
        XCTAssertEqual(optional.recommendedPriority, 2)
    }

    func testTextImportBoundsAndEncoding() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("AI-Input-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let text = root.appendingPathComponent("notice.txt")
        try Data("Complete algebra exercises.".utf8).write(to: text)
        let result = try await AIInputImporter.read(text)
        XCTAssertEqual(result, "Complete algebra exercises.")
        try Data(repeating: 65, count: 12_001).write(to: text)
        do { _ = try await AIInputImporter.read(text); XCTFail("Oversized input must fail") }
        catch LocalAIError.contextTooLong { }
    }

    func testPlannerSplitsEffortAndRespectsCapacity() throws {
        let start = now.addingTimeInterval(3_600)
        let value = try AIPlanningEngine.propose(tasks: [task(minutes: 90)],
            availability: [.init(start: start, end: start.addingTimeInterval(7_200))],
            fixedSessions: [], constraint: .init(), referenceDate: now, calendar: calendar)
        XCTAssertEqual(value.sessions.count, 3)
        XCTAssertEqual(value.sessions.reduce(0) { $0 + $1.minutes }, 90)
        XCTAssertTrue(value.unscheduledTaskIDs.isEmpty)
    }

    func testPlannerReportsUnscheduledRatherThanGoingPastDeadline() throws {
        let start = now.addingTimeInterval(3_600)
        let source = task(minutes: 120, deadline: start.addingTimeInterval(1_800))
        let value = try AIPlanningEngine.propose(tasks: [source], availability: [.init(start: start, end: start.addingTimeInterval(7_200))],
            fixedSessions: [], constraint: .init(), referenceDate: now, calendar: calendar)
        XCTAssertEqual(value.sessions.reduce(0) { $0 + $1.minutes }, 30)
        XCTAssertEqual(value.unscheduledTaskIDs, [source.id])
    }

    func testPlannerDoesNotMoveManualPlannedTasks() throws {
        let start = now.addingTimeInterval(3_600)
        let value = try AIPlanningEngine.propose(tasks: [task(planned: start)], availability: [.init(start: start, end: start.addingTimeInterval(7_200))],
            fixedSessions: [], constraint: .init(), referenceDate: now, calendar: calendar)
        XCTAssertTrue(value.sessions.isEmpty)
    }

    func testPlannerAvoidsFixedSessions() throws {
        let start = now.addingTimeInterval(3_600)
        let fixed = AIStudySession(taskID: UUID(), start: start, minutes: 30)
        let value = try AIPlanningEngine.propose(tasks: [task(minutes: 30)], availability: [.init(start: start, end: start.addingTimeInterval(7_200))],
            fixedSessions: [fixed], constraint: .init(), referenceDate: now, calendar: calendar)
        XCTAssertEqual(value.sessions.first?.start, fixed.end)
    }

    func testReduceTodayCapsAtOneHour() throws {
        let start = now.addingTimeInterval(60)
        var constraint = AIPlanningConstraint()
        constraint.reduceTodayWorkload = true
        let value = try AIPlanningEngine.propose(tasks: [task(minutes: 120)], availability: [.init(start: start, end: start.addingTimeInterval(3_000))],
            fixedSessions: [], constraint: constraint, referenceDate: now, calendar: calendar)
        XCTAssertLessThanOrEqual(value.sessions.reduce(0) { $0 + $1.minutes }, 60)
    }

    func testUnsupportedAndOverlappingAvailabilityRejected() {
        let start = now.addingTimeInterval(3_600)
        var constraint = AIPlanningConstraint()
        constraint.unsupported = ["unknown"]
        XCTAssertThrowsError(try AIPlanningEngine.propose(tasks: [task()], availability: [], fixedSessions: [], constraint: constraint, referenceDate: now, calendar: calendar))
        let interval = AIAvailableInterval(start: start, end: start.addingTimeInterval(3_600))
        XCTAssertThrowsError(try AIPlanningEngine.propose(tasks: [task()], availability: [interval, interval], fixedSessions: [], constraint: .init(), referenceDate: now, calendar: calendar))
    }

    func testFreshTaskStateRequiredOnApply() throws {
        let original = task()
        let proposal = try AIPlanningEngine.propose(tasks: [original], availability: [], fixedSessions: [], constraint: .init(), referenceDate: now, calendar: calendar)
        XCTAssertThrowsError(try AIPlanningEngine.validate(proposal, currentTasks: [task(id: original.id, minutes: 120)], calendar: calendar))
        XCTAssertThrowsError(try AIPlanningEngine.validate(proposal, currentTasks: [original, original], calendar: calendar))
    }

    func testCreationRequiresReviewAndUsesExistingPersistence() throws {
        let container = try ModelContainer(for: Schema(PlanoraPersistence.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        var proposal = try AITaskValidator.validate(.init(tasks: [draft(deadline: "Friday")]), source: "Friday", referenceDate: now, calendar: calendar)[0]
        XCTAssertThrowsError(try AIProposalPersistence.create([proposal], courses: [], container: container))
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<PlanoraTask>()), 0)
        proposal.isReviewed = true
        try AIProposalPersistence.create([proposal], courses: [], container: container)
        let tasks = try container.mainContext.fetch(FetchDescriptor<PlanoraTask>())
        XCTAssertEqual(tasks.count, 1)
        XCTAssertEqual(tasks[0].estimatedMinutes, 60)
        XCTAssertNil(tasks[0].deadline)
    }

    func testCustomTypeRequiresReviewAndRoundTrips() throws {
        let old = #"{"tasks":[{"title":"Presentation","subject":"Mathematics","type":"custom","requirements":"","deadlineText":"","estimatedMinutes":30,"confidence":0.95}]}"#
        var draft = try XCTUnwrap(AITaskValidator.decode(old).tasks.first)
        XCTAssertNil(draft.customTypeName)
        draft.customTypeName = " Oral Presentation "
        var proposal = try XCTUnwrap(AITaskValidator.validate(.init(tasks: [draft]), source: "Oral Presentation",
            referenceDate: now, calendar: calendar).first)
        XCTAssertTrue(proposal.needsReview)
        XCTAssertFalse(proposal.warnings.isEmpty)
        XCTAssertEqual(proposal.customTypeName, "Oral Presentation")
        let container = try ModelContainer(for: Schema(PlanoraPersistence.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        XCTAssertThrowsError(try AIProposalPersistence.create([proposal], courses: [], container: container))
        proposal.isReviewed = true
        try AIProposalPersistence.create([proposal], courses: [], container: container)
        let task = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<PlanoraTask>()).first)
        XCTAssertEqual(task.typeTitle, "Oral Presentation")
        let backup = try TaskBackupCodec.json(for: [task])
        let restored = try XCTUnwrap(TaskBackupCodec.tasks(from: backup).first)
        XCTAssertEqual(restored.customTypeName, "Oral Presentation")
        task.type = .assignment
        XCTAssertNil(task.customTypeName)

        draft.type = "assignment"
        draft.confidence = 0.75
        let uncertain = try XCTUnwrap(AITaskValidator.validate(.init(tasks: [draft]), source: "",
            referenceDate: now, calendar: calendar).first)
        XCTAssertTrue(uncertain.needsReview)
        XCTAssertNil(uncertain.customTypeName)
    }

    func testContextContainsBoundedNotesWithoutDistantTasks() throws {
        let distant = task(deadline: now.addingTimeInterval(30 * 86_400))
        var near = task(deadline: now.addingTimeInterval(86_400))
        near.notes = "直线图像\n" + String(repeating: "字", count: 200)
        let value = AIContextBuilder.upcoming(tasks: [distant, near], now: now, calendar: calendar)
        XCTAssertEqual(value.map(\.id), [near.id])
        let text = AIContextBuilder.text(tasks: Array(repeating: near, count: 30), now: now, calendar: calendar)
        XCTAssertLessThanOrEqual(text.utf8.count, 4_000)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        let rows = try XCTUnwrap(payload["tasks"] as? [[String: String]])
        XCTAssertEqual(rows.first?["notes"], String(near.notes!.prefix(160)))
        XCTAssertTrue(rows.first?["deadline"]?.hasSuffix("+08:00") == true)
        let empty = AIContextBuilder.text(tasks: [distant, task()], now: now, calendar: calendar)
        XCTAssertFalse(empty.contains("\"notes\""))
    }

    func testSubjectMappingKeepsExactCourseNamesAndRejectsWrongLevels() {
        let options = ["Chinese First Language", "Business Studies", "Mathematics AA HL", "Physics HL", "English First Language"]
        for (input, output) in [("语文", options[0]), ("商科", options[1]), ("数学", options[2]), ("物理", options[3]),
                                ("英语", options[4]), ("物理 HL", options[3])] {
            XCTAssertEqual(AISubjectMapping.resolve(input, options: options), output)
        }
        XCTAssertNil(AISubjectMapping.resolve("物理", options: ["Physics HL", "Physics SL"]))
        XCTAssertNil(AISubjectMapping.resolve("Physics HL", options: ["Physics SL"]))
        XCTAssertNil(AISubjectMapping.resolve("数学 AA HL", options: ["Mathematics AI HL"]))
        XCTAssertNil(AISubjectMapping.resolve("物理", options: ["Physics Club"]))
        XCTAssertEqual(AISubjectMapping.resolve("Physics HL", options: ["Physics HL", "Physics SL"]), "Physics HL")
    }

    func testPlanningStoreRejectsChangedBaseline() async throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("AI-Planning-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let source = task(minutes: 30)
        let reference = Date()
        let start = reference.addingTimeInterval(3_600)
        let proposal = try AIPlanningEngine.propose(tasks: [source], availability: [.init(start: start, end: start.addingTimeInterval(3_600))],
            fixedSessions: [], constraint: .init(), referenceDate: reference, calendar: calendar)
        let store = AIPlanningStateStore(root: root)
        try await store.apply(proposal, currentTasks: [source], calendar: calendar)
        let saved = try await store.sessions()
        XCTAssertEqual(saved.count, 1)
        do { try await store.apply(proposal, currentTasks: [source], calendar: calendar); XCTFail("Changed baseline must fail") }
        catch AIOutputError.stalePlan { }
    }

    func testApplyPreservesSessionsOutsideSelectedRange() async throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("AI-Planning-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AIPlanningStateStore(root: root)
        let source = task(minutes: 60)
        let reference = Date()
        let start = reference.addingTimeInterval(3_600)
        let later = reference.addingTimeInterval(86_400)
        let original = try AIPlanningEngine.propose(tasks: [source], availability: [
            .init(start: start, end: start.addingTimeInterval(1_800)),
            .init(start: later, end: later.addingTimeInterval(1_800))
        ], fixedSessions: [], constraint: .init(), referenceDate: reference, calendar: calendar)
        try await store.apply(original, currentTasks: [source], calendar: calendar)
        let preserved = try XCTUnwrap(original.sessions.first { $0.start == later })
        let newStart = start.addingTimeInterval(3_600)
        var replacement = try AIPlanningEngine.propose(tasks: [source],
            availability: [.init(start: newStart, end: newStart.addingTimeInterval(1_800))],
            fixedSessions: [preserved], constraint: .init(), referenceDate: reference, calendar: calendar)
        replacement.priorAISessions = original.sessions
        replacement.replacementEnd = later
        try await store.apply(replacement, currentTasks: [source], calendar: calendar)
        let stored = try await store.sessions()
        XCTAssertEqual(stored, [preserved] + replacement.sessions)
    }

    #if os(macOS)
    func testVisionReadsSyntheticScreenshot() async throws {
        let image = NSImage(size: NSSize(width: 1_200, height: 220))
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 1_200, height: 220).fill()
        ("Mathematics: Complete algebra exercises." as NSString).draw(at: NSPoint(x: 40, y: 100), withAttributes: [
            .font: NSFont.systemFont(ofSize: 42), .foregroundColor: NSColor.black])
        image.unlockFocus()
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let result = try await AIInputImporter.readImage(data)
        XCTAssertTrue(result.localizedCaseInsensitiveContains("algebra"), result)
    }

    func testPDFTextImportUsesNativeTextExtraction() async throws {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 200))
        textView.string = "Physics revision due tomorrow."
        textView.font = NSFont.systemFont(ofSize: 24)
        let data = textView.dataWithPDF(inside: textView.bounds)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("AI-PDF-\(UUID()).pdf")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try await AIInputImporter.read(url)
        XCTAssertTrue(result.contains("Physics"), result)
    }

    func testAutomaticPriorityRejectsStaleAndUnsavedInputs() throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("AI-Priority-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = "PriorityMode-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let container = try ModelContainer(for: Schema(PlanoraPersistence.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let task = PlanoraTask(title: "Exam", subject: "Physics", type: .exam, deadline: Date().addingTimeInterval(86_400),
            hasDeadline: true, tracksProgress: true, progressState: .percentage(0), notes: "", importance: 0)
        let context = container.mainContext
        context.insert(task)
        try context.save()
        let state = AISmartPriorityState(root: root)
        let old = AIPriorityAssessment(input: AIPriorityInput(task: task), model: nil, now: Date())
        XCTAssertEqual(task.priority, .low)
        XCTAssertTrue(task.automaticHighPriority(at: Date().addingTimeInterval(60)))
        XCTAssertEqual(task.displayPriority, .low)
        XCTAssertEqual(task.priorityDisplayTitle, TaskPriority.low.title)

        task.notes = "Updated instructions."
        let updated = AIPriorityAssessment(input: AIPriorityInput(task: task), model: nil, now: Date())
        state.applyAutomatic(updated, task: task, context: context, defaults: defaults)
        XCTAssertEqual(task.priority, .low)
        XCTAssertTrue(context.hasChanges)
        try context.save()
        state.applyAutomatic(old, task: task, context: context, defaults: defaults)
        XCTAssertEqual(task.priority, .low)
        state.applyAutomatic(updated, task: task, context: context, defaults: defaults)
        XCTAssertEqual(task.priority, .high)
    }

    func testPriorityScannerIncludesExistingTasksAndSkipsOverrides() async throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("PriorityScan-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = "PriorityScan-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let container = try ModelContainer(for: Schema(PlanoraPersistence.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let items = ["Existing report", "Manual override", "Complete", "Archived", "Deleted"].map { title in
            PlanoraTask(title: title, subject: "Physics", type: .assignment, deadline: nil,
                hasDeadline: false, tracksProgress: true, progressState: .percentage(0),
                notes: "You must submit the assignment.", importance: 0)
        }
        items[0].createdDate = .distantPast
        items[2].setCompleted(true)
        items[3].archivedDate = Date()
        items[4].deletedDate = Date()
        items.forEach { context.insert($0) }
        try context.save()
        let state = AISmartPriorityState(root: root)
        state.markManual(items[1].id)
        var calls: [UUID] = []
        var version = "v5"
        let scanner = AISmartPriorityScanner(state: state, defaults: defaults, ready: { true }, modelVersion: { version }) { input in
            calls.append(input.taskID)
            return AIPriorityAssessment(input: input, model: .init(signal: .mandatory, evidence: "must submit"), now: Date())
        }
        defaults.set(AIPriorityMode.manual.rawValue, forKey: AIPriorityMode.storageKey)
        await scanner.scan(items, in: context)
        XCTAssertTrue(calls.isEmpty)
        defaults.set(AIPriorityMode.automatic.rawValue, forKey: AIPriorityMode.storageKey)
        await scanner.scan(items, in: context)
        await scanner.scan(items, in: context)
        XCTAssertEqual(calls, [items[0].id])
        XCTAssertEqual(items.map(\.priority), [.medium, .low, .low, .low, .low])
        XCTAssertEqual(scanner.assessment(for: items[0])?.model?.signal, .mandatory)
        version = "v7"
        XCTAssertNil(scanner.assessment(for: items[0]))
        await scanner.scan(items, in: context)
        XCTAssertEqual(calls, [items[0].id, items[0].id])
        XCTAssertEqual(items[1].priority, .low)
    }

    func testPriorityEvidenceAbstainsOnCompetingCues() {
        let source = "Physics worksheet is optional. Chemistry report is required."
        XCTAssertNil(AIPriorityEvidence.ground(.mandatory, in: source))
        XCTAssertNil(AIPriorityEvidence.ground(.optional, in: source))
        XCTAssertNil(AIPriorityEvidence.ground(.mandatory, in: "這不是必做題。"))
        XCTAssertEqual(AIPriorityEvidence.ground(.mandatory, in: "必须提交物理报告。")?.evidence, "必须提交物理报告")
        XCTAssertEqual(AIPriorityEvidence.ground(.mandatory, in: "You must submit this. It is not an optional exercise.")?.signal, .mandatory)
    }

    func testIntelligencePagesRenderAtExistingSheetSizes() async throws {
        let container = try ModelContainer(for: Schema(PlanoraPersistence.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let store = PlanoraStore(storage: .preview, loadSavedProfile: false)
        let localRoot = FileManager.default.temporaryDirectory.appendingPathComponent("ModelSettings-\(UUID())")
        defer { try? FileManager.default.removeItem(at: localRoot) }
        let manager = LocalAIModelManager(storage: LocalAIStorage(root: localRoot))
        let suite = "PriorityVisual-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(AIPriorityMode.manual.rawValue, forKey: AIPriorityMode.storageKey)
        defaults.set(false, forKey: LocalAIDownloadPolicy.parallelKey)
        defer { defaults.removePersistentDomain(forName: suite) }
        let item = PlanoraTask(title: "Physics Lab Report", subject: "Physics", type: .assignment,
            deadline: now.addingTimeInterval(86_400), hasDeadline: true,
            tracksProgress: true, progressState: .percentage(0), notes: "", importance: 1)
        let sample = task(minutes: 90)
        let plan = try AIPlanningEngine.propose(tasks: [sample], availability: [
            .init(start: now.addingTimeInterval(86_400), end: now.addingTimeInterval(93_600))
        ], fixedSessions: [], constraint: .init(), referenceDate: now, calendar: calendar)
        let chatDisk = AIChatDisk(root: localRoot.resolvingSymlinksInPath().appendingPathComponent("VisualChat"))
        try await chatDisk.save([AIChatThread(messages: [
            .init(role: .user, text: "怎么复习二次函数？"),
            .init(role: .assistant, text: "先从顶点式开始。试着把 y = x² − 4x + 3 配方，再用顶点和对称轴画图。")
        ])], revision: 1)
        let chat = AIChatSession(disk: chatDisk)
        await chat.load()
        let views: [(String, AnyView, NSSize, ColorScheme)] = [
            ("Ask AI - dark", AnyView(IntelligenceChatView(userName: "Taylor", session: chat, onClose: {}).modelContainer(container)),
             NSSize(width: 410, height: 620), .dark),
            ("Study Assistant - light", AnyView(IntelligenceChatView(session: chat).modelContainer(container)),
             NSSize(width: 880, height: 620), .light),
            ("Intelligence Create - light", AnyView(NavigationStack { IntelligenceCreateView(store: store) }.modelContainer(container)),
             NSSize(width: 680, height: 620), .light),
            ("Intelligence Planning - dark", AnyView(IntelligencePlanningView().modelContainer(container)),
             NSSize(width: 540, height: 480), .dark),
            ("Intelligence Plan Preview - light", AnyView(Form { IntelligencePlanPreview(proposal: plan) }.formStyle(.grouped)),
             NSSize(width: 540, height: 480), .light),
            ("Intelligence Model Settings - light", AnyView(IntelligenceSettingsView(manager: manager, showsPriorityMode: true)),
             NSSize(width: 500, height: 400), .light),
            ("Model Downloads Settings - light", AnyView(MacSoftwareUpdateSettings().defaultAppStorage(defaults)),
             NSSize(width: 620, height: 520), .light),
            ("Intelligence Priority - dark", AnyView(IntelligencePriorityControl(task: item)
                .padding(20).frame(maxHeight: .infinity, alignment: .top)
                .background(Color(nsColor: .windowBackgroundColor)).defaultAppStorage(defaults).modelContainer(container)),
             NSSize(width: 480, height: 200), .dark)
        ]
        for (name, root, size, scheme) in views {
            let view = NSHostingView(rootView: root.environment(\.colorScheme, scheme))
            view.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            view.frame = NSRect(origin: .zero, size: size)
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
            if name == "Intelligence Planning - dark", #available(macOS 27, *) {
                let picker = try XCTUnwrap(findModePicker(in: view))
                XCTAssertEqual(picker.segmentCount, 2)
                for segment in 0..<picker.segmentCount {
                    XCTAssertFalse(picker.label(forSegment: segment)?.isEmpty ?? true)
                    XCTAssertGreaterThan(picker.width(forSegment: segment), 0)
                }
            }
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            let attachment = XCTAttachment(data: try XCTUnwrap(image.representation(using: .png, properties: [:])), uniformTypeIdentifier: "public.png")
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    private func findModePicker(in view: NSView) -> NSSegmentedControl? {
        if let picker = view as? NSSegmentedControl { return picker }
        return view.subviews.lazy.compactMap { self.findModePicker(in: $0) }.first
    }

    func testAutomaticPriorityHonorsManualModeAndPerTaskOverride() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("PriorityMode-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = "PriorityMode-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let state = AISmartPriorityState(root: root)
        let container = try ModelContainer(for: Schema(PlanoraPersistence.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let task = PlanoraTask(title: "Report", subject: "Physics", type: .assignment, deadline: nil,
            hasDeadline: false, tracksProgress: true, progressState: .percentage(0),
            notes: "You must submit the report.", importance: 0)
        task.estimatedMinutes = 30
        container.mainContext.insert(task)
        try container.mainContext.save()
        XCTAssertTrue(state.followsAutomatic(task, defaults: defaults))
        let assessment = AIPriorityAssessment(input: AIPriorityInput(task: task),
            model: .init(signal: .mandatory, evidence: "must submit"), now: Date())
        defaults.set(AIPriorityMode.manual.rawValue, forKey: AIPriorityMode.storageKey)
        state.applyAutomatic(assessment, task: task, context: container.mainContext, defaults: defaults)
        XCTAssertEqual(task.importance, 0)
        defaults.set(AIPriorityMode.automatic.rawValue, forKey: AIPriorityMode.storageKey)
        state.markManual(task.id)
        state.applyAutomatic(assessment, task: task, context: container.mainContext, defaults: defaults)
        XCTAssertEqual(task.importance, 0)
        XCTAssertFalse(AISmartPriorityState(root: root).followsAutomatic(task, defaults: defaults))
        state.enableAutomatic(task)
        state.applyAutomatic(assessment, task: task, context: container.mainContext, defaults: defaults)
        XCTAssertEqual(task.importance, 1)
        XCTAssertTrue(state.followsAutomatic(task, defaults: defaults))
    }
    #endif
}

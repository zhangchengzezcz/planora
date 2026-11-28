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
        let values = try AITaskValidator.validate(.init(tasks: [draft(deadline: "next Friday")]), source: "Due next Friday",
            referenceDate: now, calendar: calendar)
        XCTAssertNil(values[0].deadline)
        XCTAssertTrue(values[0].needsReview)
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
        var proposal = try AITaskValidator.validate(.init(tasks: [draft(deadline: "next Friday")]), source: "next Friday", referenceDate: now, calendar: calendar)[0]
        XCTAssertThrowsError(try AIProposalPersistence.create([proposal], courses: [], container: container))
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<PlanoraTask>()), 0)
        proposal.isReviewed = true
        try AIProposalPersistence.create([proposal], courses: [], container: container)
        let tasks = try container.mainContext.fetch(FetchDescriptor<PlanoraTask>())
        XCTAssertEqual(tasks.count, 1)
        XCTAssertEqual(tasks[0].estimatedMinutes, 60)
        XCTAssertNil(tasks[0].deadline)
    }

    func testContextDoesNotContainNotesOrDistantTasks() {
        let distant = task(deadline: now.addingTimeInterval(30 * 86_400))
        let near = task(deadline: now.addingTimeInterval(86_400))
        let value = AIContextBuilder.upcoming(tasks: [distant, near], now: now, calendar: calendar)
        XCTAssertEqual(value.map(\.id), [near.id])
        XCTAssertFalse(AIContextBuilder.text(tasks: value, now: now, calendar: calendar).contains("requirements"))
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
        let scanner = AISmartPriorityScanner(state: state, defaults: defaults, ready: { true }) { input in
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
        let views: [(String, AnyView, NSSize, ColorScheme)] = [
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

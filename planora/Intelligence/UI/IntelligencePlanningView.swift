#if os(macOS)
import SwiftUI
import SwiftData

@MainActor
enum AIPlanningSnapshot {
    static func tasks(_ tasks: [PlanoraTask]) -> [AIPlanningTask] {
        tasks.filter { !$0.isDeleted && !$0.isArchived && !$0.isCompleted }.map {
            AIPlanningTask(id: $0.id, title: $0.title, subject: $0.subject, type: $0.typeRawValue,
                deadline: $0.hasDeadline ? $0.deadline : nil, plannedDate: $0.plannedDate,
                priority: $0.importance, estimatedMinutes: $0.estimatedMinutes,
                progress: min(1, max(0, $0.progressFraction)))
        }
    }
}

struct IntelligencePlanningControl: View {
    let tasks: [PlanoraTask]
    var todayOnly = false
    @Binding var hasSessions: Bool
    @State private var showsWorkspace = false
    @State private var sessions: [AIStudySession] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(IntelligenceSettingsView.title("Optimize", "优化计划"), systemImage: "sparkles") { showsWorkspace = true }
            ForEach(visibleSessions) { session in
                if let task = tasks.first(where: { $0.id == session.taskID }) {
                    HStack {
                        Text(task.title).lineLimit(2)
                        Spacer(minLength: 12)
                        Text(session.start.formatted(.dateTime.weekday().hour().minute()))
                        Text(PlanoraDurationFormatter.text(minutes: session.minutes)).monospacedDigit()
                    }.font(.callout)
                }
            }
        }
        .task { await refresh() }
        .sheet(isPresented: $showsWorkspace, onDismiss: { Task { await refresh() } }) {
            IntelligencePlanningView().frame(minWidth: 540, idealWidth: 680, minHeight: 480, idealHeight: 640)
        }
    }

    private var visibleSessions: [AIStudySession] {
        let now = Date(), calendar = Calendar.current
        let end = calendar.date(byAdding: .day, value: 7, to: now) ?? now
        return sessions.filter { session in
            let matches = todayOnly ? calendar.isDateInToday(session.start) : session.start >= calendar.startOfDay(for: now) && session.start < end
            return matches && tasks.contains(where: { $0.id == session.taskID && !$0.isDeleted && !$0.isArchived && !$0.isCompleted })
        }.sorted { $0.start < $1.start }
    }

    private func refresh() async {
        sessions = (try? await AIPlanningStateStore.shared.sessions()) ?? []
        hasSessions = !visibleSessions.isEmpty
    }
}

struct IntelligencePlanningView: View {
    var isWorkspace = false
    var store: PlanoraStore?
    @Query private var tasks: [PlanoraTask]
    @Environment(\.dismiss) private var dismiss
    @State private var tab = Workspace.planning
    @State private var request = ""
    @State private var question = ""
    @State private var answer = ""
    @State private var errorMessage: String?
    @State private var operation: Task<Void, Never>?
    @State private var activity: Activity?
    @State private var proposal: AIPlanProposal?
    @State private var startHour = 18
    @State private var dailyMinutes = 120
    @State private var showsModels = false
    @State private var showsIntake = false
    private var t: (String, String) -> String { IntelligenceSettingsView.title }
    private var isBusy: Bool { activity != nil }
    private enum Workspace: CaseIterable { case planning, assistant }
    private enum Activity { case planning, applying, answering }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                MacModePicker(selection: $tab, values: Workspace.allCases, title: t("Intelligence View", "智能功能"),
                    label: { $0 == .planning ? t("Planning", "计划") : t("Study Assistant", "学习助手") },
                    symbol: { $0 == .planning ? "calendar" : "bubble.left" }, showsLabels: true)
                    .padding(.top, 14).padding(.bottom, 4).disabled(isBusy)
                Form {
                    if tab == .planning {
                        Section(t("Availability", "可用时间")) {
                            Stepper(value: $startHour, in: 0...23) {
                                LabeledContent(t("Start Time", "开始时间"), value: formattedStartHour)
                            }
                            Stepper(value: $dailyMinutes, in: 30...360, step: 30) {
                                LabeledContent(t("Daily Study Time", "每日学习时间"),
                                    value: PlanoraDurationFormatter.text(minutes: dailyMinutes))
                            }
                        }.disabled(isBusy)
                        Section(t("Planning Request", "计划调整要求")) {
                            TextField(t("Optional", "选填"), text: $request, axis: .vertical)
                                .lineLimit(2...4).accessibilityLabel(t("Planning Request", "计划调整要求"))
                            if request.utf8.count > 2_000 {
                                IntelligenceFeedback(message: t("Shorten your request before previewing the plan.", "请缩短要求后再预览计划。"))
                            }
                        }.disabled(isBusy)
                        if let proposal {
                            IntelligencePlanPreview(proposal: proposal)
                        }
                    } else {
                        Section(t("Question", "问题")) {
                            TextField(t("Ask About Your Upcoming Tasks", "询问近期任务与学习安排"), text: $question, axis: .vertical).lineLimit(3...6)
                                .disabled(isBusy)
                            if question.utf8.count > 4_000 {
                                IntelligenceFeedback(message: t("Shorten your question before sending it.", "请缩短问题后再发送。"))
                            }
                        }
                        if !answer.isEmpty { Section(t("Answer", "回复")) { Text(answer).textSelection(.enabled) } }
                    }
                    if let errorMessage { Section { IntelligenceFeedback(message: errorMessage, isError: true) } }
                }.formStyle(.grouped)
                IntelligenceSheetActions {
                    if store != nil {
                        Button(t("Extract Tasks…", "提取任务…"), systemImage: "doc.text") { showsIntake = true }
                            .disabled(isBusy)
                    }
                    Button(t("Local Model…", "本地模型…"), systemImage: "cpu") { showsModels = true }
                        .disabled(isBusy)
                } trailing: {
                    if let activity {
                        IntelligenceActivityRow(title: activityTitle(activity),
                            cancel: activity == .applying ? nil : { operation?.cancel() })
                    } else if tab == .planning {
                        if let proposal, !proposal.sessions.isEmpty {
                            Button(t("Refresh Preview", "刷新预览"), systemImage: "arrow.clockwise") { generate() }
                            Button(t("Apply Plan", "应用计划")) { apply() }
                                .buttonStyle(.borderedProminent)
                        } else {
                            Button(t("Preview Plan", "预览计划"), systemImage: "sparkles") { generate() }
                                .buttonStyle(.borderedProminent).disabled(request.utf8.count > 2_000)
                        }
                    } else {
                        if !answer.isEmpty {
                            Button(t("Use Question in Plan", "用于计划调整"), systemImage: "calendar") {
                                request = question
                                tab = .planning
                            }
                        }
                        Button(t("Ask", "提问"), systemImage: "paperplane") { ask() }
                            .buttonStyle(.borderedProminent)
                            .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || question.utf8.count > 4_000)
                    }
                }
            }
            .navigationTitle("Planora Intelligence")
            .toolbar {
                if !isWorkspace {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(String(localized: "Done")) { dismiss() }.disabled(activity == .applying)
                    }
                }
            }
        }
        .onChange(of: request) { proposal = nil }
        .onChange(of: startHour) { proposal = nil }
        .onChange(of: dailyMinutes) { proposal = nil }
        .onChange(of: tab) { errorMessage = nil }
        .onChange(of: question) { answer = ""; errorMessage = nil }
        .interactiveDismissDisabled(activity == .applying)
        .onDisappear { if activity != .applying { operation?.cancel() } }
        .sheet(isPresented: $showsModels) { IntelligenceModelSheet() }
        .sheet(isPresented: $showsIntake) {
            if let store {
                NavigationStack {
                    IntelligenceCreateView(store: store) { showsIntake = false }
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(String(localized: "Cancel")) { showsIntake = false }
                            }
                        }
                }
                .frame(minWidth: 640, idealWidth: 740, minHeight: 560, idealHeight: 660)
            }
        }
    }

    private var formattedStartHour: String {
        let calendar = Calendar.current
        return calendar.date(from: DateComponents(year: 2000, month: 1, day: 1, hour: startHour))?
            .formatted(date: .omitted, time: .shortened) ?? "\(startHour):00"
    }

    private func activityTitle(_ activity: Activity) -> String {
        switch activity {
        case .planning: t("Preparing plan…", "正在生成计划…")
        case .applying: t("Applying plan…", "正在应用计划…")
        case .answering: t("Preparing answer…", "正在生成答复…")
        }
    }

    private func generate() {
        guard !isBusy, request.utf8.count <= 2_000 else { return }
        activity = .planning
        errorMessage = nil
        proposal = nil
        let now = Date(), calendar = Calendar.current
        let snapshot = AIContextBuilder.upcoming(tasks: AIPlanningSnapshot.tasks(tasks), now: now, calendar: calendar)
        operation = Task {
            defer { activity = nil; operation = nil }
            do {
                let constraint = request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? AIPlanningConstraint() : try await PlanoraIntelligence.shared.planningConstraint(request)
                guard constraint.unsupported.isEmpty else {
                    errorMessage = t("Unsupported constraints: ", "暂不支持的限制：") + constraint.unsupported.joined(separator: "; ")
                    return
                }
                var intervals: [AIAvailableInterval] = []
                for offset in 0..<7 {
                    guard let day = calendar.date(byAdding: .day, value: offset, to: now),
                          let start = calendar.date(bySettingHour: startHour, minute: 0, second: 0, of: day),
                          let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)),
                          calendar.isDate(start, inSameDayAs: day) else { continue }
                    let end = min(start.addingTimeInterval(Double(dailyMinutes) * 60), nextDay)
                    let manualMinutes = snapshot.filter { $0.plannedDate.map({ calendar.isDate($0, inSameDayAs: day) }) ?? false }
                        .reduce(0) { $0 + Int(ceil(Double(max(30, $1.estimatedMinutes)) * (1 - $1.progress))) }
                    let availableStart = max(start, now).addingTimeInterval(Double(manualMinutes) * 60)
                    if end > availableStart { intervals.append(.init(start: availableStart, end: end)) }
                }
                // Reserve manual day-level workload; preserve unrelated timed sessions.
                let selectedIDs = Set(snapshot.map(\.id))
                let previous = try await AIPlanningStateStore.shared.sessions()
                let activeIDs = Set(AIPlanningSnapshot.tasks(tasks).map(\.id))
                let fixed = previous.filter { $0.end > now && activeIDs.contains($0.taskID) && !selectedIDs.contains($0.taskID) }
                var value = try await PlanoraIntelligence.shared.createPlan(tasks: snapshot, availability: intervals, fixedSessions: fixed,
                    constraint: constraint, referenceDate: now, calendar: calendar)
                value.priorAISessions = previous
                try Task.checkCancellation()
                proposal = value
            } catch { if !(error is CancellationError) { errorMessage = error.localizedDescription } }
        }
    }

    private func apply() {
        guard !isBusy, let proposal, !proposal.sessions.isEmpty else { return }
        activity = .applying
        errorMessage = nil
        let current = AIContextBuilder.upcoming(tasks: AIPlanningSnapshot.tasks(tasks), now: proposal.referenceDate, calendar: .current)
        operation = Task {
            defer { activity = nil; operation = nil }
            do {
                try await AIPlanningStateStore.shared.apply(proposal, currentTasks: current, calendar: .current)
                dismiss()
            } catch { errorMessage = error.localizedDescription }
        }
    }

    private func ask() {
        guard !isBusy, question.utf8.count <= 4_000,
              !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        activity = .answering
        errorMessage = nil
        answer = ""
        let context = AIContextBuilder.text(tasks: AIPlanningSnapshot.tasks(tasks), now: Date(), calendar: .current)
        operation = Task {
            defer { activity = nil; operation = nil }
            do {
                let value = try await PlanoraIntelligence.shared.answer(question: question, context: context)
                try Task.checkCancellation()
                answer = value
            } catch { if !(error is CancellationError) { errorMessage = error.localizedDescription } }
        }
    }
}

struct IntelligencePlanPreview: View {
    let proposal: AIPlanProposal
    @Environment(\.calendar) private var calendar
    private var t: (String, String) -> String { IntelligenceSettingsView.title }

    var body: some View {
        Section(t("Plan Preview", "计划预览")) {
            if proposal.sessions.isEmpty {
                Label(t("No Additional Sessions", "没有新增时段"), systemImage: "calendar")
                    .foregroundStyle(.secondary)
            } else {
                LabeledContent(t("Total Study Time", "预计学习总时长"),
                    value: PlanoraDurationFormatter.text(minutes: proposal.sessions.reduce(0) { $0 + $1.minutes }))
            }
        }
        ForEach(days, id: \.key) { day in
            Section(day.key.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())) {
                ForEach(day.value) { session in
                    LabeledContent {
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(session.start...session.end)
                            Text(PlanoraDurationFormatter.text(minutes: session.minutes)).foregroundStyle(.secondary)
                        }
                        .font(.callout).monospacedDigit()
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            if let task = proposal.sourceTasks.first(where: { $0.id == session.taskID }) {
                                Text(task.title).fixedSize(horizontal: false, vertical: true)
                                if !task.subject.isEmpty {
                                    Text(task.subject).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        if !proposal.unscheduledTaskIDs.isEmpty {
            Section(t("Insufficient Time", "时间不足")) {
                ForEach(proposal.unscheduledTaskIDs, id: \.self) { id in
                    if let task = proposal.sourceTasks.first(where: { $0.id == id }) {
                        IntelligenceFeedback(message: task.title)
                    }
                }
            }
        }
    }

    private var days: [(key: Date, value: [AIStudySession])] {
        Dictionary(grouping: proposal.sessions.sorted { $0.start < $1.start }) { calendar.startOfDay(for: $0.start) }
            .sorted { $0.key < $1.key }
    }
}
#endif

#if os(macOS)
import SwiftUI
import SwiftData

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

struct PlanoraAIWorkspaceView: View {
    private enum Mode { case assistant, planning }

    var store: PlanoraStore
    @State private var session: AIChatSession
    @State private var manager = LocalAIModelManager.shared
    @State private var backendStore = AIBackendStore.shared
    @State private var mode: Mode = .assistant
    @State private var isDrawerExpanded = true
    @State private var sidebarSearch = ""
    @State private var hoveredThreadID: UUID?
    @State private var renamingThread: AIChatThread?
    @State private var renameDraft = ""
    @State private var showsModels = false
    @State private var showsIntake = false
    @Environment(\.colorScheme) private var colorScheme
    private let t = IntelligenceSettingsView.title

    private var activeModel: InstalledAIModel? {
        manager.modelForRequest(needsEnhancedUnderstanding: true)
    }

    private func acceptPendingResearch() {
        guard let request = MacAIResearchRoute.takePending() else { return }
        mode = .assistant
        Task { @MainActor in
            if !session.ready { await session.load() }
            session.researchTask(request)
        }
    }

    init(store: PlanoraStore, session: AIChatSession? = nil) {
        self.store = store
        _session = State(initialValue: session ?? .shared)
    }

    private var isDark: Bool { colorScheme == .dark }
    private var subtleDivider: Color {
        isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.08)
    }

    var body: some View {
        HStack(spacing: 0) {
            if isDrawerExpanded {
                aiDrawer
                Divider().overlay(subtleDivider)
            }
            detailPane
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { PlanoraSiriWorkspaceBackground().ignoresSafeArea() }
        .task {
            await session.load()
            if manager.installedModels.isEmpty { await manager.refreshModels() }
            acceptPendingResearch()
        }
        .onReceive(NotificationCenter.default.publisher(for: MacAIResearchRoute.notification)) { _ in
            acceptPendingResearch()
        }
        .sheet(isPresented: $showsModels) { IntelligenceModelSheet() }
        .sheet(isPresented: $showsIntake) {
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
        .alert(
            t("Rename Conversation", "重命名对话"),
            isPresented: Binding(get: { renamingThread != nil }, set: { if !$0 { renamingThread = nil } }),
            presenting: renamingThread
        ) { thread in
            TextField(t("Title", "对话名称"), text: $renameDraft)
            Button(t("Save", "保存")) {
                session.rename(thread.id, title: renameDraft)
                renamingThread = nil
            }
            Button(String(localized: "Cancel"), role: .cancel) { renamingThread = nil }
        }
    }

    // MARK: - Layer 2: Unified Planora AI Drawer (Tools + Conversations)

    private var filteredThreads: [AIChatThread] {
        let query = sidebarSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return session.threads }
        return session.threads.filter { thread in
            if (thread.title ?? "").lowercased().contains(query) { return true }
            return thread.messages.contains { $0.text.lowercased().contains(query) }
        }
    }

    private var groupedThreads: [(label: String, items: [AIChatThread])] {
        let cal = Calendar.current
        let now = Date()
        let weekAgo = cal.date(byAdding: .day, value: -7, to: now) ?? now
        var today: [AIChatThread] = []
        var recent: [AIChatThread] = []
        var earlier: [AIChatThread] = []
        for thread in filteredThreads {
            if cal.isDateInToday(thread.updatedAt) {
                today.append(thread)
            } else if thread.updatedAt >= weekAgo {
                recent.append(thread)
            } else {
                earlier.append(thread)
            }
        }
        var groups: [(String, [AIChatThread])] = []
        if !today.isEmpty { groups.append((t("Today", "今天"), today)) }
        if !recent.isEmpty { groups.append((t("Previous 7 Days", "最近 7 天"), recent)) }
        if !earlier.isEmpty { groups.append((t("Earlier", "更早"), earlier)) }
        return groups
    }

    private var aiDrawer: some View {
        return VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 2) {
                drawerNavRow(
                    title: t("New Chat", "新聊天"),
                    symbol: "square.and.pencil",
                    isSelected: mode == .assistant && session.currentID == nil
                ) {
                    mode = .assistant
                    session.select(nil)
                }
                drawerNavRow(
                    title: t("Smart Schedule", "智能规划"),
                    symbol: "calendar.badge.clock",
                    isSelected: mode == .planning
                ) {
                    mode = .planning
                }
                drawerNavRow(
                    title: t("Extract Tasks…", "提取任务…"),
                    symbol: "doc.text.magnifyingglass",
                    isSelected: false
                ) {
                    showsIntake = true
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 10)
            .padding(.bottom, 8)

            Divider().overlay(subtleDivider).padding(.horizontal, 12)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                TextField(t("Search chats…", "搜索对话…"), text: $sidebarSearch)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                if !sidebarSearch.isEmpty {
                    Button { sidebarSearch = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.055),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 6)

            if filteredThreads.isEmpty {
                VStack(spacing: 4) {
                    Text(sidebarSearch.isEmpty ? t("No conversations yet", "暂无历史对话") : t("No matching chats", "未找到相关对话"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(groupedThreads, id: \.label) { group in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.label)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.top, 4)
                                    .padding(.bottom, 2)
                                ForEach(group.items) { thread in
                                    drawerThreadRow(thread)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                }
            }

            Divider().overlay(subtleDivider)

            Button { showsModels = true } label: {
                let info = backendStore.activeTitleParts(installedLocal: activeModel)
                HStack(spacing: 8) {
                    Circle()
                        .fill(info.isReady ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text(info.name)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    isDark ? Color.white.opacity(0.06) : Color.black.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(t("Model & API Settings", "本地模型与外部 API 设置"))
        }
        .frame(width: 232)
        .background(isDark ? Color.black.opacity(0.28) : Color(nsColor: .controlBackgroundColor).opacity(0.75))
    }

    private var shortModelName: String {
        guard let name = activeModel?.manifest.displayName else {
            return t("Install Local Model…", "安装本地模型…")
        }
        if let open = name.firstIndex(of: "(") {
            return name[..<open].trimmingCharacters(in: .whitespaces)
        }
        return name
    }

    private func drawerNavRow(title: String, symbol: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        let isDark = colorScheme == .dark
        return Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .frame(width: 18, alignment: .center)
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(isDark ? 0.20 : 0.12) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func drawerThreadRow(_ thread: AIChatThread) -> some View {
        let isSelected = mode == .assistant && session.currentID == thread.id
        let isHovered = hoveredThreadID == thread.id
        let isDark = colorScheme == .dark
        return HStack(spacing: 4) {
            Button {
                session.select(thread.id)
                mode = .assistant
            } label: {
                Text(thread.title ?? t("New Chat", "新聊天"))
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isHovered {
                Menu {
                    Button(t("Rename…", "重命名…"), systemImage: "pencil") {
                        renameDraft = thread.title ?? ""
                        renamingThread = thread
                    }
                    Divider()
                    Button(t("Delete Conversation", "删除对话"), systemImage: "trash", role: .destructive) {
                        session.delete(thread.id)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(t("Conversation Actions", "对话操作"))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.primary.opacity(isDark ? 0.12 : 0.08)
                      : (isHovered ? Color.primary.opacity(isDark ? 0.06 : 0.04) : .clear))
        )
        .onHover { hovering in
            if hovering { hoveredThreadID = thread.id }
            else if hoveredThreadID == thread.id { hoveredThreadID = nil }
        }
        .contextMenu {
            Button(t("Rename…", "重命名…"), systemImage: "pencil") {
                renameDraft = thread.title ?? ""
                renamingThread = thread
            }
            Divider()
            Button(t("Delete Conversation", "删除对话"), systemImage: "trash", role: .destructive) {
                session.delete(thread.id)
            }
        }
    }

    // MARK: - Layer 3: Main Canvas

    @ViewBuilder
    private var detailPane: some View {
        switch mode {
        case .assistant:
            IntelligenceChatView(
                userName: store.userName,
                session: session,
                workspaceDrawerToggle: {
                    withAnimation(.snappy(duration: 0.2)) { isDrawerExpanded.toggle() }
                },
                isDrawerExpanded: isDrawerExpanded,
                onSwitchToPlanning: {
                    withAnimation(.snappy(duration: 0.2)) { mode = .planning }
                }
            )
        case .planning:
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) { isDrawerExpanded.toggle() }
                    } label: {
                        Image(systemName: "sidebar.left")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(isDark ? Color.white : Color.primary)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: Circle())
                    .help(isDrawerExpanded ? t("Hide AI Sidebar", "隐藏 AI 侧栏") : t("Show AI Sidebar", "显示 AI 侧栏"))
                    .accessibilityLabel(isDrawerExpanded ? t("Hide AI Sidebar", "隐藏 AI 侧栏") : t("Show AI Sidebar", "显示 AI 侧栏"))

                    Text(t("Smart Schedule", "智能规划"))
                        .font(.headline)
                        .foregroundStyle(isDark ? Color.white : Color.primary)
                        .lineLimit(1)
                    Spacer()

                    if !isDrawerExpanded {
                        Button {
                            withAnimation(.snappy(duration: 0.2)) { mode = .assistant }
                        } label: {
                            Label(t("Study Assistant", "学习助手"), systemImage: "bubble.left.and.text.bubble.right")
                                .font(.system(size: 12, weight: .medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: Capsule())
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                Divider().overlay(subtleDivider)

                IntelligencePlanningView(isWorkspace: true, store: store)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct IntelligencePlanningView: View {
    var isWorkspace = false
    var store: PlanoraStore?
    @Query private var tasks: [PlanoraTask]
    @Environment(\.dismiss) private var dismiss
    @State private var request = ""
    @State private var errorMessage: String?
    @State private var operation: Task<Void, Never>?
    @State private var activity: Activity?
    @State private var proposal: AIPlanProposal?
    @State private var startTime = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var dailyMinutes = 120
    @State private var days = 7
    @State private var applied = false
    @State private var showsModels = false
    @State private var showsIntake = false
    private var t: (String, String) -> String { IntelligenceSettingsView.title }
    private var isBusy: Bool { activity != nil }
    private enum Activity { case planning, applying }

    var body: some View {
        Group {
            if isWorkspace {
                planningContent
            } else {
                NavigationStack {
                    planningContent
                        .navigationTitle(t("Smart Schedule", "智能规划"))
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(String(localized: "Done")) { dismiss() }.disabled(activity == .applying)
                            }
                        }
                }
            }
        }
        .onChange(of: request) { proposal = nil }
        .onChange(of: startTime) { proposal = nil }
        .onChange(of: days) { proposal = nil }
        .onChange(of: dailyMinutes) { proposal = nil }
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

    private var planningContent: some View {
        VStack(spacing: 0) {
            Form {
                Section(t("Schedule", "安排范围")) {
                    LabeledContent(t("Available Tasks", "可安排任务"), value: "\(candidateTasks.count)")
                    Picker(t("Plan For", "安排时段"), selection: $days) {
                        Text(t("Today", "今天")).tag(1)
                        Text(t("Next 7 Days", "未来 7 天")).tag(7)
                    }.pickerStyle(.segmented)
                    DatePicker(t("Study Starts At", "每日可开始时间"), selection: $startTime, displayedComponents: .hourAndMinute)
                    Stepper(value: $dailyMinutes, in: 30...360, step: 30) {
                        LabeledContent(t("Time Available Each Day", "每日可用时长"),
                            value: PlanoraDurationFormatter.text(minutes: dailyMinutes))
                    }
                }.disabled(isBusy)
                DisclosureGroup(t("Additional Constraints", "其他限制")) {
                    TextField(t("Example: keep Sunday free", "例如：周日不安排"), text: $request, axis: .vertical)
                        .lineLimit(2...4).accessibilityLabel(t("Planning Request", "计划调整要求"))
                    if request.utf8.count > 2_000 {
                        IntelligenceFeedback(message: t("Shorten your request before previewing the plan.", "请缩短要求后再预览计划。"))
                    }
                }.disabled(isBusy)
                if let proposal {
                    IntelligencePlanPreview(proposal: proposal)
                }
                if applied { Label(t("Plan Applied", "已应用计划"), systemImage: "checkmark.circle") }
                if let errorMessage { Section { IntelligenceFeedback(message: errorMessage, isError: true) } }
            }.formStyle(.grouped)
            IntelligenceSheetActions {
                if isWorkspace {
                    Label(t("On-device · \(candidateTasks.count) tasks available", "本机规划 · \(candidateTasks.count) 项可安排任务"),
                          systemImage: "lock.shield")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    if store != nil {
                        Button(t("Extract Tasks…", "提取任务…"), systemImage: "doc.text") { showsIntake = true }
                            .disabled(isBusy)
                    }
                    Button(t("Local Model…", "本地模型…"), systemImage: "cpu") { showsModels = true }
                        .disabled(isBusy)
                }
            } trailing: {
                if let activity {
                    IntelligenceActivityRow(title: activityTitle(activity),
                        cancel: activity == .applying ? nil : { operation?.cancel() })
                } else {
                    if let proposal, !proposal.sessions.isEmpty {
                        Button(t("Refresh Preview", "刷新预览"), systemImage: "arrow.clockwise") { generate() }
                        Button(t("Apply Plan", "应用计划")) { apply() }
                            .buttonStyle(.borderedProminent)
                    } else {
                        Button(t("Preview Plan", "预览计划"), systemImage: "sparkles") { generate() }
                            .buttonStyle(.borderedProminent).disabled(request.utf8.count > 2_000 || candidateTasks.isEmpty)
                    }
                }
            }
        }
    }

    private var candidateTasks: [AIPlanningTask] {
        AIContextBuilder.upcoming(tasks: AIPlanningSnapshot.tasks(tasks), now: Date(), calendar: .current)
            .filter { $0.plannedDate == nil }
    }

    private func activityTitle(_ activity: Activity) -> String {
        switch activity {
        case .planning: t("Preparing plan…", "正在生成计划…")
        case .applying: t("Applying plan…", "正在应用计划…")
        }
    }

    private func generate() {
        guard !isBusy, request.utf8.count <= 2_000 else { return }
        activity = .planning
        errorMessage = nil
        applied = false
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
                let clock = calendar.dateComponents([.hour, .minute], from: startTime)
                for offset in 0..<days {
                    guard let day = calendar.date(byAdding: .day, value: offset, to: now),
                          let start = calendar.date(bySettingHour: clock.hour ?? 18, minute: clock.minute ?? 0, second: 0, of: day),
                          let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)),
                          calendar.isDate(start, inSameDayAs: day) else { continue }
                    let end = min(start.addingTimeInterval(Double(dailyMinutes) * 60), nextDay)
                    let manualMinutes = snapshot.filter { $0.plannedDate.map({ calendar.isDate($0, inSameDayAs: day) }) ?? false }
                        .reduce(0) { $0 + Int(ceil(Double(max(30, $1.estimatedMinutes)) * (1 - $1.progress))) }
                    let availableStart = max(start, now).addingTimeInterval(Double(manualMinutes) * 60)
                    if end > availableStart { intervals.append(.init(start: availableStart, end: end)) }
                }
                // Reserve manual day-level workload; preserve unrelated timed sessions.
                let selectedIDs = Set(snapshot.filter { $0.plannedDate == nil }.map(\.id))
                let replacementEnd = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: now)) ?? now
                let previous = try await AIPlanningStateStore.shared.sessions()
                let activeIDs = Set(AIPlanningSnapshot.tasks(tasks).map(\.id))
                let fixed = previous.filter {
                    $0.end > now && activeIDs.contains($0.taskID) &&
                        !AIPlanProposal.replaces($0, taskIDs: selectedIDs, from: now, until: replacementEnd)
                }
                var value = try await PlanoraIntelligence.shared.createPlan(tasks: snapshot, availability: intervals, fixedSessions: fixed,
                    constraint: constraint, referenceDate: now, calendar: calendar)
                value.priorAISessions = previous
                value.replacementEnd = replacementEnd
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
                if isWorkspace { applied = true; self.proposal = nil } else { dismiss() }
            } catch { errorMessage = error.localizedDescription }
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

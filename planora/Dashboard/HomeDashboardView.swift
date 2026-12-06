import SwiftData
import SwiftUI

struct HomeDashboardView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    let store: PlanoraStore
    let onCreateRequested: () -> Void
    @Query(sort: \PlanoraTask.createdDate, order: .reverse) private var tasks: [PlanoraTask]
    @Query(sort: \PlanoraCourse.displayName) private var courses: [PlanoraCourse]
    @Query(sort: \PlanoraUnit.title) private var units: [PlanoraUnit]
    @State private var pendingCurriculum: Curriculum?
    @State private var isShowingCurriculumSwitchConfirmation = false
    @State private var calendarMonthDate = Date()
    @State private var showsMonthCalendar = false
    @State private var hasRefreshedScheduledWork = false
    @State private var resultSubject = ""
    @State private var resultMode = GradeDisplayMode.numbers
    @State private var showsAllResults = false
    @State private var selectedCalendarTaskID: UUID?

    // MARK: - View

    var body: some View {
        let snapshot = HomeDashboardSnapshot(tasks: tasks)

        dashboardContent(snapshot: snapshot)
        .contentMargins(.horizontal, PlanoraTheme.pageHorizontalPadding, for: .scrollContent)
        .planoraHiddenNavigationBar()
        .navigationDestination(item: $selectedCalendarTaskID) { id in
            if let task = tasks.first(where: { $0.id == id }) {
                TaskDetailView(store: store, task: task)
            }
        }
        .background {
#if os(macOS)
            if colorScheme == .light && !store.appearanceSettings.rainyGlass.isActiveToday {
                Color(white: 0.96).ignoresSafeArea()
            } else {
                PlanoraBackground()
            }
#else
            PlanoraBackground()
#endif
        }
        .task(priority: .utility) {
            refreshScheduledWorkIfNeeded()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                refreshScheduledWork()
                hasRefreshedScheduledWork = true
            }
        }
        .alert(String(localized: "Switch Curriculum?"), isPresented: $isShowingCurriculumSwitchConfirmation, presenting: pendingCurriculum) { curriculum in
            Button(String(localized: "Switch")) {
                switchCurriculum(to: curriculum)
            }

            Button(String(localized: "Cancel"), role: .cancel) {
                pendingCurriculum = nil
            }
        } message: { _ in
            Text(String(localized: "Personal tasks and events will stay. Previous ManageBac content will be archived, and subjects will reset to the new curriculum defaults."))
        }
    }

    private func refreshScheduledWorkIfNeeded() {
        guard !hasRefreshedScheduledWork else { return }
        refreshScheduledWork()
        hasRefreshedScheduledWork = true
    }

    private func refreshScheduledWork() {
        var didNormalizeDates = false
        for task in tasks {
            didNormalizeDates = task.normalizeCalendarDates() || didNormalizeDates
        }
        if didNormalizeDates {
            PlanoraTaskPersistence.save(modelContext)
        }
        let didExtendSeries = RecurringTaskEngine.ensureRollingSeries(tasks: tasks, in: modelContext)
        if didExtendSeries {
            PlanoraTaskPersistence.reconcile(fallbackTasks: tasks, in: modelContext)
        } else {
            PlanoraTaskPersistence.reconcile(tasks: tasks)
        }
    }

    @ViewBuilder
    private func dashboardContent(snapshot: HomeDashboardSnapshot) -> some View {
        if #available(iOS 27.0, macOS 27.0, *) {
            ScrollView(showsIndicators: false) {
                contentStack(snapshot: snapshot)
            }
            .swipeActionsContainer()
        } else {
            List {
                Group {
                HomeHeader(store: store) { requestCurriculumSwitch(to: $0) }
                PlanningDestinationStrip(store: store, tasks: tasks)
                if let focusTask = snapshot.focusTask {
                    TodayFocusCard(store: store, task: focusTask)
                        .entranceLanding(.focus)
                    if !snapshot.upcomingProgressTasks.isEmpty {
                        Text(String(localized: "Upcoming Tasks"))
                            .font(.headline)
                            .foregroundStyle(Color.planoraInk)
                        ForEach(snapshot.upcomingProgressTasks) { task in
                            TaskRow(store: store, task: task, framed: true)
                                .entranceLanding(.upcoming)
                        }
                    }
                    if !snapshot.upcomingTimelineItems.isEmpty {
                        Text(String(localized: "Dates and Events"))
                            .font(.headline)
                            .foregroundStyle(Color.planoraInk)
                        ForEach(snapshot.upcomingTimelineItems) { task in
                            TaskRow(store: store, task: task, framed: true)
                        }
                    }
                } else if snapshot.hasTasks {
                    AllTasksCompletedCard()
                        .entranceLanding(.focus)
                } else {
                    EmptyTasksCard(action: onCreateRequested)
                        .entranceLanding(.focus)
                }
                calendarPreviewSection(snapshot: snapshot)
                    .entranceLanding(.calendar)
                resultsSection
                learningProgressSection(snapshot: snapshot)
                HomeAttendanceSection()
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            #if os(iOS)
            .listRowSpacing(18)
            #endif
            .environment(\.defaultMinListRowHeight, 0)
            .contentMargins(.vertical, 18, for: .scrollContent)
            .buttonStyle(.plain)
            .navigationLinkIndicatorVisibility(.hidden)
            .scrollContentBackground(.hidden)
        }
    }

    private func contentStack(snapshot: HomeDashboardSnapshot) -> some View {
        LazyVStack(alignment: .leading, spacing: 18) {
            HomeHeader(store: store) { curriculum in
                requestCurriculumSwitch(to: curriculum)
            }

            PlanningDestinationStrip(store: store, tasks: tasks)

            taskOverviewSection(snapshot: snapshot)
            calendarPreviewSection(snapshot: snapshot)
                .entranceLanding(.calendar)
            resultsSection
            learningProgressSection(snapshot: snapshot)
            HomeAttendanceSection()
        }
        .padding(.top, 18)
        .padding(.bottom, 32)
    }

    @ViewBuilder
    private func taskOverviewSection(snapshot: HomeDashboardSnapshot) -> some View {
        if let focusTask = snapshot.focusTask {
            TodayFocusCard(store: store, task: focusTask)
                .entranceLanding(.focus)
            upcomingProgressSection(tasks: snapshot.upcomingProgressTasks)
            upcomingTimelineSection(tasks: snapshot.upcomingTimelineItems)
        } else if snapshot.hasTasks {
            AllTasksCompletedCard()
                .entranceLanding(.focus)
        } else {
            EmptyTasksCard(action: onCreateRequested)
                .entranceLanding(.focus)
        }
    }

    @ViewBuilder
    private func upcomingProgressSection(tasks: [PlanoraTask]) -> some View {
        if !tasks.isEmpty {
            DashboardSection(title: String(localized: "Upcoming Tasks")) {
                TaskList(store: store, tasks: tasks)
                    .entranceLanding(.upcoming)
            }
        }
    }

    @ViewBuilder
    private func upcomingTimelineSection(tasks: [PlanoraTask]) -> some View {
        if !tasks.isEmpty {
            DashboardSection(title: String(localized: "Dates and Events")) {
                TaskList(store: store, tasks: tasks)
            }
        }
    }

    @ViewBuilder
    private func learningProgressSection(snapshot: HomeDashboardSnapshot) -> some View {
        if snapshot.hasTasks {
            DashboardSection(title: String(localized: "Learning Progress")) {
                VStack(alignment: .leading, spacing: 18) {
                    if !snapshot.subjectProgress.isEmpty {
                        ProgressGroupTitle(String(localized: "Subject Progress"))

                        ForEach(snapshot.subjectProgress) { subject in
                            ProgressSubjectRow(title: subject.title, value: subject.value, tint: subject.tint)
                        }

                        Divider()
                    }

                    ProgressGroupTitle(String(localized: "Task Completion"))
                    TaskCompletionRow(snapshot: snapshot.taskCompletion)

                    Divider()

                    LearningInsightsGrid(
                        completedThisWeek: snapshot.completedThisWeek,
                        mostActiveSubject: snapshot.mostActiveSubject,
                        upcomingWorkload: snapshot.workloadSummary,
                        workloadTint: snapshot.workloadLevel.tint,
                        overdueCount: snapshot.overdueCount
                    )
                }
                .padding(20)
            }
        }
    }

    @ViewBuilder
    private var resultsSection: some View {
        let results = tasks.filter {
            !$0.isDeleted && !$0.isArchived && $0.isManageBacTask && $0.manageBacAssessmentSummary != nil
        }.sorted {
            ($0.deadline ?? $0.createdDate) > ($1.deadline ?? $1.createdDate)
        }
        let subjects = Array(Set(results.map(\.subject))).sorted()
        let visible = results.filter { resultSubject.isEmpty || $0.subject == resultSubject }
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text(String(localized: "ManageBac Result")).font(.headline).fixedSize()
                    Spacer(minLength: 12)
                    resultsSubjectPicker(subjects: subjects)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(String(localized: "ManageBac Result")).font(.headline)
                    resultsSubjectPicker(subjects: subjects)
                    }
            }
            if supportsHomeGradeCharts {
                HStack {
                    Spacer()
                    GradeModePicker(selection: $resultMode, modes: [.numbers, .bars])
                }
            }
            if visible.isEmpty {
                Text(String(localized: "No ManageBac results yet"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
            }
            if resultMode == .bars && supportsHomeGradeCharts {
                GradeVisualization(entries: visible.compactMap { GradeEntry(task: $0) }, mode: .bars)
            } else {
            ForEach(showsAllResults ? visible : Array(visible.prefix(3))) { task in
                NavigationLink {
                    TaskDetailView(store: store, task: task)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(task.title).font(.headline).foregroundStyle(.primary)
                        Text(PlanoraFormat.subjectDisplayName(task.subject))
                            .font(.callout).foregroundStyle(.secondary)
                        ManageBacTaskResultPanel(task: task, tint: GradeEntry.tint(for: task.subject))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider()
            }
            if visible.count > 3 {
                Button {
                    withAnimation(.snappy) { showsAllResults.toggle() }
                } label: {
                    Label(showsAllResults ? String(localized: "Show Less") : String(localized: "View All"),
                          systemImage: showsAllResults ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
            }
        }
        .onChange(of: resultSubject) { _, _ in showsAllResults = false }
    }

    private var supportsHomeGradeCharts: Bool {
#if os(macOS)
        true
#else
        UIDevice.current.userInterfaceIdiom == .pad
#endif
    }

    @ViewBuilder
    private func calendarPreviewSection(snapshot: HomeDashboardSnapshot) -> some View {
        if snapshot.hasTasks {
            GlassPanel(padding: 18) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                    Text("Calendar Preview").font(.headline)
#if os(macOS)
                    MacModePicker(selection: $showsMonthCalendar, values: [false, true],
                        title: String(localized: "Calendar Preview"),
                        label: { $0 ? String(localized: "Month") : String(localized: "Week") },
                        symbol: { _ in "calendar" }, showsLabels: true)
#else
                    Picker(String(localized: "Calendar Preview"), selection: $showsMonthCalendar) {
                        Text(String(localized: "Week")).tag(false)
                        Text(String(localized: "Month")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 100)
#endif
                    Spacer(minLength: 0)
                    }
                    if showsMonthCalendar {
                        CalendarPreview(store: store, tasks: snapshot.deadlineTasks, monthDate: $calendarMonthDate) {
                            selectedCalendarTaskID = $0.id
                        }
                    } else {
                        HomeWeekCalendar(store: store, tasks: tasks, selectedDate: $calendarMonthDate) {
                            selectedCalendarTaskID = $0.id
                        }
                    }
                }
            }
        }
    }

    // MARK: - Curriculum Switching

    private func resultsSubjectPicker(subjects: [String]) -> some View {
        Picker(String(localized: "Subject"), selection: $resultSubject) {
            Text(String(localized: "All Subjects")).tag("")
            ForEach(subjects, id: \.self) { subject in
                Text(PlanoraFormat.subjectDisplayName(subject)).tag(subject)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
    }

    private func requestCurriculumSwitch(to curriculum: Curriculum) {
        guard store.curriculum != curriculum else { return }
        pendingCurriculum = curriculum
        isShowingCurriculumSwitchConfirmation = true
    }

    private func switchCurriculum(to curriculum: Curriculum) {
        PlanoraTaskOperations.switchCurriculum(
            to: curriculum,
            tasks: tasks,
            courses: courses,
            units: units,
            options: CurriculumSwitchOptions(),
            modelContext: modelContext,
            store: store
        )
        pendingCurriculum = nil
    }
}

private struct HomeDashboardSnapshot {
    let hasTasks: Bool
    let focusTask: PlanoraTask?
    let upcomingProgressTasks: [PlanoraTask]
    let upcomingTimelineItems: [PlanoraTask]
    let taskCompletion: TaskCompletionSnapshot
    let completedThisWeek: Int
    let mostActiveSubject: String
    let upcomingSevenDayCount: Int
    let upcomingSevenDayEstimatedMinutes: Int
    let overdueCount: Int
    let workloadLevel: LearningWorkloadLevel
    let subjectProgress: [SubjectProgressSnapshot]
    let deadlineTasks: [PlanoraTask]

    init(tasks: [PlanoraTask], now: Date = Date(), calendar: Calendar = .current) {
        let tasks = tasks.filter { !$0.isArchived && !$0.isDeleted }
        hasTasks = !tasks.isEmpty

        var incompleteTaskCandidates: [PlanoraTask] = []
        var deadlineTasks: [PlanoraTask] = []

        for task in tasks {
            if task.hasDeadline, task.deadline != nil {
                deadlineTasks.append(task)
            }
            if !task.isCompleted {
                incompleteTaskCandidates.append(task)
            }
        }

        let sortedIncompleteTasks = incompleteTaskCandidates.planoraSorted { lhs, rhs in
            PlanoraTaskOrdering.areInDashboardOrder(lhs, rhs)
        }
        var upcomingProgressTasks: [PlanoraTask] = []
        var upcomingTimelineItems: [PlanoraTask] = []
        for task in sortedIncompleteTasks {
            guard task.id != sortedIncompleteTasks.first?.id else { continue }
            if task.tracksProgress, upcomingProgressTasks.count < 2 {
                upcomingProgressTasks.append(task)
            } else if !task.tracksProgress, upcomingTimelineItems.count < 4 {
                upcomingTimelineItems.append(task)
            }

            if upcomingProgressTasks.count == 2, upcomingTimelineItems.count == 4 {
                break
            }
        }

        focusTask = sortedIncompleteTasks.first
        self.upcomingProgressTasks = upcomingProgressTasks
        self.upcomingTimelineItems = upcomingTimelineItems
        self.deadlineTasks = deadlineTasks

        let currentWeek = calendar.dateInterval(of: .weekOfYear, for: now)
            ?? DateInterval(start: calendar.startOfDay(for: now), duration: 7 * 86_400)
        let today = calendar.startOfDay(for: now)
        let sevenDayEnd = calendar.date(byAdding: .day, value: 7, to: today) ?? today
        var weeklyTotal = 0
        var completedThisWeek = 0
        var subjectCounts: [String: Int] = [:]
        var upcomingSevenDayCount = 0
        var upcomingSevenDayEstimatedMinutes = 0
        var workloadScore = 0.0
        var overdueCount = 0
        var progressBySubject: [String: SubjectProgressAccumulator] = [:]

        for task in tasks {
            let schedulingDate = task.deadline ?? task.createdDate
            let completionFallsInWeek = task.completedDate.map(currentWeek.contains) == true
            let schedulingFallsInWeek = currentWeek.contains(schedulingDate)
            if schedulingFallsInWeek || completionFallsInWeek {
                weeklyTotal += 1
            }

            let completedInWeek: Bool
            if task.isCompleted, let completedDate = task.completedDate {
                completedInWeek = currentWeek.contains(completedDate)
            } else {
                completedInWeek = task.isCompleted && schedulingFallsInWeek
            }
            if completedInWeek {
                completedThisWeek += 1
            }

            if !task.isCompleted || completionFallsInWeek {
                subjectCounts[task.subject, default: 0] += 1
            }

            if !task.isCompleted, let schedulingDate = task.plannedDate ?? task.deadline {
                if task.hasDeadline, let deadline = task.deadline, deadline < today {
                    overdueCount += 1
                }
                if schedulingDate >= today, schedulingDate < sevenDayEnd {
                    upcomingSevenDayCount += 1
                    upcomingSevenDayEstimatedMinutes += max(task.estimatedMinutes, 0)
                    let baselineMinutes = Double(max(task.estimatedMinutes, 30))
                    let priorityMultiplier: Double
                    switch task.displayPriority {
                    case .low: priorityMultiplier = 0.8
                    case .medium: priorityMultiplier = 1
                    case .high: priorityMultiplier = 1.35
                    }
                    let daysRemaining = max(calendar.dateComponents([.day], from: today, to: schedulingDate).day ?? 0, 0)
                    let urgencyMultiplier = 1 + Double(max(6 - daysRemaining, 0)) * 0.06
                    workloadScore += baselineMinutes * priorityMultiplier * urgencyMultiplier
                }
            }

            if task.tracksProgress {
                let subject = PlanoraFormat.subjectDisplayName(task.subject)
                var accumulator = progressBySubject[subject] ?? SubjectProgressAccumulator(
                    total: 0,
                    count: 0,
                    tint: task.type.tint
                )
                accumulator.total += task.progressFraction
                accumulator.count += 1
                progressBySubject[subject] = accumulator
            }
        }

        taskCompletion = TaskCompletionSnapshot(
            title: String(localized: "This Week"),
            completed: completedThisWeek,
            total: weeklyTotal,
            tint: .planoraGreen
        )
        self.completedThisWeek = completedThisWeek
        self.upcomingSevenDayCount = upcomingSevenDayCount
        self.upcomingSevenDayEstimatedMinutes = upcomingSevenDayEstimatedMinutes
        self.overdueCount = overdueCount

        mostActiveSubject = subjectCounts.max { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value < rhs.value }
            return PlanoraFormat.subjectDisplayName(lhs.key) > PlanoraFormat.subjectDisplayName(rhs.key)
        }
        .map { PlanoraFormat.subjectDisplayName($0.key) }
        ?? String(localized: "None Yet")

        switch workloadScore {
        case ..<180: workloadLevel = .low
        case ..<480: workloadLevel = .moderate
        default: workloadLevel = .high
        }

        subjectProgress = progressBySubject.map { subject, value in
            SubjectProgressSnapshot(
                title: subject,
                value: value.total / Double(value.count),
                tint: value.tint
            )
        }
        .sorted { $0.title < $1.title }
    }

    var workloadSummary: String {
        let count = PlanoraLocalization.format(String(localized: "task_count_short_format"), upcomingSevenDayCount)
        guard upcomingSevenDayEstimatedMinutes > 0 else {
            return "\(workloadLevel.title) · \(count)"
        }
        return "\(workloadLevel.title) · \(count) · \(PlanoraDurationFormatter.text(minutes: upcomingSevenDayEstimatedMinutes))"
    }
}

private struct SubjectProgressAccumulator {
    var total: Double
    var count: Int
    let tint: Color
}

// MARK: - Header

private struct HomeHeader: View {
    let store: PlanoraStore
    let onCurriculumSelected: (Curriculum) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Text(PlanoraLocalization.format(String(localized: "home_hello_user_format"), store.userName))
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(Color.planoraInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Spacer(minLength: 12)
#if os(macOS)
                curriculumMenu
#else
                ProfileHeaderActions(store: store)
#endif
            }
#if !os(macOS)
            curriculumMenu
#endif
        }
    }

    private var curriculumMenu: some View {
        Menu {
                ForEach(Curriculum.allCases) { curriculum in
                    Button {
                        onCurriculumSelected(curriculum)
                    } label: {
                        Label(curriculum.title, systemImage: curriculum.symbol)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(store.curriculum.badge)
                        .font(.subheadline.weight(.bold))

                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                }
                .foregroundStyle(store.curriculum.tint)
                .frame(minHeight: 44)
                .padding(.horizontal, 16)
                .glassEffect(.regular.tint(store.curriculum.tint.opacity(0.22)).interactive(), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
    }
}

// MARK: - Highlights

private struct TodayFocusCard: View {
    let store: PlanoraStore
    let task: PlanoraTask

    var body: some View {
        DashboardTaskInteraction(store: store, task: task) {
            GlassPanel(padding: 0) {
                focusContent
                    .padding(20)
            }
        }
    }

    private var focusContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(String(localized: "Current Focus"))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.planoraBlue)
                        .textCase(.uppercase)

                    Text(task.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(Color.planoraInk)

                    Text(task.subject.planoraDisplaySubjectName)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ManageBacTaskResultLabel(task: task)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 8) {
                    PriorityPill(priority: task.displayPriority)

                    Image(systemName: "chevron.right")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(Color.planoraBlue)
                        .frame(width: 36, height: 36)
                        .background(Color.planoraBlue.opacity(0.12), in: Circle())
                }
            }

            Text(focusText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            TaskStatusGrid(task: task)

            if task.tracksProgress, let progress = task.progressState.percentageValue {
                ProgressView(value: progress)
                    .tint(task.type.tint)
            }
        }
    }

    private var focusText: String {
        guard task.hasDeadline, let deadline = task.deadline else {
            return task.tracksProgress
                ? String(localized: "No deadline. Complete your next milestone.")
                : PlanoraLocalization.format(String(localized: "focus_no_deadline_saved_format"), task.type.title)
        }

        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        let end = calendar.startOfDay(for: deadline)
        let days = calendar.dateComponents([.day], from: start, to: end).day ?? 0

        if days < 0 {
            return task.tracksProgress
                ? String(localized: "Overdue. Complete your next milestone.")
                : PlanoraLocalization.format(String(localized: "focus_date_passed_review_format"), task.type.title)
        }

        if days == 0 {
            return task.tracksProgress
                ? String(localized: "Due today. Complete your next milestone.")
                : PlanoraLocalization.format(String(localized: "focus_today_remember_format"), task.type.title)
        }

        return task.tracksProgress
            ? PlanoraLocalization.format(String(localized: "focus_days_left_progress_format"), days)
            : PlanoraLocalization.format(String(localized: "focus_days_left_saved_format"), days, task.type.title)
    }
}

private struct DashboardTaskInteraction<Content: View>: View {
    let store: PlanoraStore
    let task: PlanoraTask
    let content: Content
    @Environment(\.modelContext) private var modelContext
    @State private var isShowingCompletionConfirmation = false

    init(
        store: PlanoraStore,
        task: PlanoraTask,
        @ViewBuilder content: () -> Content
    ) {
        self.store = store
        self.task = task
        self.content = content()
    }

    var body: some View {
        swipeableTaskLink
        .alert(String(localized: "Mark Complete"), isPresented: $isShowingCompletionConfirmation) {
            Button(String(localized: "Cancel"), role: .cancel) {}
            Button(String(localized: "Mark Complete")) {
                guard !task.isCompleted, !task.isDeleted, !task.isArchived else { return }
                task.setCompleted(true)
                PlanoraTaskPersistence.saveAndSynchronize(task, in: modelContext)
            }
        } message: {
            if task.subtasks.contains(where: { !$0.isCompleted }) {
                Text(task.title + "\n\n" + String(localized: "Completing this task will also mark every subtask as complete."))
            } else {
                Text(task.title)
            }
        }
    }

    private var taskLink: some View {
        NavigationLink {
            TaskDetailView(store: store, task: task)
        } label: {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(DashboardTaskNavigationButtonStyle())
        .accessibilityHint(String(localized: "Open task details"))
        .contextMenu {
            completionAction
        }
        .accessibilityAction(named: Text(String(localized: "Mark Complete"))) {
            requestCompletion()
        }
    }

    @ViewBuilder
    private var swipeableTaskLink: some View {
        if #available(iOS 27.0, macOS 27.0, *) {
            taskLink.swipeActions(edge: .trailing, allowsFullSwipe: true) {
                completionAction
            } onPresentationChanged: { _ in }
        } else {
            taskLink.swipeActions(edge: .trailing, allowsFullSwipe: true) {
                completionAction
            }
        }
    }

    private var completionAction: some View {
        Button(String(localized: "Mark Complete"), systemImage: "checkmark") {
            requestCompletion()
        }
        .tint(Color.planoraGreen)
    }

    private func requestCompletion() {
        guard !task.isCompleted, !task.isDeleted, !task.isArchived else { return }
        isShowingCompletionConfirmation = true
    }
}

private struct DashboardTaskNavigationButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Task Rows

private struct TaskList: View {
    let store: PlanoraStore
    let tasks: [PlanoraTask]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(tasks.enumerated()), id: \.element.id) { index, task in
                TaskRow(store: store, task: task)

                if index != tasks.indices.last {
                    Divider().padding(.leading, 18)
                }
            }
        }
    }
}

private struct TaskRow: View {
    let store: PlanoraStore
    let task: PlanoraTask
    var framed = false

    var body: some View {
        DashboardTaskInteraction(store: store, task: task) {
            if framed {
                GlassPanel(padding: 0) { rowContent }
            } else {
                rowContent
            }
        }
    }

    private var rowContent: some View {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.headline)
                        .foregroundStyle(task.type.tint)
                        .frame(width: 42, height: 42)
                        .background(task.type.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(task.title)
                            .font(.headline)
                            .foregroundStyle(Color.planoraInk)

                        Text(task.subject.planoraDisplaySubjectName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ManageBacTaskResultLabel(task: task)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 8) {
                        PriorityPill(priority: task.displayPriority)

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 30, height: 30)
                    }
                }

                HStack(spacing: 12) {
                    Label {
                        if task.hasDeadline, let deadline = task.deadline {
                            Text(deadline, format: .dateTime.month(.abbreviated).day().hour().minute())
                        } else {
                            Text(String(localized: "No deadline"))
                        }
                    } icon: {
                        Image(systemName: "calendar")
                    }
                    Spacer(minLength: 0)
                    if task.tracksProgress {
                        Text(task.progressState.valueText)
                            .foregroundStyle(task.type.tint)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .padding(18)
    }
}

private struct TaskStatusGrid: View {
    let task: PlanoraTask

    var body: some View {
        HStack(spacing: 10) {
            TaskStatusTile(label: String(localized: "Deadline"), value: deadlineText, tint: task.type.tint, isPrimary: true)
            if task.tracksProgress {
                TaskStatusTile(label: task.progressState.label, value: task.progressState.valueText, tint: task.type.tint)
            } else {
                TaskStatusTile(label: String(localized: "Type"), value: task.type.title, tint: task.type.tint)
            }
        }
    }

    private var deadlineText: String {
        guard task.hasDeadline, let deadline = task.deadline else {
            return String(localized: "No deadline")
        }

        return PlanoraFormat.monthDay(deadline)
    }
}

private struct TaskStatusTile: View {
    let label: String
    let value: String
    let tint: Color
    let isPrimary: Bool

    init(label: String, value: String, tint: Color, isPrimary: Bool = false) {
        self.label = label
        self.value = value
        self.tint = tint
        self.isPrimary = isPrimary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            Text(value)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(isPrimary ? Color.planoraInk : tint)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }
}

// MARK: - Progress

private struct ProgressGroupTitle: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.caption.weight(.bold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
    }
}

private struct EmptyTasksCard: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            GlassPanel(interactive: true) {
                VStack(spacing: 12) {
                    Image(systemName: "plus.circle.fill")
                        .font(.title.weight(.bold))
                        .foregroundStyle(LinearGradient.planoraAccent)

                    Text(String(localized: "No Tasks Yet"))
                        .font(.title2.weight(.bold))
                        .foregroundStyle(Color.planoraInk)

                    Text(String(localized: "Start planning your learning journey."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    Text(String(localized: "Tap here to create your first task."))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.planoraDeepGreen)
                }
                .frame(maxWidth: .infinity, minHeight: 190, alignment: .center)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "Create first task"))
    }
}

private struct AllTasksCompletedCard: View {
    var body: some View {
        GlassPanel {
            HStack(spacing: 16) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title.weight(.bold))
                    .foregroundStyle(Color.planoraGreen)
                    .frame(width: 50, height: 50)
                    .background(Color.planoraGreen.opacity(0.12), in: Circle())

                VStack(alignment: .leading, spacing: 6) {
                    Text(String(localized: "All Caught Up"))
                        .font(.title2.weight(.bold))
                        .foregroundStyle(Color.planoraInk)

                    Text(String(localized: "Every task is complete. Start your next plan whenever you are ready."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct TaskCompletionRow: View {
    let snapshot: TaskCompletionSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(snapshot.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.planoraInk)

                Spacer()

                Text(snapshot.valueText)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(snapshot.tint)
            }

            ProgressView(value: snapshot.value)
                .tint(snapshot.tint)
        }
    }
}

private struct LearningInsightsGrid: View {
    let completedThisWeek: Int
    let mostActiveSubject: String
    let upcomingWorkload: String
    let workloadTint: Color
    let overdueCount: Int

    private let columns = [
        GridItem(.flexible(), spacing: 18),
        GridItem(.flexible(), spacing: 18)
    ]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
            LearningInsight(
                title: String(localized: "Completed This Week"),
                value: "\(completedThisWeek)",
                systemImage: "checkmark.circle.fill",
                tint: .planoraGreen
            )

            LearningInsight(
                title: String(localized: "Most Active Subject"),
                value: mostActiveSubject,
                systemImage: "book.closed.fill",
                tint: .planoraBlue
            )

            LearningInsight(
                title: String(localized: "Upcoming Workload"),
                value: upcomingWorkload,
                systemImage: "calendar.badge.clock",
                tint: workloadTint
            )

            LearningInsight(
                title: String(localized: "Overdue"),
                value: "\(overdueCount)",
                systemImage: "exclamationmark.circle.fill",
                tint: overdueCount > 0 ? .red : .planoraGreen
            )
        }
    }
}

private enum LearningWorkloadLevel {
    case low
    case moderate
    case high

    var title: String {
        switch self {
        case .low: String(localized: "Low")
        case .moderate: String(localized: "Moderate")
        case .high: String(localized: "High")
        }
    }

    var tint: Color {
        switch self {
        case .low: .planoraGreen
        case .moderate: .planoraAmber
        case .high: .red
        }
    }
}

private struct LearningInsight: View {
    let title: String
    let value: String
    let systemImage: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: systemImage)
                .font(.headline.weight(.bold))
                .foregroundStyle(tint)

            Text(value)
                .font(.headline.weight(.bold))
                .foregroundStyle(Color.planoraInk)
                .lineLimit(2)
                .minimumScaleFactor(0.72)

            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 82, alignment: .topLeading)
        .padding(16)
        .glassEffect(.regular.tint(tint.opacity(0.16)), in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - Calendar

struct CalendarPreview: View {
    let store: PlanoraStore
    let tasks: [PlanoraTask]
    @Binding var monthDate: Date
    var onSelectTask: ((PlanoraTask) -> Void)? = nil
    @State private var selectedDate: Date?

    private var weekdays: [String] { PlanoraFormat.weekdays }

    var body: some View {
        let snapshot = CalendarPreviewSnapshot(
            tasks: tasks,
            monthDate: monthDate,
            selectedDate: selectedDate
        )

        VStack(alignment: .leading, spacing: 16) {
            calendarHeader(snapshot: snapshot)
#if os(macOS)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 24) {
                    calendarGrid(snapshot: snapshot).frame(minWidth: 320, maxWidth: 460)
                    Divider()
                    selectedDaySection(snapshot: snapshot).frame(minWidth: 320, maxWidth: .infinity)
                }
                verticalCalendar(snapshot: snapshot)
            }
#else
            verticalCalendar(snapshot: snapshot)
#endif
        }
        .onAppear(perform: selectInitialDate)
        .onChange(of: monthDate) { _, _ in
            selectInitialDate()
        }
    }

    private func calendarGrid(snapshot: CalendarPreviewSnapshot) -> some View {
        // Calendar cells are a small, finite grid. Eager rows avoid estimated
        // heights feeding back into the enclosing self-sizing List on iOS 26.
        Grid(horizontalSpacing: 6, verticalSpacing: 8) {
            GridRow { weekdayHeaders }
            ForEach(0..<((snapshot.calendarDays.count + 6) / 7), id: \.self) { row in
                GridRow {
                    ForEach(0..<7, id: \.self) { column in
                        let index = row * 7 + column
                        calendarCell(index < snapshot.calendarDays.count ? snapshot.calendarDays[index] : nil, snapshot: snapshot)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private func verticalCalendar(snapshot: CalendarPreviewSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            calendarGrid(snapshot: snapshot)
            Divider()
            selectedDaySection(snapshot: snapshot)
        }
    }

    private func calendarHeader(snapshot: CalendarPreviewSnapshot) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(PlanoraFormat.monthYear(monthDate))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Color.planoraInk)

                Text(PlanoraLocalization.format(String(localized: "calendar_item_count_format"), snapshot.monthTaskCount))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                monthDate = Date()
                selectedDate = Date()
            } label: {
                Text(String(localized: "Today"))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.planoraDeepGreen)
                    .frame(minHeight: 34)
                    .padding(.horizontal, 9)
            }
            .buttonStyle(.plain)

            CalendarNavigationButton(
                systemImage: "chevron.left",
                accessibilityTitle: String(localized: "Previous Month")
            ) {
                changeMonth(by: -1)
            }

            CalendarNavigationButton(
                systemImage: "chevron.right",
                accessibilityTitle: String(localized: "Next Month")
            ) {
                changeMonth(by: 1)
            }
        }
    }

    @ViewBuilder
    private var weekdayHeaders: some View {
        ForEach(Array(weekdays.enumerated()), id: \.offset) { _, weekday in
            Text(weekday)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func calendarCell(_ date: Date?, snapshot: CalendarPreviewSnapshot) -> some View {
            if let date {
                CalendarDateButton(
                    date: date,
                    isSelected: selectedDate.map { Calendar.current.isDate($0, inSameDayAs: date) } == true,
                    isToday: Calendar.current.isDateInToday(date),
                    taskTints: snapshot.taskTints(on: date)
                ) {
                    selectedDate = date
                }
            } else {
                Color.clear
                    .frame(height: 38)
            }
    }

    @ViewBuilder
    private func selectedDaySection(snapshot: CalendarPreviewSnapshot) -> some View {
        if let selectedDate {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(PlanoraFormat.monthDay(selectedDate))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.planoraInk)

                    Spacer()

                    Text(PlanoraLocalization.format(String(localized: "task_count_short_format"), snapshot.selectedTasks.count))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                if snapshot.selectedTasks.isEmpty {
                    Text(String(localized: "No deadlines on this day."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(snapshot.selectedTasks.enumerated()), id: \.element.id) { index, task in
                            CalendarTaskDetailsButton(task: task, openTask: onSelectTask.map { action in { action(task) } }) {
                                CalendarTaskRow(task: task)
                            }

                            if index != snapshot.selectedTasks.indices.last {
                                Divider().padding(.leading, 44)
                            }
                        }
                    }
                }
            }
        }
    }

    private func selectInitialDate() {
        let calendar = Calendar.current
        if calendar.isDate(Date(), equalTo: monthDate, toGranularity: .month) {
            selectedDate = Date()
            return
        }

        selectedDate = CalendarPreviewSnapshot(
            tasks: tasks,
            monthDate: monthDate,
            selectedDate: nil,
            calendar: calendar
        )
            .firstDeadline
            ?? calendar.dateInterval(of: .month, for: monthDate)?.start
    }

    private func changeMonth(by value: Int) {
        monthDate = Calendar.current.date(byAdding: .month, value: value, to: monthDate) ?? monthDate
    }
}

private struct CalendarPreviewSnapshot {
    let monthTaskCount: Int
    let selectedTasks: [PlanoraTask]
    let calendarDays: [Date?]
    let firstDeadline: Date?
    private let taskTintsByDay: [Date: [Color]]
    private let calendar: Calendar

    init(
        tasks: [PlanoraTask],
        monthDate: Date,
        selectedDate: Date?,
        calendar: Calendar = .current
    ) {
        self.calendar = calendar
        guard let monthInterval = calendar.dateInterval(of: .month, for: monthDate),
              let dayRange = calendar.range(of: .day, in: .month, for: monthDate) else {
            monthTaskCount = 0
            selectedTasks = []
            calendarDays = []
            firstDeadline = nil
            taskTintsByDay = [:]
            return
        }

        var tasksByDay: [Date: [PlanoraTask]] = [:]
        var taskTintsByDay: [Date: [Color]] = [:]
        var monthTaskCount = 0
        var firstDeadline: Date?

        for task in tasks {
            guard let deadline = task.deadline, monthInterval.contains(deadline) else { continue }
            monthTaskCount += 1
            firstDeadline = min(firstDeadline ?? deadline, deadline)
            let day = calendar.startOfDay(for: deadline)
            tasksByDay[day, default: []].append(task)
            if taskTintsByDay[day, default: []].count < 3 {
                taskTintsByDay[day, default: []].append(task.type.tint)
            }
        }

        let selectedDay = selectedDate.map { calendar.startOfDay(for: $0) }
        selectedTasks = selectedDay.flatMap { tasksByDay[$0] }?.planoraSorted { lhs, rhs in
            PlanoraTaskOrdering.areInCalendarDayOrder(lhs, rhs)
        } ?? []
        self.monthTaskCount = monthTaskCount
        self.firstDeadline = firstDeadline
        self.taskTintsByDay = taskTintsByDay

        let firstWeekday = calendar.component(.weekday, from: monthInterval.start)
        let leadingEmptyCount = (firstWeekday + 5) % 7
        let emptyDays = Array<Date?>(repeating: nil, count: leadingEmptyCount)
        let dates = dayRange.compactMap { day -> Date? in
            calendar.date(byAdding: .day, value: day - 1, to: monthInterval.start)
        }
        calendarDays = emptyDays + dates.map(Optional.some)
    }

    func taskTints(on date: Date) -> [Color] {
        taskTintsByDay[calendar.startOfDay(for: date)] ?? []
    }
}

private struct CalendarNavigationButton: View {
    let systemImage: String
    let accessibilityTitle: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.planoraInk)
                .frame(width: 34, height: 34)
                .background(Color.planoraControlFill, in: Circle())
                .overlay(Circle().stroke(Color.planoraControlStroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityTitle)
        .help(accessibilityTitle)
    }
}

private struct CalendarDateButton: View {
    let date: Date
    let isSelected: Bool
    let isToday: Bool
    let taskTints: [Color]
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(verbatim: "\(Calendar.current.component(.day, from: date))")
                    .font(.caption.weight(taskTints.isEmpty ? .medium : .bold))
                    .foregroundStyle(isSelected ? Color.white : Color.planoraInk)

                HStack(spacing: 2) {
                    ForEach(Array(taskTints.enumerated()), id: \.offset) { _, tint in
                        Circle()
                            .fill(isSelected ? Color.white.opacity(0.92) : tint)
                            .frame(width: 3, height: 3)
                    }
                }
                .frame(height: 4)
            }
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(isSelected ? Color.planoraDeepGreen : Color.clear, in: Circle())
            .overlay {
                if isToday && !isSelected {
                    Circle().stroke(Color.planoraDeepGreen, lineWidth: 1)
                }
            }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

private struct CalendarTaskRow: View {
    let task: PlanoraTask

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: task.isCompleted ? "checkmark.circle.fill" : task.type.symbol)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(task.isCompleted ? Color.planoraGreen : task.type.tint)
                .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 3) {
                Text(task.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.planoraInk)
                    .lineLimit(1)

                Text(task.subject.planoraDisplaySubjectName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            PriorityPill(priority: task.displayPriority)

            Image(systemName: "chevron.right")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .opacity(task.isCompleted ? 0.62 : 1)
    }
}

private extension String {
    var planoraDisplaySubjectName: String {
        PlanoraFormat.subjectDisplayName(self)
    }
}

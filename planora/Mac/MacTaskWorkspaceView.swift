import SwiftData
import SwiftUI

#if os(macOS)
struct MacTaskWorkspaceView: View {
    let store: PlanoraStore
    let searchText: String
    @Binding var selection: PlanoraTask.ID?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.planoraAppearance) private var appearance
    @Query(sort: \PlanoraTask.createdDate, order: .reverse) private var tasks: [PlanoraTask]
    @State private var source: MacTaskSource = .all
    @State private var status: MacTaskStatus = .active
    @State private var selectedSubject = ""
    @State private var tableSelection = Set<PlanoraTask.ID>()
    @State private var isShowingBulkActions = false
    @State private var isShowingImport = false
    @State private var detailTaskID: PlanoraTask.ID?
    @State private var taskPendingCompletion: PlanoraTask?
    @State private var isExportingJSON = false
    @State private var exportDocument = TaskBackupDocument()
    @State private var exportError: String?
    @State private var bucketedRows: [MacTaskStatus: [TaskRowSnapshot]] = [:]
    @State private var taskByID: [PlanoraTask.ID: PlanoraTask] = [:]
    @State private var cachedSubjects: [String] = []
    @State private var hasLoadedInitialFilter = false

    private struct TaskRowSnapshot: Identifiable, Equatable {
        let id: PlanoraTask.ID
        let title: String
        let typeSymbol: String
        let gradeSummary: String
        let isManageBacCompleted: Bool
        let subjectDisplay: String
        let plannedDateText: String
        let deadlineText: String
        let priorityTitle: String
        let prioritySymbol: String

        private static let dateFormatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            return formatter
        }()

        init(task: PlanoraTask) {
            self.id = task.id
            self.title = task.title
            self.typeSymbol = task.type.symbol
            self.gradeSummary = task.manageBacAssessmentSummary ?? "—"
            self.isManageBacCompleted = task.isManageBacCompleted
            self.subjectDisplay = PlanoraFormat.subjectDisplayName(task.subject)
            self.plannedDateText = task.plannedDate.map { Self.dateFormatter.string(from: $0) } ?? "—"
            self.deadlineText = task.deadline.map { Self.dateFormatter.string(from: $0) } ?? "—"
            self.priorityTitle = task.priorityDisplayTitle
            self.prioritySymbol = task.displayPriority.symbol
        }
    }

    private var subjects: [String] {
        cachedSubjects
    }

    private func buildBucketsAndIndex() -> (
        buckets: [MacTaskStatus: [TaskRowSnapshot]],
        byID: [PlanoraTask.ID: PlanoraTask],
        subjects: [String]
    ) {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var rawBuckets: [MacTaskStatus: [PlanoraTask]] = [
            .active: [],
            .completed: [],
            .archived: [],
            .deleted: [],
        ]
        var index: [PlanoraTask.ID: PlanoraTask] = Dictionary(minimumCapacity: tasks.count)
        var subjectSet = Set<String>()

        for task in tasks {
            index[task.id] = task
            if !task.subject.isEmpty { subjectSet.insert(task.subject) }

            let sourceMatch: Bool
            switch source {
            case .all: sourceMatch = true
            case .personal: sourceMatch = !task.isManageBacTask
            case .manageBac: sourceMatch = task.isManageBacTask
            case .subject: sourceMatch = selectedSubject.isEmpty || task.subject == selectedSubject
            }
            guard sourceMatch else { continue }

            let searchMatch = query.isEmpty
                || task.title.localizedCaseInsensitiveContains(query)
                || task.subject.localizedCaseInsensitiveContains(query)
                || task.notes.localizedCaseInsensitiveContains(query)
            guard searchMatch else { continue }

            let bucket: MacTaskStatus = task.isDeleted
                ? .deleted
                : (task.isArchived ? .archived : (task.isCompleted ? .completed : .active))
            rawBuckets[bucket, default: []].append(task)
        }

        let sortOrder = store.taskDisplaySettings.sortOrder
        var snapshots: [MacTaskStatus: [TaskRowSnapshot]] = [:]
        for statusKey in MacTaskStatus.allCases {
            let sorted = (rawBuckets[statusKey] ?? []).planoraSorted {
                PlanoraTaskOrdering.areInListOrder($0, $1, sortOrder: sortOrder)
            }
            snapshots[statusKey] = sorted.map(TaskRowSnapshot.init)
        }
        return (snapshots, index, subjectSet.sorted())
    }

    private func rebuildTaskCaches() {
        let built = buildBucketsAndIndex()
        bucketedRows = built.buckets
        taskByID = built.byID
        cachedSubjects = built.subjects
        hasLoadedInitialFilter = true
    }

    var body: some View {
        NavigationStack {
            workspace
                .navigationDestination(item: $detailTaskID) { id in
                    if let task = tasks.first(where: { $0.id == id }) {
                        TaskDetailView(store: store, task: task)
                    } else {
                        ContentUnavailableView(String(localized: "No Tasks Yet"), systemImage: "checklist")
                    }
                }
                .onChange(of: detailTaskID) { _, id in
                    // Clear the external route after Back so the same pinned or
                    // menu-bar task can be opened again without changing selection.
                    if id == nil { selection = nil }
                }
        }
    }

    @ViewBuilder private var workspace: some View {
        let visibleRows = hasLoadedInitialFilter
            ? (bucketedRows[status] ?? [])
            : (buildBucketsAndIndex().buckets[status] ?? [])

        VStack(spacing: 0) {
            filters(taskCount: visibleRows.count)
            Divider()

            if visibleRows.isEmpty {
                Group {
                    if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        ContentUnavailableView(
                            String(localized: "No Tasks Yet"),
                            systemImage: "checklist"
                        )
                    } else {
                        ContentUnavailableView.search(text: searchText)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(visibleRows, selection: $tableSelection) {
                    TableColumn(String(localized: "Task")) { row in
                        HStack(spacing: 8) {
                            Image(systemName: row.typeSymbol)
                                .foregroundStyle(.secondary)
                            Text(row.title).lineLimit(1)
                        }
                    }
                    .width(min: 220, ideal: 330)

                    TableColumn(String(localized: "ManageBac Result")) { row in
                        Text(row.gradeSummary)
                            .font(.body.weight(.semibold))
                            .monospacedDigit()
                    }
                    .width(min: 110, ideal: 150)

                    TableColumn("ManageBac · " + String(localized: "Status")) { row in
                        if row.isManageBacCompleted {
                            Label(String(localized: "Completed"), systemImage: "checkmark.seal")
                                .foregroundStyle(Color.planoraDeepGreen)
                        } else {
                            Text("—").foregroundStyle(.secondary)
                        }
                    }
                    .width(min: 110, ideal: 140)

                    TableColumn(String(localized: "Subject")) { row in
                        Text(row.subjectDisplay).lineLimit(1)
                    }
                    .width(min: 120, ideal: 180)

                    TableColumn(String(localized: "Planned Date")) { row in
                        Text(row.plannedDateText)
                    }
                    .width(110)

                    TableColumn(String(localized: "Deadline")) { row in
                        Text(row.deadlineText)
                    }
                    .width(110)

                    TableColumn(String(localized: "Priority")) { row in
                        Label(row.priorityTitle, systemImage: row.prioritySymbol)
                    }
                    .width(90)
                }
                .transaction { $0.animation = nil }
                .contextMenu(forSelectionType: PlanoraTask.ID.self) { ids in
                    if let id = ids.first, let task = taskByID[id] ?? tasks.first(where: { $0.id == id }) {
                        Button(String(localized: "Task Details"), systemImage: "doc.text") {
                            detailTaskID = task.id
                        }
                        if task.isDeleted {
                            Button(String(localized: "Restore Task"), systemImage: "arrow.uturn.backward") {
                                PlanoraTaskOperations.restoreFromRecentlyDeleted([task], modelContext: modelContext)
                            }
                            Button(String(localized: "Delete Permanently"), systemImage: "trash", role: .destructive) {
                                PlanoraTaskOperations.permanentlyDelete([task], allTasks: tasks, modelContext: modelContext)
                            }
                        } else {
                        Button(
                            task.isPinned ? String(localized: "Unpin Task") : String(localized: "Pin Task"),
                            systemImage: task.isPinned ? "pin.slash" : "pin"
                        ) {
                            task.isPinned.toggle()
                            PlanoraTaskPersistence.saveAndSynchronize(task, in: modelContext)
                        }
                        Button(
                            IntelligenceSettingsView.title("Find Study Resources with AI", "AI 查找参考资料"),
                            systemImage: "globe"
                        ) {
                            MacAIResearchRoute.request(title: task.title, subject: task.subject, type: task.typeRawValue)
                        }
                        Divider()
                        Button(task.isCompleted ? String(localized: "Mark Incomplete") : String(localized: "Mark Complete")) {
                            taskPendingCompletion = task
                        }
                        }
                    }
                    if !ids.isEmpty {
                        Divider()
                        Button(AILocalized.text("Export Selected JSON", "导出选中任务 JSON"), systemImage: "square.and.arrow.up") {
                            exportSelectedJSON(ids: ids)
                        }
                    }
                } primaryAction: { ids in
                    if ids.count == 1, let id = ids.first {
                        detailTaskID = id
                    }
                }
                .alternatingRowBackgrounds(appearance.rainyGlass.isActiveToday ? .disabled : .automatic)
                .scrollContentBackground(appearance.rainyGlass.isActiveToday ? .hidden : .automatic)
                .background(
                    appearance.rainyGlass.isActiveToday
                        ? AnyShapeStyle(.ultraThinMaterial.opacity(0.28))
                        : AnyShapeStyle(.clear)
                )
                .frame(minWidth: 0, maxWidth: .infinity)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .scrollContentBackground(appearance.rainyGlass.isActiveToday ? .hidden : .automatic)
        .background(appearance.rainyGlass.isActiveToday ? Color.clear : Color(nsColor: .windowBackgroundColor))
        .onAppear {
            rebuildTaskCaches()
            if let selection, tableSelection.isEmpty {
                tableSelection = [selection]
                detailTaskID = selection
            }
        }
        .onChange(of: source) { _, _ in rebuildTaskCaches() }
        .onChange(of: selectedSubject) { _, _ in rebuildTaskCaches() }
        .onChange(of: searchText) { _, _ in rebuildTaskCaches() }
        .onChange(of: store.taskDisplaySettings.sortOrder) { _, _ in rebuildTaskCaches() }
        .onChange(of: tasks.count) { _, _ in rebuildTaskCaches() }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
            rebuildTaskCaches()
        }
        .preference(key: MacActiveTaskPreference.self,
                    value: tableSelection.count == 1 ? tableSelection.first : nil)
        .taskCompletionConfirmation(task: $taskPendingCompletion)
        .onChange(of: selection) { _, id in
            guard let id else {
                detailTaskID = nil
                return
            }
            if let task = taskByID[id] ?? tasks.first(where: { $0.id == id }),
               !(bucketedRows[status] ?? []).contains(where: { $0.id == id }) {
                source = .all
                selectedSubject = ""
                status = task.isDeleted ? .deleted : task.isArchived ? .archived : task.isCompleted ? .completed : .active
            }
            let desired = Set([id])
            if tableSelection != desired { tableSelection = desired }
            detailTaskID = id
        }
        .sheet(isPresented: $isShowingBulkActions) {
            BulkTaskActionsView(
                store: store,
                selectedTasks: tasks.filter { tableSelection.contains($0.id) },
                allTasks: tasks,
                onFinish: {
                    tableSelection.removeAll()
                    selection = nil
                }
            )
            .frame(minWidth: 520, idealWidth: 600, minHeight: 500, idealHeight: 620)
        }
        .fileExporter(
            isPresented: $isExportingJSON,
            document: exportDocument,
            contentType: TaskBackupDocument.backupType,
            defaultFilename: "planora-selected-tasks"
        ) { result in
            if case .failure(let error) = result {
                exportError = error.localizedDescription
            }
        }
        .alert(AILocalized.text("Export Failed", "导出失败"), isPresented: Binding(
            get: { exportError != nil },
            set: { if !$0 { exportError = nil } }
        )) {
            Button(String(localized: "OK"), role: .cancel) { exportError = nil }
        } message: {
            Text(exportError ?? "")
        }
    }

    private func exportSelectedJSON(ids: Set<PlanoraTask.ID>) {
        let selected = tasks.filter { ids.contains($0.id) }
        guard !selected.isEmpty else { return }
        do {
            exportDocument = TaskBackupDocument(text: try TaskBackupCodec.json(for: selected))
            isExportingJSON = true
        } catch {
            exportError = error.localizedDescription
        }
    }

    private func filters(taskCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
            Picker(String(localized: "Source"), selection: $source) {
                ForEach(MacTaskSource.allCases) { value in
                    Label(value.title, systemImage: value.symbol).tag(value)
                }
            }
            .frame(width: 180)
            .buttonStyle(.glass)

            Spacer(minLength: 0)
            Text(PlanoraLocalization.format(String(localized: "task_count_format"), taskCount))
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }
            if source == .subject {
                Picker(String(localized: "Subject"), selection: $selectedSubject) {
                    Text(String(localized: "All Subjects")).tag("")
                    ForEach(subjects, id: \.self) { Text(PlanoraFormat.subjectDisplayName($0)).tag($0) }
                }
                .frame(maxWidth: 260)
                .buttonStyle(.glass)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    MacLiquidGlassStatusPicker(selection: $status)
                    taskActions
                }
                VStack(alignment: .leading, spacing: 8) {
                    ScrollView(.horizontal) {
                        MacLiquidGlassStatusPicker(selection: $status)
                    }
                    .frame(height: 42)
                    taskActions
                }
            }
        }
        .padding(12)
    }

    private var taskActions: some View {
        HStack(spacing: 10) {
            Button(String(localized: "Import"), systemImage: "arrow.triangle.2.circlepath") {
                isShowingImport = true
            }
            .help(String(localized: "Connect or sync ManageBac"))
            if !tableSelection.isEmpty {
                Button(AILocalized.text("Export JSON", "导出 JSON"), systemImage: "square.and.arrow.up") {
                    exportSelectedJSON(ids: tableSelection)
                }
                .help(AILocalized.text("Export selected tasks as JSON", "将所选任务导出为 JSON"))
            }
            if !tableSelection.isEmpty && status != .deleted {
                Button(String(localized: "Actions"), systemImage: "ellipsis.circle") {
                    isShowingBulkActions = true
                }
                .help(String(localized: "Actions"))
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .controlSize(.large)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: .capsule)
        .sheet(isPresented: $isShowingImport) {
            NavigationStack {
                ManageBacSettingsView(store: store) { isShowingImport = false }
            }
            .frame(minWidth: 680, idealWidth: 760, minHeight: 600, idealHeight: 720)
        }
    }
}

private struct MacLiquidGlassStatusPicker: View {
    @Binding var selection: MacTaskStatus

    var body: some View {
        MacModePicker(selection: $selection, values: MacTaskStatus.allCases,
                      title: String(localized: "Status"),
                      label: { $0.title }, symbol: { _ in "circle" }, showsLabels: true)
    }
}

private enum MacTaskSource: String, CaseIterable, Identifiable {
    case all, personal, manageBac, subject
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: String(localized: "All Tasks")
        case .personal: String(localized: "Personal")
        case .manageBac: "ManageBac"
        case .subject: String(localized: "Current Subject")
        }
    }
    var symbol: String {
        switch self {
        case .all: "tray.full"
        case .personal: "person"
        case .manageBac: "building.columns"
        case .subject: "book"
        }
    }
}

private enum MacTaskStatus: String, CaseIterable, Identifiable {
    case active, completed, archived, deleted
    var id: String { rawValue }
    var tint: Color {
        switch self {
        case .active: .planoraBlue
        case .completed: .planoraGreen
        case .archived: .planoraAmber
        case .deleted: .pink
        }
    }
    var title: String {
        switch self {
        case .active: String(localized: "Active")
        case .completed: String(localized: "Completed")
        case .archived: String(localized: "Archived")
        case .deleted: String(localized: "Recently Deleted")
        }
    }
}

#endif

import SwiftData
import SwiftUI

#if os(macOS)
import AppKit

enum MacTaskToolbarQuery {
    // Database predicates must reference persisted fields, not computed model properties.
    static let editableTasks = #Predicate<PlanoraTask> { $0.deletedDate == nil }
}

struct MacActiveTaskPreference: PreferenceKey {
    static let defaultValue: UUID? = nil
    static func reduce(value: inout UUID?, nextValue: () -> UUID?) {
        if let next = nextValue() { value = next }
    }
}

private struct MacUnifiedTaskToolbarKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var macUnifiedTaskToolbar: Bool {
        get { self[MacUnifiedTaskToolbarKey.self] }
        set { self[MacUnifiedTaskToolbarKey.self] = newValue }
    }
}

struct MacMainView: View {
    @Bindable var store: PlanoraStore
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var colorScheme
    @State private var selection: MacDestination? = .home
    @State private var selectedTaskID: PlanoraTask.ID?
    @State private var isShowingCreateFlow = false
    @State private var searchText = ""
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var syncFlow: ManageBacFlow?
    @State private var activeTaskID: UUID?
    @State private var activeToolbarTask: PlanoraTask?
    @State private var editingTask: PlanoraTask?
    @State private var priorityScanRevision = 0
    @State private var pendingPriorityDebounce: Task<Void, Never>?
    @AppStorage(AIPriorityMode.storageKey) private var priorityMode = AIPriorityMode.automatic
    @Query(filter: #Predicate<PlanoraMessage> { $0.isUnread }) private var unreadMessages: [PlanoraMessage]

    init(store: PlanoraStore, initialTaskID: PlanoraTask.ID? = nil) {
        self.store = store
        _selectedTaskID = State(initialValue: initialTaskID)
        _selection = State(initialValue: initialTaskID == nil ? .home : .tasks)
    }

    var body: some View {
        let rainyActive = store.appearanceSettings.rainyGlass.isActiveToday
        NavigationSplitView(columnVisibility: $columnVisibility) {
            MacSidebar(
                store: store,
                selection: $selection,
                selectedTaskID: $selectedTaskID,
                searchText: $searchText
            )
                .scrollContentBackground(rainyActive ? .hidden : .automatic)
                .toolbar(removing: .sidebarToggle)
                .toolbar { navigationControls }
                .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 280)
        } detail: {
            destinationView
                .navigationTitle((selection ?? .home).title)
        }
        .navigationSplitViewStyle(.balanced)
        .containerBackground(for: .window) {
            if rainyActive {
                PlanoraRainyGlassBackdrop(intensity: store.appearanceSettings.rainyGlass.effectiveIntensity)
                    .ignoresSafeArea()
            } else if selection == .intelligence && colorScheme == .dark {
                Color(red: 0.018, green: 0.020, blue: 0.028)
            } else {
                Color(nsColor: .windowBackgroundColor)
            }
        }
        .toolbarBackgroundVisibility(rainyActive ? .hidden : .automatic, for: .windowToolbar)
        .environment(\.macUnifiedTaskToolbar, true)
        .windowToolbarFullScreenVisibility(.visible)
        .onPreferenceChange(MacActiveTaskPreference.self) { activeTaskID = $0 }
        .onChange(of: searchText) { _, value in
            if !value.isEmpty {
                selectedTaskID = nil
                selection = .tasks
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    selection = .messages
                } label: {
                    Image(systemName: "bell")
                        .overlay(alignment: .topTrailing) {
                            if !unreadMessages.isEmpty {
                                Circle().fill(.red).frame(width: 6, height: 6).offset(x: 3, y: -3)
                            }
                        }
                        .frame(width: 24, height: 32)
                        .fixedSize()
                        .contentShape(Rectangle())
                }
                .help(String(localized: "Messages"))
                .accessibilityLabel(String(localized: "Messages"))
                .accessibilityValue(Text(unreadMessages.count, format: .number))
                if let task = activeToolbarTask {
                    Button { editingTask = task } label: {
                        Image(systemName: "square.and.pencil")
                            .frame(width: 24, height: 32)
                            .fixedSize()
                    }
                    .help(String(localized: "Edit"))
                    .accessibilityLabel(String(localized: "Edit"))
                }
            }
            .sharedBackgroundVisibility(.visible)
            if let task = activeToolbarTask {
                ToolbarItem(placement: .principal) {
                    Button {
                        task.isPinned.toggle()
                        PlanoraTaskPersistence.saveAndSynchronize(task, in: modelContext)
                    } label: {
                        Label(task.isPinned ? String(localized: "Unpin Task") : String(localized: "Pin Task"),
                              systemImage: task.isPinned ? "pin.slash" : "pin")
                    }
                }
            }
        }
        .sheet(item: $editingTask) { task in
            NavigationStack {
                EditTaskView(store: store, task: task)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(String(localized: "Cancel")) { editingTask = nil }
                        }
                    }
            }
            .frame(minWidth: 380, idealWidth: 640, minHeight: 420, idealHeight: 720)
        }
        .sheet(isPresented: $isShowingCreateFlow) {
            NavigationStack {
                CreateTaskView(
                    store: store,
                    onClose: { isShowingCreateFlow = false },
                    onComplete: {
                        isShowingCreateFlow = false
                        selection = .tasks
                    }
                )
            }
            .frame(minWidth: 680, idealWidth: 760, minHeight: 620, idealHeight: 740)
        }
        .overlay(alignment: .bottom) {
            if let undo = store.pendingDeletionUndo {
                MacDeletedTaskUndoBanner(count: undo.count) { restore(undo) }
                    .padding(16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: store.pendingDeletionUndo?.id)
        .onReceive(NotificationCenter.default.publisher(for: .planoraCreateTask)) { _ in
            isShowingCreateFlow = true
        }
        .onChange(of: store.selectedTab) { _, tab in
            if tab == .tasks { selection = .tasks }
        }
        .background { ManageBacAutomaticSyncHost(store: store) }
        .onAppear {
            acceptPendingSync()
            refreshActiveToolbarTask()
            if store.appearanceSettings.rainyGlass.isActiveToday {
                PlanoraRainyGlassBackdrop.prewarmAssets()
            }
        }
        .onChange(of: store.appearanceSettings.rainyGlass.isActiveToday) { _, isActive in
            if isActive {
                PlanoraRainyGlassBackdrop.prewarmAssets()
            } else {
                PlanoraRainyGlassBackdrop.releaseAssets()
            }
        }
        .onChange(of: activeTaskID) { _, _ in
            refreshActiveToolbarTask()
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
            if activeTaskID != nil {
                refreshActiveToolbarTask()
            }
            schedulePriorityRescan()
        }
        .onAppear(perform: acceptPendingTask)
        .task {
            await LocalAIModelManager.shared.restoreDownloads()
            while !Task.isCancelled && LocalAIModelManager.shared.hasInterruptedDownloads {
                do { try await Task.sleep(for: .seconds(45)) } catch { return }
                LocalAIModelManager.shared.retryInterruptedDownloads()
            }
        }
        .task(id: priorityScanKey) {
            guard priorityMode == .automatic else { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            while !Task.isCancelled {
                // Scan once after startup settle/data saves, with a 15-minute fallback cadence when idle.
                if let tasks = try? modelContext.fetch(FetchDescriptor(predicate: MacTaskToolbarQuery.editableTasks)) {
                    await AISmartPriorityScanner.shared.scan(tasks, in: modelContext)
                }
                do { try await Task.sleep(for: .seconds(900)) } catch { return }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            acceptPendingSync()
            acceptPendingTask()
        }
        .onReceive(NotificationCenter.default.publisher(for: MacMainWindowLifecycle.didBecomeKey)) { _ in
            acceptPendingSync()
            acceptPendingTask()
        }
        .onReceive(NotificationCenter.default.publisher(for: MacTaskRoute.notification)) { _ in
            acceptPendingTask()
        }
        .onReceive(NotificationCenter.default.publisher(for: MacSyncRoute.notification)) { _ in
            acceptPendingSync()
        }
        .onReceive(NotificationCenter.default.publisher(for: MacAIResearchRoute.notification)) { _ in
            guard MacMainWindowLifecycle.canPresentMainContent else { return }
            selection = .intelligence
        }
        .sheet(item: $syncFlow) { flow in
            ManageBacConnectionFlowView(store: store, flow: flow,
                onComplete: { _ in syncFlow = nil }, onCancel: { syncFlow = nil })
                .frame(minWidth: 700, idealWidth: 760, minHeight: 600, idealHeight: 700)
        }
    }

    private struct PriorityScanKey: Equatable {
        let mode: AIPriorityMode
        let modelVersion: String?
        let revision: Int
    }

    private var priorityScanKey: PriorityScanKey {
        PriorityScanKey(mode: priorityMode,
            modelVersion: LocalAIModelManager.shared.modelForRequest(needsEnhancedUnderstanding: false)?.manifest.version,
            revision: priorityScanRevision)
    }

    private func schedulePriorityRescan() {
        guard priorityMode == .automatic else { return }
        pendingPriorityDebounce?.cancel()
        pendingPriorityDebounce = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            priorityScanRevision += 1
        }
    }

    private func refreshActiveToolbarTask() {
        guard let activeTaskID else {
            activeToolbarTask = nil
            return
        }
        let descriptor = FetchDescriptor<PlanoraTask>(
            predicate: #Predicate<PlanoraTask> { $0.id == activeTaskID && $0.deletedDate == nil }
        )
        activeToolbarTask = (try? modelContext.fetch(descriptor))?.first
    }

    private func acceptPendingSync() {
        guard MacMainWindowLifecycle.canPresentMainContent, let pending = MacSyncRoute.pending else { return }
        syncFlow = pending
        MacSyncRoute.pending = nil
    }

    private func acceptPendingTask() {
        guard MacMainWindowLifecycle.canPresentMainContent, let taskID = MacTaskRoute.takePendingTask() else { return }
        searchText = ""
        selection = .tasks
        selectedTaskID = taskID
    }

    @ToolbarContentBuilder
    private var navigationControls: some ToolbarContent {
        ToolbarItemGroup(placement: columnVisibility == .detailOnly ? .navigation : .automatic) {
            Button {
                withAnimation(.snappy) {
                    columnVisibility = columnVisibility == .detailOnly ? .all : .detailOnly
                }
            } label: { Image(systemName: "sidebar.leading") }
            .help(String(localized: "Toggle Sidebar"))
            .accessibilityLabel(String(localized: "Toggle Sidebar"))
            Button { isShowingCreateFlow = true } label: { Image(systemName: "plus") }
                .help(String(localized: "New Task"))
                .accessibilityLabel(String(localized: "New Task"))
        }
    }

    @ViewBuilder
    private var destinationView: some View {
        switch selection ?? .home {
        case .home:
            MacHomeView(store: store, createTask: { isShowingCreateFlow = true })
        case .today:
            MacPlanningView(store: store, mode: .today)
        case .week:
            MacPlanningView(store: store, mode: .week)
        case .tasks:
            MacTaskWorkspaceView(store: store, searchText: searchText, selection: $selectedTaskID)
        case .courses:
            MacCoursesWorkspaceView(store: store)
        case .attendance:
            AttendanceView()
        case .messages:
            MacMessagesWorkspaceView()
        case .intelligence:
            PlanoraAIWorkspaceView(store: store)
        case .writingProcess:
            MacWritingProcessView()
        case .profile:
            MacProfileView(store: store)
        }
    }

    private func restore(_ undo: DeletedTaskUndo) {
        guard let restoredTasks = try? TaskBackupCodec.tasks(from: undo.json) else {
            store.clearDeletionUndo()
            return
        }
        let existingTasks = (try? modelContext.fetch(FetchDescriptor<PlanoraTask>())) ?? []
        var existingByID = Dictionary(existingTasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var restoredModels: [PlanoraTask] = []
        for decodedTask in restoredTasks {
            if let existing = existingByID[decodedTask.id] {
                existing.deletedDate = nil
                restoredModels.append(existing)
            } else {
                decodedTask.deletedDate = nil
                modelContext.insert(decodedTask)
                existingByID[decodedTask.id] = decodedTask
                restoredModels.append(decodedTask)
            }
        }
        PlanoraTaskOperations.restoreRecurrenceRules(for: restoredModels, in: modelContext)
        guard PlanoraTaskPersistence.save(modelContext) else { return }
        store.clearDeletionUndo()
        PlanoraTaskPersistence.reconcile(fallbackTasks: existingTasks + restoredModels, in: modelContext)
    }
}

enum MacDestination: String, CaseIterable, Identifiable {
    case home
    case today
    case week
    case tasks
    case courses
    case attendance
    case messages
    case intelligence
    case writingProcess
    case profile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: String(localized: "Home")
        case .today: String(localized: "Today")
        case .week: String(localized: "This Week")
        case .tasks: String(localized: "Tasks")
        case .courses: String(localized: "Courses")
        case .attendance: String(localized: "Attendance")
        case .messages: String(localized: "Messages")
        case .intelligence: "Planora AI"
        case .writingProcess: WritingProcessController.localized("Writing Process", "写作过程")
        case .profile: String(localized: "Profile")
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house"
        case .today: "sun.max"
        case .week: "calendar"
        case .tasks: "checklist"
        case .courses: "books.vertical"
        case .attendance: "person.badge.clock"
        case .messages: "envelope"
        case .intelligence: "sparkles"
        case .writingProcess: "record.circle"
        case .profile: "person.crop.circle"
        }
    }
}

private struct MacSidebar: View {
    @Bindable var store: PlanoraStore
    @Binding var selection: MacDestination?
    @Binding var selectedTaskID: PlanoraTask.ID?
    @Binding var searchText: String
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openSettings) private var openSettings
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.planoraAppearance) private var appearance
    @State private var isShowingAccountMenu = false
    @State private var isShowingHelp = false
    @Query(
        filter: #Predicate<PlanoraTask> { task in
            task.isPinned && !task.isCompleted && task.archivedDate == nil && task.deletedDate == nil
        },
        sort: \PlanoraTask.createdDate,
        order: .reverse
    ) private var pinnedTaskResults: [PlanoraTask]
    @Query(filter: #Predicate<PlanoraMessage> { $0.isUnread }) private var unreadMessages: [PlanoraMessage]

    private var pinnedTasks: [PlanoraTask] {
        Array(pinnedTaskResults.prefix(7))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Planora")
                .font(.title.weight(.bold))
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 8)

            MacSidebarSearchField(
                text: $searchText,
                prompt: String(localized: "Search Tasks")
            ) {
                selectedTaskID = nil
                selection = .tasks
            }
            .frame(height: 24)
            .padding(.horizontal, 10)
            .padding(.bottom, 8)

            List(selection: destinationSelection) {
                Section {
                    link(.home)
                    link(.tasks)
                    link(.courses)
                    link(.attendance)
                    link(.messages)
                }

                Section(String(localized: "Planning")) {
                    link(.today)
                    link(.week)
                    link(.intelligence)
                    link(.writingProcess)
                }

                if !pinnedTasks.isEmpty {
                    Section(String(localized: "Pinned Tasks")) {
                        ForEach(pinnedTasks) { task in
                            Button {
                                selectedTaskID = task.id
                                selection = .tasks
                            } label: {
                                Label {
                                    Text(task.title)
                                        .lineLimit(1)
                                } icon: {
                                    Image(systemName: task.type.symbol)
                                }
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.primary)
                            .contextMenu {
                                Button(String(localized: "Unpin Task"), systemImage: "pin.slash") {
                                    task.isPinned = false
                                    PlanoraTaskPersistence.saveAndSynchronize(task, in: modelContext)
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(appearance.rainyGlass.isActiveToday ? .hidden : .automatic)

            Divider()

            HStack(spacing: 8) {
                Button {
                    isShowingAccountMenu.toggle()
                    isShowingHelp = false
                } label: {
                    HStack(spacing: 9) {
                        ProfileAvatarView(name: store.userName, size: 28)
                        Text(store.userName.isEmpty ? String(localized: "Profile") : store.userName)
                            .font(.headline)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    isShowingHelp.toggle()
                    isShowingAccountMenu = false
                } label: {
                    Image(systemName: "questionmark.circle")
                        .font(.title3)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Help and Feedback"))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .background {
            if appearance.rainyGlass.isActiveToday {
                ZStack {
                    PlanoraRainyPhotoCache.swiftUIImage(
                        named: colorScheme == .dark ? "rainy_city_night" : "rainy_forest_day",
                        fallback: colorScheme == .dark ? "RainyCityNight" : "RainyForestDay"
                    )
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 26)
                    .opacity(colorScheme == .dark ? 0.56 : 0.72)

                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .opacity(colorScheme == .dark ? 0.60 : 0.62)
                }
                .clipped()
                .ignoresSafeArea()
            }
        }
        .overlay(alignment: .bottomLeading) {
            Group {
                if isShowingAccountMenu {
                    MacAccountMenu(
                        store: store,
                        openProfile: {
                            isShowingAccountMenu = false
                            selectedTaskID = nil
                            selection = .profile
                        },
                        openSettings: {
                            isShowingAccountMenu = false
                            openSettings()
                        }
                    )
                } else if isShowingHelp {
                    MacHelpMenu()
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 56)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .zIndex(10)
        }
        .animation(.snappy(duration: 0.2), value: isShowingAccountMenu)
        .animation(.snappy(duration: 0.2), value: isShowingHelp)
    }

    private var destinationSelection: Binding<MacDestination?> {
        Binding(
            get: { selection },
            set: { destination in
                selection = destination
                if destination == .tasks { selectedTaskID = nil }
            }
        )
    }

    private func link(_ destination: MacDestination) -> some View {
        HStack(spacing: 9) {
            Image(systemName: destination.systemImage)
                .renderingMode(.template)
                .font(.system(size: 18))
                .frame(width: 22, height: 22)
                .foregroundStyle(selection == destination ? Color.primary : Color.accentColor)
                .accessibilityHidden(true)
            Text(destination.title)
            Spacer(minLength: 0)
            if destination == .writingProcess && WritingProcessController.shared.recordingState.isActive {
                Circle()
                    .fill(WritingProcessController.shared.recordingState.isRecording ? Color.red : Color.orange)
                    .frame(width: 7, height: 7)
            }
        }
            .badge(destination == .messages ? unreadMessages.count : 0)
            .tag(destination)
    }
}

private struct MacSidebarSearchField: NSViewRepresentable {
    @Binding var text: String
    let prompt: String
    let onSubmit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = prompt
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.submit)
        field.sendsSearchStringImmediately = true
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        if field.stringValue != text { field.stringValue = text }
        field.placeholderString = prompt
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: MacSidebarSearchField

        init(parent: MacSidebarSearchField) {
            self.parent = parent
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            parent.text = field.stringValue
        }

        @objc func submit() {
            parent.onSubmit()
        }
    }
}
#endif

import SwiftData
import SwiftUI

#if os(macOS)
import AppKit
import PhotosUI
import UniformTypeIdentifiers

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
    @State private var editingTask: PlanoraTask?
    @AppStorage(AIPriorityMode.storageKey) private var priorityMode = AIPriorityMode.automatic
    @Query(filter: MacTaskToolbarQuery.editableTasks) private var editableTasks: [PlanoraTask]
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
            PlanoraRainyGlassBackdrop.prewarmAssets()
        }
        .onAppear(perform: acceptPendingTask)
        .task {
            await LocalAIModelManager.shared.restoreDownloads()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(45)) } catch { return }
                LocalAIModelManager.shared.retryInterruptedDownloads()
            }
        }
        .task(id: priorityScanKey) {
            guard priorityMode == .automatic else { return }
            while !Task.isCancelled {
                // Fetch afresh each pass; edits and imports after startup join the scan.
                if let tasks = try? modelContext.fetch(FetchDescriptor(predicate: MacTaskToolbarQuery.editableTasks)) {
                    await AISmartPriorityScanner.shared.scan(tasks, in: modelContext)
                }
                do { try await Task.sleep(for: .seconds(20)) } catch { return }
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
    }

    private var priorityScanKey: PriorityScanKey {
        PriorityScanKey(mode: priorityMode,
            modelVersion: LocalAIModelManager.shared.modelForRequest(needsEnhancedUnderstanding: false)?.manifest.version)
    }

    private var activeToolbarTask: PlanoraTask? {
        guard let activeTaskID else { return nil }
        return editableTasks.first { $0.id == activeTaskID }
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

private struct MacAccountMenu: View {
    let store: PlanoraStore
    let openProfile: () -> Void
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(action: openProfile) {
                HStack(spacing: 10) {
                    ProfileAvatarView(name: store.userName, size: 34)
                    Text(store.userName.isEmpty ? String(localized: "Profile") : store.userName)
                        .font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .macMenuHoverStyle()

            Divider().padding(.horizontal, 8)

            Button(action: openSettings) {
                HStack {
                    Label(String(localized: "Settings"), systemImage: "gearshape")
                    Spacer()
                    Text("⌘,")
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(",", modifiers: .command)
            .macMenuHoverStyle()
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.separator.opacity(0.7), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.14), radius: 18, y: 8)
    }
}

private struct MacHelpMenu: View {
    @Environment(\.locale) private var locale
    @State private var selectedCategory: HelpMenuDestination?

    var body: some View {
        VStack(spacing: 0) {
            helpButton(zh: "帮助中心", en: "Help Center", symbol: "questionmark.circle", category: nil)
            Divider().padding(.horizontal, 8)
            helpButton(zh: "开始使用", en: "Get Started", symbol: "sparkles", category: "start")
            helpButton(zh: "ManageBac 同步", en: "ManageBac Sync", symbol: "arrow.triangle.2.circlepath", category: "managebac")
            helpButton(zh: "故障排查", en: "Troubleshooting", symbol: "wrench.and.screwdriver", category: "trouble")
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.separator.opacity(0.7), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.14), radius: 18, y: 8)
        .sheet(item: $selectedCategory) { destination in
            HelpCenterView(initialCategory: destination.category, standalone: true)
        }
    }

    private func helpButton(zh: String, en: String, symbol: String, category: String?) -> some View {
        Button {
            selectedCategory = HelpMenuDestination(category: category)
        } label: {
            HStack {
                Label(locale.language.languageCode?.identifier == "zh" ? zh : en, systemImage: symbol)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .macMenuHoverStyle()
    }
}

private struct HelpMenuDestination: Identifiable {
    let id = UUID()
    let category: String?
}

private struct MacMenuHoverModifier: ViewModifier {
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.07) : .clear)
                    .shadow(color: .black.opacity(isHovered ? 0.08 : 0), radius: 7, y: 2)
            }
            .onHover { isHovered = $0 }
    }
}

private extension View {
    func macMenuHoverStyle() -> some View {
        modifier(MacMenuHoverModifier())
    }
}

private struct MacProfileView: View {
    @Bindable var store: PlanoraStore
    @Environment(\.openSettings) private var openSettings
    @State private var isShowingPhotosPicker = false
    @State private var isChoosingAvatarFile = false
    @State private var selectedAvatarItem: PhotosPickerItem?
    @State private var avatarError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 18) {
                    Menu {
                        Button(String(localized: "Choose from Photos"), systemImage: "photo.on.rectangle") {
                            DispatchQueue.main.async {
                                isShowingPhotosPicker = true
                            }
                        }
                        Button(String(localized: "Choose Image File"), systemImage: "folder") {
                            DispatchQueue.main.async {
                                isChoosingAvatarFile = true
                            }
                        }
                        if ProfileAvatarStorage.hasCustomAvatar {
                            Divider()
                            Button(String(localized: "Use Initials"), systemImage: "person.crop.circle") {
                                removeAvatar()
                            }
                        }
                    } label: {
                        ProfileAvatarView(name: store.userName, size: 72)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "pencil")
                                    .font(.caption.weight(.semibold))
                                    .frame(width: 24, height: 24)
                                    .background(.regularMaterial, in: Circle())
                            }
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(String(localized: "Change Profile Photo"))
                    .contextMenu {
                        if ProfileAvatarStorage.hasCustomAvatar {
                            Button(String(localized: "Use Initials"), systemImage: "person.crop.circle") {
                                removeAvatar()
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text(store.userName.isEmpty ? String(localized: "Profile") : store.userName)
                            .font(.largeTitle.bold())
                        Text(verbatim: "\(store.curriculum.badge) · \(String(localized: "Learning Space"))")
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button(String(localized: "Settings"), systemImage: "gearshape") {
                        openSettings()
                    }
                    .buttonStyle(.glass)
                }

                GroupBox(String(localized: "Profile")) {
                    VStack(spacing: 0) {
                        HStack(spacing: 18) {
                            Text(String(localized: "Name"))
                            Spacer()
                            TextField(String(localized: "Name"), text: Binding(
                                get: { store.userName },
                                set: { store.updateUserName($0) }
                            ))
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 260)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 12)

                        Divider()

                        HStack(spacing: 18) {
                            Text(String(localized: "Curriculum"))
                            Spacer()
                            Picker(String(localized: "Curriculum"), selection: Binding(
                                get: { store.curriculum },
                                set: { store.selectCurriculum($0) }
                            )) {
                                ForEach(Curriculum.allCases) { curriculum in
                                    Text(curriculum.title).tag(curriculum)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 300)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 12)
                    }
                }

                Text(String(localized: "Your profile stays on this device."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(28)
        }
        .background(store.appearanceSettings.rainyGlass.isActiveToday ? Color.clear : Color(nsColor: .windowBackgroundColor))
        .photosPicker(
            isPresented: $isShowingPhotosPicker,
            selection: $selectedAvatarItem,
            matching: .images,
            preferredItemEncoding: .compatible
        )
        .fileImporter(
            isPresented: $isChoosingAvatarFile,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false
        ) { result in
            do {
                guard let url = try result.get().first else { return }
                try ProfileAvatarStorage.save(from: url)
            } catch {
                avatarError = error.localizedDescription
            }
        }
        .onChange(of: selectedAvatarItem) { _, item in
            guard let item else { return }
            Task { await updateAvatar(from: item) }
        }
        .alert(String(localized: "Avatar Update Failed"), isPresented: Binding(
            get: { avatarError != nil },
            set: { if !$0 { avatarError = nil } }
        )) {
            Button(String(localized: "OK"), role: .cancel) { avatarError = nil }
        } message: {
            Text(avatarError ?? "")
        }
    }

    private func removeAvatar() {
        do {
            try ProfileAvatarStorage.remove()
        } catch {
            avatarError = error.localizedDescription
        }
    }

    private func updateAvatar(from item: PhotosPickerItem) async {
        do {
            let data: Data?
            if let raw = try await item.loadTransferable(type: Data.self) {
                data = raw
            } else {
                data = try await item.loadTransferable(type: MacPickedAvatarFile.self)?.data
            }
            guard let data else {
                throw CocoaError(.fileReadCorruptFile)
            }
            try ProfileAvatarStorage.save(data: data)
        } catch {
            avatarError = error.localizedDescription
        }
        selectedAvatarItem = nil
    }
}

private struct MacPickedAvatarFile: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            Self(data: try Data(contentsOf: received.file))
        }
    }
}

private struct MacDeletedTaskUndoBanner: View {
    let count: Int
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "trash")
            Text(PlanoraLocalization.format(String(localized: "tasks_deleted_format"), count))
            Button(String(localized: "Undo"), action: undo)
                .buttonStyle(.borderedProminent)
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .shadow(radius: 8, y: 3)
    }
}
#endif

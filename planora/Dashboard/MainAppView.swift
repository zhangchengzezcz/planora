import SwiftData
import SwiftUI

struct MainAppView: View {
    @Bindable var store: PlanoraStore
    @Environment(\.modelContext) private var modelContext
    @State private var isShowingCreateFlow = false
    @State private var lastContentTab: MainTab = .home

    var body: some View {
#if os(macOS)
        MacMainView(store: store)
#else
        TabView(selection: $store.selectedTab) {
            Tab(String(localized: "Home"), systemImage: "house.fill", value: MainTab.home) {
                NavigationStack {
                    HomeDashboardView(store: store) {
                        presentCreateFlow()
                    }
                }
            }

            Tab(String(localized: "Tasks"), systemImage: "checklist", value: MainTab.tasks) {
                NavigationStack {
                    TaskListView(store: store)
                }
            }

            if #available(iOS 27.0, *) {
                Tab(String(localized: "New"), systemImage: "plus", value: MainTab.create, role: .prominent) {
                    NavigationStack {
                        CreateTabPlaceholder()
                    }
                }
            } else {
                Tab(String(localized: "New"), systemImage: "plus", value: MainTab.create) {
                    NavigationStack {
                        CreateTabPlaceholder()
                    }
                }
            }

            Tab(String(localized: "Courses"), systemImage: "books.vertical.fill", value: MainTab.courses) {
                NavigationStack {
                    CoursesWorkspaceView(store: store)
                }
            }

            Tab("AI", systemImage: "sparkles", value: MainTab.ai) {
                NavigationStack {
                    iOSIntelligenceView(store: store)
                }
            }

        }
        .tint(Color.planoraDeepGreen)
        .background(PlanoraBackground())
        .onChange(of: store.selectedTab) { _, selectedTab in
            if selectedTab == .create {
                presentCreateFlow()
                store.selectedTab = lastContentTab
            } else {
                lastContentTab = selectedTab
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: PlanoraAIResearchRoute.notification)) { _ in
            store.selectedTab = .ai
            lastContentTab = .ai
        }
        .fullScreenCover(isPresented: $isShowingCreateFlow) {
            NavigationStack {
                CreateTaskView(
                    store: store,
                    onClose: {
                        isShowingCreateFlow = false
                    },
                    onComplete: {
                        isShowingCreateFlow = false
                        store.selectedTab = .home
                        lastContentTab = .home
                    }
                )
            }
        }
        .overlay(alignment: .bottom) {
            if let undo = store.pendingDeletionUndo {
                DeletedTaskUndoBanner(count: undo.count) {
                    restore(undo)
                }
                .padding(.horizontal, PlanoraTheme.pageHorizontalPadding)
                .padding(.bottom, 82)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: store.pendingDeletionUndo?.id)
        .background {
            ManageBacAutomaticSyncHost(store: store)
        }
#endif
    }

    private func presentCreateFlow() {
        isShowingCreateFlow = true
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

private struct DeletedTaskUndoBanner: View {
    let count: Int
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "trash.fill")
                .foregroundStyle(.secondary)

            Text(PlanoraLocalization.format(String(localized: "tasks_deleted_format"), count))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.planoraInk)

            Spacer()

            Button(String(localized: "Undo"), action: undo)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.planoraBlue)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.planoraGlassStroke, lineWidth: 1))
        .shadow(color: Color.black.opacity(0.12), radius: 16, y: 6)
    }
}

private struct CreateTabPlaceholder: View {
    var body: some View {
        PlanoraBackground()
            .ignoresSafeArea()
    }
}

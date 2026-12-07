import Combine
import SwiftData
import SwiftUI

struct ManageBacAutomaticSyncHost: View {
    private static let automaticSyncInterval = ManageBacSyncPolicy.quickInterval

    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: ManageBacWebSession?
    @State private var snapshot = ManageBacConnectionStorage.load()
    @State private var lastAttemptDate: Date?
    @State private var isSyncing = false

    let store: PlanoraStore

    var body: some View {
        Group {
            if let session, isSyncing {
                ManageBacWebView(session: session)
                    .frame(width: 1024, height: 768)
                    .frame(width: 1, height: 1)
                    .clipped()
                    .opacity(0.001)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .task {
            try? ManageBacTaskImporter.reconcileStoredAssessmentCompletion(in: modelContext)
            refreshStoredCourseMetadata()
            synchronizeIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: .manageBacConnectionDidChange)) { _ in
            let previousHost = snapshot?.schoolHost
            let previousConnectionID = snapshot?.connectionID
            snapshot = ManageBacConnectionStorage.load()
            if snapshot == nil || snapshot?.schoolHost != previousHost || snapshot?.connectionID != previousConnectionID {
                session?.teardown()
                session = nil
                isSyncing = false
                lastAttemptDate = nil
            }
            synchronizeIfNeeded()
        }
        .onReceive(Timer.publish(every: Self.automaticSyncInterval, on: .main, in: .common).autoconnect()) { _ in
            synchronizeIfNeeded()
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            synchronizeIfNeeded()
        }
        .onChange(of: session?.phase) { _, newPhase in
            switch newPhase {
            case .completed, .failed, .needsLogin:
                isSyncing = false
                session?.teardown()
                session = nil
            default:
                break
            }
        }
    }

    private func synchronizeIfNeeded() {
        // iOS suspends WebKit work after the app leaves the foreground. The
        // active-phase check also ensures a due sync is resumed on return.
        guard scenePhase == .active else { return }
        guard !isSyncing, let snapshot else { return }

        guard let syncMode = ManageBacSyncPolicy.automaticMode(connection: snapshot, lastAttempt: lastAttemptDate, now: Date()) else { return }

        isSyncing = true
        lastAttemptDate = Date()
        let currentTasks = (try? modelContext.fetch(FetchDescriptor<PlanoraTask>())) ?? []
        let newSession = ManageBacWebSession()
        newSession.taskInstructionChecks = ManageBacTaskInstructions.cachedChecks(for: currentTasks, schoolHost: snapshot.schoolHost)
        newSession.onSnapshotReady = { incoming in
            guard snapshot.belongsToSameConnection(as: ManageBacConnectionStorage.load()) else { throw CancellationError() }
            return try importSnapshot(incoming)
        }
        session = newSession
        newSession.startSilentSync(snapshot: snapshot, syncMode: syncMode)
    }

    private func refreshStoredCourseMetadata() {
        guard (try? ManageBacTaskImporter.refreshStoredCourseMetadata(in: modelContext)) != nil else { return }
        let importedCourses = (try? modelContext.fetch(FetchDescriptor<PlanoraCourse>())) ?? []
        for course in importedCourses where course.externalSource == .manageBac && !course.isArchived {
            store.addCustomSubject(course.displayName)
        }
    }

    private func importSnapshot(_ snapshot: ManageBacSyncSnapshot) throws -> ManageBacImportSummary {
        guard ManageBacConnectionStorage.load()?.schoolHost == snapshot.schoolHost else {
            throw CancellationError()
        }
        let currentTasks = (try? modelContext.fetch(FetchDescriptor<PlanoraTask>())) ?? []
        let summary = try ManageBacTaskImporter.importSnapshot(
            snapshot,
            currentCurriculum: store.curriculum,
            existingTasks: currentTasks,
            into: modelContext
        )
        let importedCourses = (try? modelContext.fetch(FetchDescriptor<PlanoraCourse>())) ?? []
        for course in importedCourses where course.externalSource == .manageBac && !course.isArchived {
            store.addCustomSubject(course.displayName)
        }
        let refreshedTasks = (try? modelContext.fetch(FetchDescriptor<PlanoraTask>())) ?? currentTasks
        PlanoraTaskPersistence.reconcile(tasks: refreshedTasks)
        return summary
    }
}

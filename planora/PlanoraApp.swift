import SwiftData
import SwiftUI
#if os(macOS)
import AppKit
#endif

@main
struct PlanoraApp: App {
#if os(iOS)
    @UIApplicationDelegateAdaptor(PlanoraAppDelegate.self) private var appDelegate
#else
    @NSApplicationDelegateAdaptor(PlanoraAppDelegate.self) private var appDelegate
#endif
    @MainActor private final class Workspace {
        let store = PlanoraStore()
        let persistence = Result { try PlanoraPersistence.makeContainer() }
    }

    #if os(macOS)
    @State private var workspace: Workspace?
    #else
    @Environment(\.scenePhase) private var scenePhase
    @State private var workspace: Workspace? = Workspace()
    #endif

    @ViewBuilder
    private func storedContent<Content: View>(@ViewBuilder content: (PlanoraStore) -> Content) -> some View {
        if let workspace {
            switch workspace.persistence {
            case .success(let container):
                content(workspace.store).modelContainer(container)
            case .failure(let error):
                ContentUnavailableView {
                    Label("Unable to Open Local Data", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text("Your existing data has not been deleted. Quit Planora and check your backup before trying again.")
                    Text(error.localizedDescription)
                }
            }
        } else {
            ProgressView()
        }
    }

#if os(macOS)
    @StateObject private var softwareUpdater = MacSoftwareUpdater.shared
    @AppStorage(PlanoraPrivacyConsent.key) private var privacyRevision = 0
    @AppStorage(PlanoraPrivacyConsent.whatsNewVersionKey) private var seenWhatsNewVersion = ""
    @State private var acceptsAgreement = false
    private var needsWelcome: Bool {
        PlanoraPrivacyConsent.shouldPresent(acceptedRevision: privacyRevision, seenVersion: seenWhatsNewVersion)
    }
    private var accepted: Bool { !needsWelcome }
    private var isUpgrade: Bool { privacyRevision > 0 || PlanoraStorage.hasExistingProfile }

    var body: some Scene {
        Window("Planora", id: "main") {
            Group {
                if accepted {
                    storedContent { store in
                        ContentView(store: store)
                            .background(MacMainWindowLifecycle())
                            .background(MacMenuBarInstaller(store: store))
                    }
                } else {
                    PlanoraPrivacyPresentation(welcome: PlanoraPrivacyWelcome(hasAgreed: $acceptsAgreement, onContinue: {
                        guard isUpgrade || acceptsAgreement else { return }
                        privacyRevision = PlanoraPrivacyConsent.revision
                        seenWhatsNewVersion = PlanoraPrivacyConsent.currentReleaseVersion
                    }, onDecline: {
                        MacMainWindowLifecycle.isTerminating = true
                        NSApp.terminate(nil)
                    }, isUpgrade: isUpgrade))
                    .frame(width: 1120, height: 760)
                }
            }
            .task(id: accepted) {
                guard accepted else { return }
                if workspace == nil { workspace = Workspace() }
                softwareUpdater.start()
            }
        }
        .defaultSize(width: 1180, height: 760)
        .windowToolbarStyle(.unified)
        .commands {
            ToolbarCommands()
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    softwareUpdater.checkForUpdates()
                }
                .disabled(!accepted || !softwareUpdater.canCheckForUpdates)
            }
            CommandGroup(replacing: .newItem) {
                Button(String(localized: "New Task")) {
                    NotificationCenter.default.post(name: .planoraCreateTask, object: nil)
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(!accepted)
            }
        }

        Settings {
            Group {
                if accepted {
                    storedContent { MacSettingsView(store: $0) }
                } else {
                    ContentUnavailableView(IntelligenceSettingsView.title("Agreement Required", "请先阅读使用协议"),
                        systemImage: "lock", description: Text(IntelligenceSettingsView.title(
                            "Open the Planora window to review the agreement.", "请在 Planora 主窗口查看协议。")))
                }
            }
            .frame(width: 620, height: 520)
        }

    }
#else
    var body: some Scene {
        WindowGroup {
            storedContent { ContentView(store: $0) }
                .task {
                    await LocalAIModelManager.shared.restoreDownloads()
                }
                .onChange(of: scenePhase) { _, phase in
                    guard phase != .active else { return }
                    Task {
                        await LocalAIRuntimeFactory.shared?.unload()
                    }
                }
        }
    }
#endif
}

#if os(macOS)
extension Notification.Name {
    static let planoraCreateTask = Notification.Name("planora.create-task")
    static let planoraEditTask = Notification.Name("planora.edit-task")
}
#endif

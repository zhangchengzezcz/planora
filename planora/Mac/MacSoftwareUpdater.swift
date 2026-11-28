#if os(macOS)
import Combine
import Sparkle
import SwiftUI

@MainActor
final class MacSoftwareUpdater: ObservableObject {
    static let shared = MacSoftwareUpdater()

    @Published private(set) var canCheckForUpdates = false
    @Published private(set) var automaticallyChecksForUpdates = false
    @Published private(set) var automaticallyDownloadsUpdates = false
    @Published private(set) var lastUpdateCheckDate: Date?

    private let controller: SPUStandardUpdaterController
    private let downloadDelegate = MacUpdateDownloadDelegate()
    private var hasStarted = false

    private init() {
        controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: downloadDelegate, userDriverDelegate: nil)
        let updater = controller.updater
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheckForUpdates)
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automaticallyChecksForUpdates)
        updater.publisher(for: \.automaticallyDownloadsUpdates).assign(to: &$automaticallyDownloadsUpdates)
        updater.publisher(for: \.lastUpdateCheckDate).assign(to: &$lastUpdateCheckDate)
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        downloadDelegate.bridge.start()
        controller.startUpdater()
    }

    func checkForUpdates() {
        guard canCheckForUpdates else { return }
        controller.checkForUpdates(nil)
    }

    func setAutomaticChecks(_ enabled: Bool) {
        controller.updater.automaticallyChecksForUpdates = enabled
    }

    func setAutomaticDownloads(_ enabled: Bool) {
        controller.updater.automaticallyDownloadsUpdates = enabled
    }
}

@MainActor
private final class MacUpdateDownloadDelegate: NSObject, SPUUpdaterDelegate {
    let bridge = MacUpdateDownloadBridge()

    func updater(_ updater: SPUUpdater, willDownloadUpdate item: SUAppcastItem, with request: NSMutableURLRequest) {
        guard let source = item.fileURL, request.url == source,
              let local = bridge.route(url: source, length: item.contentLength, version: item.versionString) else { return }
        request.url = local
        request.timeoutInterval = 300
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        bridge.cancelSession()
    }
}

struct MacSoftwareUpdateSettings: View {
    @ObservedObject private var updater = MacSoftwareUpdater.shared
    @AppStorage(LocalAIDownloadPolicy.parallelKey) private var parallelDownloads = true
    @AppStorage(LocalAIDownloadPolicy.connectionsKey) private var connections = LocalAIDownloadPolicy.maximumConnections
    private var t: (String, String) -> String { IntelligenceSettingsView.title }

    var body: some View {
        Form {
            Section("Software Update") {
                LabeledContent("Version", value: version)
                if let date = updater.lastUpdateCheckDate {
                    LabeledContent("Last Checked") {
                        Text(date, format: .dateTime.month().day().hour().minute())
                    }
                }
                Button("Check for Updates…", systemImage: "arrow.triangle.2.circlepath") {
                    updater.checkForUpdates()
                }
                .disabled(!updater.canCheckForUpdates)
            }
            Section {
                Toggle("Automatically Check for Updates", isOn: Binding(
                    get: { updater.automaticallyChecksForUpdates },
                    set: updater.setAutomaticChecks
                ))
                Toggle("Download Updates Automatically", isOn: Binding(
                    get: { updater.automaticallyDownloadsUpdates },
                    set: updater.setAutomaticDownloads
                ))
                .disabled(!updater.automaticallyChecksForUpdates)
            }
            Section(t("Downloads", "下载")) {
                Toggle(t("Parallel Downloads", "多线程下载"), isOn: $parallelDownloads)
                Stepper(value: $connections, in: 1...LocalAIDownloadPolicy.maximumConnections) {
                    LabeledContent(t("Maximum Parallel Connections", "最大并行连接数"), value: String(connections))
                }
                .disabled(!parallelDownloads)
                if !parallelDownloads {
                    Label(t("Downloads may take longer with one connection. For faster downloads, keep parallel downloads on.",
                            "关闭后将使用单连接下载，下载时间可能更长。建议保持开启。"),
                          systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Software Update")
    }

    private var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] as? String ?? "-") (\(info["CFBundleVersion"] as? String ?? "-"))"
    }
}
#endif

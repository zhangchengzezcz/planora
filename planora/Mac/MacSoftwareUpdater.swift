#if os(macOS)
import AppKit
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

    private let updater: SPUUpdater
    private let driver: MacUpdateUserDriver
    private let downloadDelegate: MacUpdateDownloadDelegate
    private var hasStarted = false

    private init() {
        let bridge = MacUpdateDownloadBridge()
        let driver = MacUpdateUserDriver(bridge: bridge)
        let downloadDelegate = MacUpdateDownloadDelegate(bridge: bridge)
        self.driver = driver
        self.downloadDelegate = downloadDelegate
        updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: downloadDelegate)
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheckForUpdates)
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automaticallyChecksForUpdates)
        updater.publisher(for: \.automaticallyDownloadsUpdates).assign(to: &$automaticallyDownloadsUpdates)
        updater.publisher(for: \.lastUpdateCheckDate).assign(to: &$lastUpdateCheckDate)
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        downloadDelegate.bridge.start()
        do { try updater.start() }
        catch { NSLog("Planora could not start Sparkle: %@", error.localizedDescription) }
    }

    func checkForUpdates() {
        guard canCheckForUpdates else { return }
        updater.checkForUpdates()
    }

    func setAutomaticChecks(_ enabled: Bool) {
        updater.automaticallyChecksForUpdates = enabled
    }

    func setAutomaticDownloads(_ enabled: Bool) {
        updater.automaticallyDownloadsUpdates = enabled
    }
}

@MainActor
private final class MacUpdateDownloadDelegate: NSObject, SPUUpdaterDelegate {
    let bridge: MacUpdateDownloadBridge
    init(bridge: MacUpdateDownloadBridge) { self.bridge = bridge }

    func updater(_ updater: SPUUpdater, willDownloadUpdate item: SUAppcastItem, with request: NSMutableURLRequest) {
        guard let source = item.fileURL, request.url == source,
              let local = bridge.route(url: source, length: item.contentLength, version: item.versionString) else { return }
        request.url = local
        request.timeoutInterval = 300
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        bridge.cancelSession()
    }

    func userDidCancelDownload(_ updater: SPUUpdater) {
        bridge.cancelDownloadAndDiscard()
    }
}

@MainActor
private final class MacUpdateUserDriver: SPUStandardUserDriver {
    private let bridge: MacUpdateDownloadBridge
    private var panel: NSPanel?
    private var directMeter: DownloadMeter?
    private var cancellation: (() -> Void)?

    init(bridge: MacUpdateDownloadBridge) {
        self.bridge = bridge
        super.init(hostBundle: .main, delegate: nil)
    }

    override func showDownloadInitiated(cancellation: @escaping () -> Void) {
        closeTransfer()
        self.cancellation = cancellation
        if bridge.routedMeter == nil {
            let meter = DownloadMeter()
            meter.beginRequest()
            bridge.monitor.start(meter)
            directMeter = meter
        }
        let view = MacUpdateTransferView(monitor: bridge.monitor) { [weak self] in
            let cancel = self?.cancellation
            self?.closeTransfer()
            cancel?()
        }
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 192),
                             styleMask: [.titled], backing: .buffered, defer: false)
        window.title = IntelligenceSettingsView.title("Software Update", "软件更新")
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.contentView = NSHostingView(rootView: view)
        window.center()
        panel = window
        window.makeKeyAndOrderFront(nil)
    }

    override func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        if let directMeter {
            directMeter.setProgress(directMeter.read().received, total: Int64(clamping: expectedContentLength))
        }
    }

    override func showDownloadDidReceiveData(ofLength length: UInt64) {
        // Sparkle's loopback copy is not network throughput.
        guard bridge.routedMeter == nil, let directMeter else { return }
        directMeter.receive(Int64(clamping: length))
        let reading = directMeter.read()
        directMeter.setProgress(reading.received, total: reading.total)
    }

    override func showDownloadDidStartExtractingUpdate() {
        closeTransfer()
        super.showDownloadDidStartExtractingUpdate()
    }

    override func showUpdateInFocus() {
        if let panel { panel.makeKeyAndOrderFront(nil) }
        else { super.showUpdateInFocus() }
    }

    override func dismissUpdateInstallation() {
        closeTransfer()
        super.dismissUpdateInstallation()
    }

    private func closeTransfer() {
        if let directMeter { bridge.monitor.finish(directMeter) }
        directMeter = nil
        cancellation = nil
        panel?.close()
        panel = nil
    }
}

private struct MacUpdateTransferView: View {
    let monitor: DownloadMonitor
    let cancel: () -> Void
    @State private var confirmsCancellation = false
    var body: some View {
        let t = IntelligenceSettingsView.title
        let value = monitor.reading
        VStack(alignment: .leading, spacing: 12) {
            Label(t("Downloading Planora", "正在下载 Planora"), systemImage: "arrow.down.circle")
                .font(.headline)
            if value.total > 0 {
                ProgressView(value: Double(min(value.completed, value.total)), total: Double(value.total))
                Text(ByteCountFormatter.string(fromByteCount: value.completed, countStyle: .file) + " / " +
                    ByteCountFormatter.string(fromByteCount: value.total, countStyle: .file))
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
            DownloadRateLabel(monitor: monitor)
            HStack {
                Spacer()
                Button(String(localized: "Cancel")) { confirmsCancellation = true }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 460)
        .confirmationDialog(t("Cancel the update download?", "取消更新下载？"), isPresented: $confirmsCancellation, titleVisibility: .visible) {
            Button(t("Cancel Download", "取消下载"), role: .destructive, action: cancel)
            Button(t("Keep Downloading", "继续下载"), role: .cancel) {}
        } message: {
            Text(t("The downloaded update files will be removed. Your installed app and data will stay unchanged.",
                   "将删除本次已下载的更新文件，不影响已安装的应用和本机数据。"))
        }
    }
}

struct MacSoftwareUpdateSettings: View {
    @ObservedObject private var updater = MacSoftwareUpdater.shared
    @AppStorage(LocalAIDownloadPolicy.parallelKey) private var parallelDownloads = true
    @AppStorage(LocalAIDownloadPolicy.connectionsKey) private var connections = LocalAIDownloadPolicy.maximumConnections
    @AppStorage(DownloadProxyMode.modeKey) private var proxyMode = DownloadProxyMode.automatic.rawValue
    @AppStorage(DownloadProxyMode.customURLKey) private var customProxyURL = ""
    @State private var detectedProxy = ""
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
            Section(t("Downloads & Proxy", "下载与代理加速")) {
                Toggle(t("Parallel Downloads", "多线程分段加速"), isOn: $parallelDownloads)
                Stepper(value: $connections, in: 1...LocalAIDownloadPolicy.maximumConnections) {
                    LabeledContent(t("Maximum Parallel Connections", "最大并行连接数"), value: String(connections))
                }
                .disabled(!parallelDownloads)
                Picker(t("Proxy Mode", "代理模式"), selection: $proxyMode) {
                    Text(t("Automatic (System / Clash / Stash)", "自动适配（系统 / Clash / Stash）")).tag(DownloadProxyMode.automatic.rawValue)
                    Text(t("Direct (No Proxy)", "直连（不使用代理）")).tag(DownloadProxyMode.direct.rawValue)
                    Text(t("Custom Proxy", "自定义代理")).tag(DownloadProxyMode.custom.rawValue)
                }
                if proxyMode == DownloadProxyMode.custom.rawValue {
                    TextField(t("Proxy URL (e.g. http://127.0.0.1:7890)", "代理地址（例如 http://127.0.0.1:7890）"),
                              text: $customProxyURL)
                        .textFieldStyle(.roundedBorder)
                }
                LabeledContent(t("Detected Route", "当前生效路由")) {
                    Text(detectedProxy == "direct" ? t("Direct", "直连") : (detectedProxy.isEmpty ? t("Detecting…", "检测中…") : detectedProxy))
                        .foregroundStyle(.secondary)
                }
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
        .task(id: "\(proxyMode)-\(customProxyURL)") {
            detectedProxy = await Task.detached(priority: .utility) { DownloadProxyResolver.resolve().summary }.value
        }
    }

    private var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] as? String ?? "-") (\(info["CFBundleVersion"] as? String ?? "-"))"
    }
}
#endif

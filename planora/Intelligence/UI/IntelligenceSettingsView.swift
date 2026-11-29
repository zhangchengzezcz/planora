import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)
struct IntelligenceSettingsView: View {
    @Bindable var manager: LocalAIModelManager
    var showsPriorityMode = false
    @State private var backendStore = AIBackendStore.shared
    @AppStorage(AIPriorityMode.storageKey) private var priorityMode = AIPriorityMode.automatic
    @AppStorage(AIWebSearchSettings.tavilyAPIKey) private var tavilyAPIKey = ""
    @AppStorage(AIWebSearchSettings.braveAPIKey) private var braveAPIKey = ""
    @AppStorage(AIWebSearchSettings.googleAPIKey) private var googleAPIKey = ""
    @AppStorage(AIWebSearchSettings.googleCX) private var googleCX = ""
    @State private var importError: String?
    @State private var importingModel: LocalAIModelManifest?
    @State private var showsImporter = false
    @State private var activityModelID: String?
    @State private var confirmation: Confirmation?
    @State private var selectedVersions: [String: String] = [:]
    @State private var resolvedProxySummary: String?
    @State private var editingProfile: ExternalAPIEditorState?
    @State private var testingProfileID: UUID?
    @State private var testResults: [UUID: String] = [:]
    @State private var chinaQwenKeyDraft = ""
    @State private var chinaQwenSaved = false

    private struct ExternalAPIEditorState: Identifiable {
        let id = UUID()
        let existing: AIExternalAPIProfile?
    }

    private enum Confirmation {
        case delete(LocalAIModelManifest)
        case cancel(LocalAIModelManifest)
        case replace(LocalAIModelManifest)

        var title: String {
            switch self {
            case .delete: IntelligenceSettingsView.title("Delete AI Model?", "删除 AI 模型？")
            case .cancel: IntelligenceSettingsView.title("Cancel the model download?", "取消模型下载？")
            case .replace: IntelligenceSettingsView.title("Replace the installed model?", "更换已安装的模型？")
            }
        }
    }

    nonisolated static func title(_ english: String, _ chinese: String) -> String {
        PlanoraLocalization.preferredLocale.language.languageCode?.identifier == "zh" ? chinese : english
    }

    var body: some View {
        Form {
            if showsPriorityMode {
                Section(Self.title("Task Priority", "任务优先级")) {
                    Picker(Self.title("Priority Mode", "优先级模式"), selection: $priorityMode) {
                        Text(Self.title("Automatic", "自动")).tag(AIPriorityMode.automatic)
                        Text(Self.title("Manual", "手动")).tag(AIPriorityMode.manual)
                    }
                }
            }
            Section {
                appleBackendRow(
                    title: Self.title("Apple On-Device Model (Siri AI)", "Apple 本地模型（Siri AI · Foundation Models）"),
                    subtitle: AppleFoundationModelEngine.availabilityDescription(backendStore.appleAvailability, isChinaMode: false),
                    symbol: "apple.intelligence",
                    isReady: backendStore.appleAvailability.isAvailable,
                    isActive: backendStore.activeBackend == .appleSiriLocal
                ) {
                    backendStore.select(.appleSiriLocal)
                }

                VStack(alignment: .leading, spacing: 8) {
                    appleBackendRow(
                        title: Self.title("China Mainland AI (Alibaba Qwen Direct)", "中国大陆 AI（通义千问 Qwen 直连）"),
                        subtitle: backendStore.hasChinaQwenKey
                            ? Self.title("API key saved · Direct domestic connection (\(backendStore.chinaQwenModel), no proxy needed).",
                                         "已配置阿里云百炼密钥 · 国内直连（\(backendStore.chinaQwenModel)，无需代理）。")
                            : Self.title("Not configured. Enter an Alibaba DashScope API key below for direct China mainland access.",
                                         "未配置密钥。在下方填入阿里云百炼通义千问 API Key 后可国内直连使用。"),
                        symbol: "sparkles.rectangle.stack",
                        isReady: backendStore.hasChinaQwenKey,
                        isActive: backendStore.activeBackend == .appleChinaMainland
                    ) {
                        backendStore.select(.appleChinaMainland)
                    }

                    HStack(spacing: 8) {
                        SecureField(
                            Self.title("Alibaba Qwen (DashScope) API Key", "阿里云百炼通义千问 API Key（存钥匙串）"),
                            text: $chinaQwenKeyDraft
                        )
                        Picker("", selection: $backendStore.chinaQwenModel) {
                            Text("qwen-plus").tag("qwen-plus")
                            Text("qwen-turbo").tag("qwen-turbo")
                            Text("qwen-max").tag("qwen-max")
                        }
                        .labelsHidden()
                        .frame(width: 112)
                        Button(chinaQwenSaved ? Self.title("Saved", "已保存") : Self.title("Save", "保存")) {
                            backendStore.saveChinaQwenKey(chinaQwenKeyDraft)
                            chinaQwenSaved = true
                            Task {
                                try? await Task.sleep(for: .seconds(1.5))
                                chinaQwenSaved = false
                            }
                        }
                        .controlSize(.small)
                    }
                }
            } header: {
                Text(Self.title("Apple On-Device & China Mainland AI", "Apple 本地模型与中国大陆 AI"))
            } footer: {
                Text(Self.title(
                    "macOS exposes a single on-device Foundation Model (Siri AI) whose regional behavior is managed by macOS. China Mainland AI above connects directly to Alibaba Qwen using your own DashScope API key and only turns green after a key is saved.",
                    "macOS 仅对外提供一个系统端侧 Foundation 模型（Siri AI，地区策略由系统统一管理）；下方「中国大陆 AI」为独立的国内通义千问直连接口，仅在保存密钥后亮绿灯，两者互不混淆。"
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section {
                if backendStore.profiles.isEmpty {
                    Text(Self.title(
                        "Import DeepSeek, OpenAI (GPT), Qwen, Kimi, GLM, Ollama, or any OpenAI-compatible API. Keys are stored in macOS Keychain.",
                        "支持导入 DeepSeek、OpenAI (GPT)、通义千问、Kimi、智谱 GLM、本机 Ollama 或任意 OpenAI 兼容接口；密钥安全存于 macOS 钥匙串。"
                    ))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                } else {
                    ForEach(backendStore.profiles) { profile in
                        externalProfileRow(profile)
                    }
                }
                Button(Self.title("Import Model API…", "导入外部模型 API…"), systemImage: "plus.circle") {
                    editingProfile = ExternalAPIEditorState(existing: nil)
                }
            } header: {
                Text(Self.title("External & Custom Model APIs", "外部模型 API 导入（DeepSeek · GPT 等）"))
            }

            Section {
                HStack {
                    Text(Self.title("Planora Local MLX Engine", "Planora 本机 MLX 离线模型"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if backendStore.activeBackend == .localMLX {
                        Label(Self.title("Active", "当前使用"), systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .symbolRenderingMode(.multicolor)
                    } else {
                        Button(Self.title("Use Local MLX", "切换回本机模型")) {
                            backendStore.select(.localMLX)
                        }
                        .controlSize(.small)
                    }
                }
                ForEach(manager.models) { primary in
                    let variants = manager.variants(for: primary)
                    let state = manager.states[primary.id] ?? .notInstalled
                    let locked = state.isBusy || state == .paused
                    let selected = locked ? manager.downloadTargets[primary.id] ?? primary :
                        variants.first { $0.version == selectedVersions[primary.id] } ?? primary
                    if variants.count > 1 {
                        Picker(Self.title("Model Version", "模型版本"), selection: Binding(
                            get: { selected.version }, set: { selectedVersions[primary.id] = $0 }
                        )) {
                            ForEach(variants, id: \.version) { model in
                                Text(model.displayName.replacingOccurrences(of: "Planora Mini (", with: "").replacingOccurrences(of: ")", with: ""))
                                    .tag(model.version)
                            }
                        }
                        .pickerStyle(.segmented)
                        .disabled(locked || manager.isRemoving || manager.isRefreshing)
                    }
                    modelRow(selected, primary: primary)
                }
            } header: {
                Text(Self.title("Installed on This Mac", "此 Mac 上的离线模型"))
            }
            Section(Self.title("Privacy & Network", "隐私与网络")) {
                LabeledContent {
                    Text(Self.title("On This Mac", "仅在此 Mac 上")).foregroundStyle(.secondary)
                } label: {
                    Label(Self.title("AI Processing", "AI 处理"), systemImage: "lock")
                }
                if let resolvedProxySummary {
                    LabeledContent {
                        Text(resolvedProxySummary == "direct" ? Self.title("Direct", "直连") : resolvedProxySummary)
                            .foregroundStyle(.secondary)
                    } label: {
                        Label(Self.title("Download Route", "下载代理"), systemImage: "network")
                    }
                }
                if let rev = manager.latestRemoteRevision,
                   manager.hasRemoteNewerModel(than: manager.installedModels[LocalAIModelCatalog.miniCPM5.id]?.manifest) {
                    Label(Self.title("A newer model (v\(rev)) is published. Update Planora to download it.",
                                     "线上已发布新版模型 v\(rev)，请先在「软件更新」升级 Planora。"),
                          systemImage: "arrow.up.circle")
                        .font(.callout)
                        .foregroundStyle(Color.accentColor)
                }
            }
            Section {
                LabeledContent {
                    Text(Self.title("Bing · Baidu Baike · Google · Wikipedia · OpenAlex",
                                    "必应 · 百度百科 · Google · 维基百科 · OpenAlex"))
                        .foregroundStyle(.secondary)
                } label: {
                    Label(Self.title("Built-in Search Sources", "内置免密钥检索源"), systemImage: "globe")
                }
                SecureField(Self.title("Google Custom Search API Key (Optional)", "Google 搜索 API Key（可选，完整全网搜索）"), text: $googleAPIKey)
                TextField(Self.title("Google Search Engine ID / CX (Optional)", "Google 搜索引擎 ID / CX（可选）"), text: $googleCX)
                SecureField(Self.title("Tavily API Key (Optional)", "Tavily API 密钥（可选，实时全网检索）"), text: $tavilyAPIKey)
                SecureField(Self.title("Brave Search API Key (Optional)", "Brave Search API 密钥（可选）"), text: $braveAPIKey)
                Text(Self.title(
                    "Bing China and Baidu Baike connect directly in mainland China; Google, Wikipedia, and global Bing automatically adapt to your system or Clash/Stash proxy.",
                    "必应中国与百度百科支持国内直连；Google、维基百科与国际必应自动适配系统及 Clash / Stash 代理。联网搜索默认关闭，仅发送脱敏查询词。"
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            } header: {
                Text(Self.title("Web Search (Optional)", "联网搜索（可选）"))
            }
            if manager.storageUsage.cache > 0 {
                Section(Self.title("Storage", "存储空间")) {
                    LabeledContent(Self.title("Model Cache", "模型缓存"), value: formatted(manager.storageUsage.cache))
                    Button(Self.title("Clear Cache", "清理缓存"), systemImage: "arrow.counterclockwise") {
                        Task { await manager.clearCache() }
                    }
                    .disabled(manager.isRemoving || manager.isRefreshing || manager.states.values.contains(where: \.isBusy))
                }
            }
            if let error = manager.errorMessage ?? importError {
                Section { IntelligenceFeedback(message: error, isError: true) }
            }
        }
        .formStyle(.grouped)
        .task {
            backendStore.refreshAppleAvailability()
            chinaQwenKeyDraft = backendStore.chinaQwenKey() ?? ""
            await manager.refreshModels()
            resolvedProxySummary = await Task.detached(priority: .utility) { DownloadProxyResolver.resolve().summary }.value
            await manager.checkForModelUpdates()
        }
        .sheet(item: $editingProfile) { editor in
            ExternalAPIProfileEditorSheet(
                existing: editor.existing,
                initialKey: editor.existing.flatMap { backendStore.apiKey(for: $0.id) } ?? ""
            ) { profile, key, activate in
                backendStore.upsert(profile, apiKey: key)
                if activate { backendStore.select(.externalAPI(profile.id)) }
                editingProfile = nil
            } onCancel: {
                editingProfile = nil
            }
        }
        .fileImporter(isPresented: $showsImporter, allowedContentTypes: [.folder]) { result in
            guard let model = importingModel else { return }
            importingModel = nil
            do {
                let folder = try result.get()
                importError = nil
                manager.importModel(model, from: folder)
            } catch {
                if (error as NSError).code != NSUserCancelledError { importError = error.localizedDescription }
            }
        }
        .confirmationDialog(confirmation?.title ?? "", isPresented: Binding(
            get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }
        ), titleVisibility: .visible, presenting: confirmation) { item in
            switch item {
            case .delete(let model):
                Button(Self.title("Delete Model", "删除模型"), role: .destructive) {
                    Task { await manager.delete(model.id) }
                }
            case .cancel(let model):
                Button(Self.title("Cancel Download", "取消下载"), role: .destructive) {
                    Task { await manager.cancelDownload(model.id) }
                }
            case .replace(let model):
                Button(Self.title("Download and Replace", "下载并更换")) { manager.download(model) }
            }
            Button(Self.title("Go Back", "返回"), role: .cancel) {}
        } message: { item in
            switch item {
            case .delete(let model):
                Text(model.displayName + "\n" + Self.title("Only model files will be removed.", "只删除模型文件，不影响任务和本机数据。"))
            case .cancel:
                Text(Self.title("The downloaded files for this transfer will be removed. Any installed model will stay available.",
                                "将删除本次已下载的文件，不影响已经安装的模型。"))
            case .replace(let model):
                Text(model.displayName + " · " + formatted(model.downloadSize) + "\n" +
                    Self.title("The current model stays available until the new one has been downloaded and verified.",
                               "新模型下载并校验成功后才会替换旧模型。本机只保留一个版本。"))
            }
        }
    }

    @ViewBuilder private func modelRow(_ model: LocalAIModelManifest, primary: LocalAIModelManifest) -> some View {
        let installed = manager.installedModels[model.id]
        let matches = installed?.manifest.containsSameArtifact(as: model) == true
        VStack(alignment: .leading, spacing: 10) {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.displayName).font(.headline)
                    Text("\(model.parameterCount) · \(model.quantization) · \(formatted(model.downloadSize))")
                        .font(.callout).foregroundStyle(.secondary)
                    if let installed, !matches {
                        if model.isNewer(than: installed.manifest) {
                            Label(Self.title("New version available (in use: \(installed.manifest.displayName))",
                                             "发现新版本（当前使用：\(installed.manifest.displayName)）"),
                                  systemImage: "sparkles")
                                .font(.caption).foregroundStyle(Color.accentColor)
                        } else if model.isOlder(than: installed.manifest) {
                            Text(Self.title("Older version (in use: \(installed.manifest.displayName))",
                                            "较旧版本（当前已装更新版：\(installed.manifest.displayName)）"))
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text(Self.title("In use: \(installed.manifest.displayName)", "当前使用：\(installed.manifest.displayName)"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } icon: {
                Image(systemName: "cpu").foregroundStyle(.tint)
            }
            HStack(spacing: 10) {
                switch manager.states[model.id] ?? .notInstalled {
                case .notInstalled:
                    if manager.isRefreshing {
                        IntelligenceActivityRow(title: Self.title("Checking model…", "正在检查模型…"))
                    } else {
                        Label(Self.title("Not Installed", "未安装"), systemImage: "arrow.down.circle")
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        installButton(model, primary: primary)
                    }
                case .paused:
                    Button(Self.title("Resume", "继续"), systemImage: "play") { manager.resumeDownload(model.id) }
                    Button(String(localized: "Cancel"), systemImage: "xmark") { confirmation = .cancel(model) }
                case .installed, .updateAvailable:
                    if matches {
                        Label(Self.title("In Use", "当前使用"), systemImage: "checkmark.circle.fill")
                            .symbolRenderingMode(.multicolor)
                        Spacer(minLength: 8)
                        Button(role: .destructive) { confirmation = .delete(model) } label: { Image(systemName: "trash") }
                            .help(Self.title("Delete Model", "删除模型"))
                            .accessibilityLabel(Self.title("Delete Model", "删除模型"))
                    } else {
                        installButton(model, primary: primary)
                    }
                case .downloading(let completed, let total):
                    Text("\(formatted(completed)) / \(formatted(total))").font(.caption).monospacedDigit()
                    Button(Self.title("Pause", "暂停"), systemImage: "pause") { Task { await manager.pauseDownload(model.id) } }
                    Button(String(localized: "Cancel"), systemImage: "xmark") { confirmation = .cancel(model) }
                case .verifying:
                    IntelligenceActivityRow(title: Self.title("Verifying model…", "正在校验模型…")) {
                        if manager.downloadMonitors[model.id]?.running == true { confirmation = .cancel(model) }
                        else { Task { await manager.cancelDownload(model.id) } }
                    }
                case .failed:
                    if !matches { installButton(model, primary: primary) }
                    if let target = manager.downloadTargets[model.id] {
                        Button(String(localized: "Cancel"), systemImage: "xmark") { confirmation = .cancel(target) }
                    }
                }
            }
            if case .failed(let message) = manager.states[model.id] {
                IntelligenceFeedback(message: message, isError: true)
            }
            if case .downloading(let completed, let total) = manager.states[model.id] {
                ProgressView(value: Double(completed), total: Double(total))
            }
            if let monitor = manager.downloadMonitors[model.id], monitor.running || !monitor.samples.isEmpty {
                HStack {
                    DownloadRateLabel(monitor: monitor)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(Self.title("Download Activity", "下载活动"), systemImage: "chart.xyaxis.line") {
                        activityModelID = model.id
                    }
                    .labelStyle(.iconOnly)
                    .help(Self.title("Show Download Speed Chart", "查看下载速度曲线"))
                    .popover(isPresented: Binding(get: { activityModelID == model.id },
                        set: { if !$0 { activityModelID = nil } })) {
                        DownloadActivityView(monitor: monitor)
                    }
                }
            }
        }
        .disabled(manager.isRefreshing || manager.isRemoving)
    }

    @ViewBuilder private func installButton(_ model: LocalAIModelManifest, primary: LocalAIModelManifest) -> some View {
        if !model.isLocalImport {
            let installed = manager.installedModels[model.id]
            let isUpdate = installed.map { model.isNewer(than: $0.manifest) } ?? false
            let isDowngrade = installed.map { model.isOlder(than: $0.manifest) } ?? false
            let title = isUpdate ? Self.title("Update Model", "更新模型")
                : (isDowngrade ? Self.title("Switch to Older Version", "切换到旧版")
                   : (installed != nil ? Self.title("Replace Model", "更换模型") : Self.title("Download", "下载")))
            Button(title, systemImage: isDowngrade ? "arrow.counterclockwise.circle" : "arrow.down.circle") {
                if installed != nil { confirmation = .replace(model) }
                else { manager.download(model) }
            }
                .buttonStyle(.borderedProminent)
        }
        Menu {
            Button(Self.title("Import Folder…", "导入文件夹…"), systemImage: "folder.badge.plus") {
                importingModel = model
                showsImporter = true
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuIndicator(.hidden)
        .help(Self.title("More Model Options", "更多模型选项"))
        .accessibilityLabel(Self.title("More Model Options", "更多模型选项"))
    }

    private func formatted(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func appleBackendRow(title: String, subtitle: String, symbol: String, isReady: Bool, isActive: Bool, action: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(isReady ? Color.accentColor : Color.secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title).font(.headline)
                    Circle().fill(isReady ? Color.green : Color.orange).frame(width: 7, height: 7)
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if isActive {
                Label(Self.title("Active", "当前使用"), systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.medium))
                    .symbolRenderingMode(.multicolor)
            } else {
                Button(Self.title("Use", "设为当前"), action: action)
                    .controlSize(.small)
            }
        }
    }

    private func externalProfileRow(_ profile: AIExternalAPIProfile) -> some View {
        let isActive = backendStore.activeBackend == .externalAPI(profile.id)
        let isTesting = testingProfileID == profile.id
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(profile.name).font(.headline)
                        Text(profile.modelName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                    }
                    Text(profile.baseURL)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if isActive {
                    Label(Self.title("Active", "当前使用"), systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.medium))
                        .symbolRenderingMode(.multicolor)
                } else {
                    Button(Self.title("Use", "设为当前")) {
                        backendStore.select(.externalAPI(profile.id))
                    }
                    .controlSize(.small)
                }
                Button {
                    testingProfileID = profile.id
                    testResults[profile.id] = nil
                    let key = backendStore.apiKey(for: profile.id)
                    Task {
                        let result = await OpenAICompatibleClient.testConnection(profile: profile, apiKey: key)
                        await MainActor.run {
                            testingProfileID = nil
                            switch result {
                            case .success(let latency):
                                testResults[profile.id] = "✓ \(Self.title("Connected", "连接成功")) (\(latency))"
                            case .failure(let error):
                                testResults[profile.id] = "✕ \(error.localizedDescription)"
                            }
                        }
                    }
                } label: {
                    if isTesting { ProgressView().controlSize(.mini) }
                    else { Text(Self.title("Test", "测试")) }
                }
                .controlSize(.small)
                .disabled(isTesting)

                Button {
                    editingProfile = ExternalAPIEditorState(existing: profile)
                } label: {
                    Image(systemName: "pencil")
                }
                .buttonStyle(.borderless)
                .help(Self.title("Edit", "编辑"))

                Button(role: .destructive) {
                    backendStore.delete(profile.id)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help(Self.title("Delete", "删除"))
            }
            if let status = testResults[profile.id] {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(status.hasPrefix("✓") ? Color.green : Color.red)
            }
        }
    }
}

private struct ExternalAPIProfileEditorSheet: View {
    let existing: AIExternalAPIProfile?
    let onSave: (AIExternalAPIProfile, String, Bool) -> Void
    let onCancel: () -> Void

    @State private var preset: AIExternalAPIPreset
    @State private var name: String
    @State private var baseURL: String
    @State private var modelName: String
    @State private var apiKey: String
    @State private var usesProxy: Bool
    @State private var activateOnSave = true
    @State private var testing = false
    @State private var testStatus: String?
    private let t = IntelligenceSettingsView.title

    init(existing: AIExternalAPIProfile?, initialKey: String,
         onSave: @escaping (AIExternalAPIProfile, String, Bool) -> Void,
         onCancel: @escaping () -> Void) {
        self.existing = existing
        self.onSave = onSave
        self.onCancel = onCancel
        let p = existing?.preset ?? .deepSeek
        _preset = State(initialValue: p)
        _name = State(initialValue: existing?.name ?? p.displayName)
        _baseURL = State(initialValue: existing?.baseURL ?? p.defaultBaseURL)
        _modelName = State(initialValue: existing?.modelName ?? p.defaultModel)
        _apiKey = State(initialValue: initialKey)
        _usesProxy = State(initialValue: existing?.usesProxy ?? true)
    }

    private var draftProfile: AIExternalAPIProfile {
        AIExternalAPIProfile(
            id: existing?.id ?? UUID(),
            preset: preset,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? preset.displayName : name.trimmingCharacters(in: .whitespacesAndNewlines),
            baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            modelName: modelName.trimmingCharacters(in: .whitespacesAndNewlines),
            usesProxy: usesProxy
        )
    }

    private var canSave: Bool {
        OpenAICompatibleClient.endpointURL(baseURL: baseURL) != nil
            && !modelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (!preset.requiresAPIKey || !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(t("Provider Preset", "模型服务预设")) {
                    Picker(t("Provider", "服务商"), selection: $preset) {
                        ForEach(AIExternalAPIPreset.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    .onChange(of: preset) { _, newValue in
                        if existing == nil {
                            name = newValue.displayName
                            baseURL = newValue.defaultBaseURL
                            modelName = newValue.defaultModel
                        }
                    }
                }
                Section(t("Connection", "接口配置")) {
                    TextField(t("Display Name", "显示名称"), text: $name)
                    TextField(t("Base URL (OpenAI-compatible)", "接口 Base URL"), text: $baseURL)
                    TextField(t("Model ID", "模型名称 (Model ID)"), text: $modelName)
                    if !preset.suggestedModels.isEmpty {
                        HStack(spacing: 6) {
                            Text(t("Quick pick:", "常用:")).font(.caption).foregroundStyle(.secondary)
                            ForEach(preset.suggestedModels, id: \.self) { candidate in
                                Button(candidate) { modelName = candidate }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                            }
                        }
                    }
                    SecureField(
                        preset.requiresAPIKey ? t("API Key (stored in Keychain)", "API Key（安全保存至钥匙串）") : t("API Key (Optional for Ollama)", "API Key（本机 Ollama 可留空）"),
                        text: $apiKey
                    )
                    Toggle(t("Auto-adapt proxy for international endpoints", "国际接口自动适配 Clash / Stash / 系统代理"), isOn: $usesProxy)
                    Toggle(t("Switch to this model after saving", "保存后立即设为当前模型"), isOn: $activateOnSave)
                }
                if let testStatus {
                    Section {
                        Text(testStatus)
                            .font(.callout)
                            .foregroundStyle(testStatus.hasPrefix("✓") ? Color.green : Color.red)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(existing == nil ? t("Import Model API", "导入外部模型 API") : t("Edit Model API", "编辑外部模型 API"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel"), action: onCancel)
                }
                ToolbarItem(placement: .automatic) {
                    Button {
                        testing = true
                        testStatus = nil
                        let profile = draftProfile
                        let key = apiKey
                        Task {
                            let res = await OpenAICompatibleClient.testConnection(profile: profile, apiKey: key)
                            await MainActor.run {
                                testing = false
                                switch res {
                                case .success(let ms): testStatus = "✓ \(t("Connection succeeded", "连接测试通过")) (\(ms))"
                                case .failure(let err): testStatus = "✕ \(err.localizedDescription)"
                                }
                            }
                        }
                    } label: {
                        if testing { ProgressView().controlSize(.small) }
                        else { Text(t("Test Connection", "测试连接")) }
                    }
                    .disabled(!canSave || testing)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(t("Save", "保存")) {
                        onSave(draftProfile, apiKey, activateOnSave)
                    }
                    .disabled(!canSave)
                }
            }
        }
        .frame(minWidth: 500, idealWidth: 560, minHeight: 430, idealHeight: 500)
    }
}
#endif

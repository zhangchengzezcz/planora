import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)
struct IntelligenceSettingsView: View {
    @Bindable var manager: LocalAIModelManager
    var showsPriorityMode = false
    @AppStorage(AIPriorityMode.storageKey) private var priorityMode = AIPriorityMode.automatic
    @State private var importError: String?
    @State private var importingModel: LocalAIModelManifest?
    @State private var showsImporter = false
    @State private var activityModelID: String?
    @State private var confirmation: Confirmation?
    @State private var selectedVersions: [String: String] = [:]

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
            Section(Self.title("Installed on This Mac", "此 Mac 上的模型")) {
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
            }
            Section(Self.title("Privacy", "隐私")) {
                LabeledContent {
                    Text(Self.title("On This Mac", "仅在此 Mac 上")).foregroundStyle(.secondary)
                } label: {
                    Label(Self.title("AI Processing", "AI 处理"), systemImage: "lock")
                }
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
        .task { await manager.refreshModels() }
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
                        Text(Self.title("In use: \(installed.manifest.displayName)", "当前使用：\(installed.manifest.displayName)"))
                            .font(.caption).foregroundStyle(.secondary)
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
            let update = manager.installedModels[model.id] != nil
            let title = update ? (model.version == primary.version ? Self.title("Update Model", "更新模型") :
                Self.title("Replace Model", "更换模型")) : Self.title("Download", "下载")
            Button(title, systemImage: "arrow.down.circle") {
                if update { confirmation = .replace(model) }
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
}
#endif

import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)
struct IntelligenceSettingsView: View {
    @Bindable var manager: LocalAIModelManager
    var showsPriorityMode = false
    @AppStorage(AIPriorityMode.storageKey) private var priorityMode = AIPriorityMode.automatic
    @State private var pendingDeletion: LocalAIModelManifest?
    @State private var importError: String?
    @State private var importingModel: LocalAIModelManifest?
    @State private var showsImporter = false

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
                ForEach(manager.models) { model in modelRow(model) }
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
        .confirmationDialog(Self.title("Delete AI Model?", "删除 AI 模型？"), isPresented: Binding(
            get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }
        ), titleVisibility: .visible) {
            if let model = pendingDeletion {
                Button(Self.title("Delete Model", "删除模型"), role: .destructive) {
                    pendingDeletion = nil
                    Task { await manager.delete(model.id) }
                }
            }
            Button(String(localized: "Cancel"), role: .cancel) { pendingDeletion = nil }
        } message: {
            if let model = pendingDeletion {
                Text("\(model.displayName) · \(formatted(model.downloadSize))\n" + Self.title(
                    "Only AI model files will be removed. Your tasks, profile and courses are not affected.",
                    "只删除 AI 模型文件，不会影响任务、个人资料和课程。"))
            }
        }
    }

    @ViewBuilder private func modelRow(_ model: LocalAIModelManifest) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.displayName).font(.headline)
                    Text("\(model.parameterCount) · \(model.quantization) · \(formatted(model.downloadSize))")
                        .font(.callout).foregroundStyle(.secondary)
                    if let installed = manager.installedModels[model.id],
                       !installed.manifest.containsSameArtifact(as: model) {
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
                        installButton(model)
                    }
                case .paused:
                    Button(Self.title("Resume", "继续"), systemImage: "play") { manager.resumeDownload(model.id) }
                    Button(String(localized: "Cancel"), systemImage: "xmark") { Task { await manager.cancelDownload(model.id) } }
                case .installed, .updateAvailable:
                    Label(Self.title("Ready", "可用"), systemImage: "checkmark.circle.fill")
                        .symbolRenderingMode(.multicolor)
                    Spacer(minLength: 8)
                    if manager.states[model.id] == .updateAvailable {
                        installButton(model)
                    }
                    Button(role: .destructive) { pendingDeletion = model } label: { Image(systemName: "trash") }
                        .help(Self.title("Delete Model", "删除模型"))
                        .accessibilityLabel(Self.title("Delete Model", "删除模型"))
                case .downloading(let completed, let total):
                    Text("\(formatted(completed)) / \(formatted(total))").font(.caption).monospacedDigit()
                    Button(Self.title("Pause", "暂停"), systemImage: "pause") { Task { await manager.pauseDownload(model.id) } }
                    Button(String(localized: "Cancel"), systemImage: "xmark") { Task { await manager.cancelDownload(model.id) } }
                case .verifying:
                    IntelligenceActivityRow(title: Self.title("Verifying model…", "正在校验模型…")) {
                        Task { await manager.cancelDownload(model.id) }
                    }
                case .failed:
                    installButton(model)
                }
            }
            if case .failed(let message) = manager.states[model.id] {
                IntelligenceFeedback(message: message, isError: true)
            }
            if case .downloading(let completed, let total) = manager.states[model.id] {
                ProgressView(value: Double(completed), total: Double(total))
            }
        }
        .disabled(manager.isRefreshing || manager.isRemoving)
    }

    @ViewBuilder private func installButton(_ model: LocalAIModelManifest) -> some View {
        if !model.isLocalImport {
            let update = manager.installedModels[model.id] != nil
            Button(update ? Self.title("Update Model", "更新模型") : Self.title("Download", "下载"),
                   systemImage: "arrow.down.circle") { manager.download(model) }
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

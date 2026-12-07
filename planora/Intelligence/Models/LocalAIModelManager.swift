import Foundation
import Observation

nonisolated enum LocalAIModelState: Equatable, Sendable {
    case notInstalled, paused, verifying, installed, updateAvailable
    case downloading(completed: Int64, total: Int64)
    case failed(String)

    var isBusy: Bool {
        switch self {
        case .downloading, .verifying: true
        default: false
        }
    }
}

@MainActor @Observable
final class LocalAIModelManager {
    static let shared = LocalAIModelManager(storage: LocalAIStorage(root: LocalAIStorage.defaultRoot),
                                           runtime: LocalAIRuntimeFactory.shared, downloadDefaults: .standard)
    let models: [LocalAIModelManifest]
    private let alternatives: [LocalAIModelManifest]
    private(set) var states: [String: LocalAIModelState] = [:]
    private(set) var installedModels: [String: InstalledAIModel] = [:]
    private(set) var downloadMonitors: [String: DownloadMonitor] = [:]
    private(set) var downloadTargets: [String: LocalAIModelManifest] = [:]
    private(set) var preferences = LocalAIPreferences()
    private(set) var storageUsage = AIStorageUsage()
    private(set) var errorMessage: String?
    private(set) var isRefreshing = false
    private(set) var isRemoving = false
    private(set) var isCheckingUpdates = false
    private(set) var latestRemoteRevision: Int?
    private(set) var lastUpdateCheckDate: Date?
    @ObservationIgnored private let storage: LocalAIStorage
    @ObservationIgnored private let runtime: (any LocalAIRuntime)?
    @ObservationIgnored private let downloadDefaults: UserDefaults?
    @ObservationIgnored private var operations: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var stopping: Set<String> = []
    private static let targetKey = "planora.modelDownloads.targetVersions"

    init(storage: LocalAIStorage, models: [LocalAIModelManifest] = LocalAIModelCatalog.models,
         alternatives: [LocalAIModelManifest] = [LocalAIModelCatalog.previousMiniCPM5],
         runtime: (any LocalAIRuntime)? = nil, downloadDefaults: UserDefaults? = nil) {
        self.storage = storage
        self.models = models
        self.alternatives = alternatives
        self.runtime = runtime
        self.downloadDefaults = downloadDefaults
    }

    func variants(for primary: LocalAIModelManifest) -> [LocalAIModelManifest] {
        [primary] + alternatives.filter { $0.id == primary.id && $0.version != primary.version }
    }

    private func remember(_ model: LocalAIModelManifest?, for id: String, persist: Bool = true) {
        downloadTargets[id] = model
        guard persist, let defaults = downloadDefaults else { return }
        var targets = defaults.dictionary(forKey: Self.targetKey) as? [String: String] ?? [:]
        targets[id] = model?.version
        defaults.set(targets, forKey: Self.targetKey)
    }

    private func target(for primary: LocalAIModelManifest) -> LocalAIModelManifest {
        if let current = downloadTargets[primary.id] { return current }
        let saved = downloadDefaults?.dictionary(forKey: Self.targetKey)?[primary.id] as? String
        return variants(for: primary).first { $0.version == saved } ?? primary
    }

    private func idleState(for primary: LocalAIModelManifest) -> LocalAIModelState {
        guard let installed = installedModels[primary.id] else { return .notInstalled }
        if primary.isNewer(than: installed.manifest) {
            return .updateAvailable
        }
        return .installed
    }

    func hasNewerCatalogModel(for primary: LocalAIModelManifest) -> Bool {
        guard let installed = installedModels[primary.id] else { return false }
        return primary.isNewer(than: installed.manifest)
    }

    func hasRemoteNewerModel(than current: LocalAIModelManifest?) -> Bool {
        guard let latestRemoteRevision else { return false }
        let baseline = max(current?.revisionNumber ?? 0, LocalAIModelCatalog.miniCPM5.revisionNumber ?? 0)
        return latestRemoteRevision > baseline
    }

    /// Automatically checks GitHub Releases for a newer `mini-minicpm5-v{N}-hybrid` model tag,
    /// strictly comparing numeric revision so older releases (e.g. v7/v5) are never misidentified as newer.
    func checkForModelUpdates() async {
        guard !isCheckingUpdates else { return }
        isCheckingUpdates = true
        defer { isCheckingUpdates = false }
        guard let url = URL(string: "https://api.github.com/repos/zhangchengzezcz/planora/releases?per_page=15") else { return }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        if let proxy = DownloadProxyResolver.resolve().dictionary {
            config.connectionProxyDictionary = proxy
        }
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Planora", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: req),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let releases = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return }
        var maxRev: Int?
        for item in releases {
            guard (item["draft"] as? Bool) != true,
                  let tag = item["tag_name"] as? String,
                  let rev = Self.parseModelReleaseRevision(from: tag) else { continue }
            if let current = maxRev { maxRev = max(current, rev) } else { maxRev = rev }
        }
        latestRemoteRevision = maxRev
        lastUpdateCheckDate = Date()
    }

    nonisolated static func parseModelReleaseRevision(from tag: String) -> Int? {
        let prefix = "mini-minicpm5-v"
        let suffix = "-hybrid"
        guard tag.hasPrefix(prefix), tag.hasSuffix(suffix) else { return nil }
        let start = tag.index(tag.startIndex, offsetBy: prefix.count)
        let end = tag.index(tag.endIndex, offsetBy: -suffix.count)
        guard start < end else { return nil }
        return Int(tag[start..<end])
    }

    func refreshModels() async {
        guard !isRefreshing, !isRemoving, operations.isEmpty else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            preferences = try await storage.preferences()
            for manifest in models {
                do {
                    if let installed = try await storage.installed(manifest.id) {
                        guard accepts(installed, for: manifest) else {
                            throw LocalAIError.invalidManifest
                        }
                        installedModels[manifest.id] = installed
                    } else {
                        installedModels[manifest.id] = nil
                    }
                    let target = target(for: manifest)
                    if !target.isLocalImport, try await storage.hasPartial(target) {
                        remember(target, for: manifest.id)
                        states[manifest.id] = .paused
                    } else {
                        states[manifest.id] = idleState(for: manifest)
                    }
                } catch {
                    installedModels[manifest.id] = nil
                    states[manifest.id] = .failed(error.localizedDescription)
                }
            }
            if preferences.selectedModelID.flatMap({ installedModels[$0] }) == nil {
                let replacement = models.count == 1 ? installedModels.values.first?.manifest.id : nil
                if preferences.selectedModelID != replacement {
                    preferences.selectedModelID = replacement
                    try await storage.savePreferences(preferences)
                }
            }
            storageUsage = try await storage.usage()
        } catch { errorMessage = error.localizedDescription }
    }

    func download(_ model: LocalAIModelManifest) {
        guard !model.isLocalImport else { return }
        startInstallation(model, source: nil)
    }

    func importModel(_ model: LocalAIModelManifest, from source: URL) {
        startInstallation(model, source: source)
    }

    var hasInterruptedDownloads: Bool {
        !(downloadDefaults?.stringArray(forKey: LocalAIDownloadPolicy.resumeKey) ?? []).isEmpty
    }

    func restoreDownloads() async {
        await refreshModels()
        retryInterruptedDownloads()
    }

    func retryInterruptedDownloads() {
        guard !isRefreshing else { return }
        let resumed = downloadDefaults?.stringArray(forKey: LocalAIDownloadPolicy.resumeKey) ?? []
        for model in models where resumed.contains(model.id) {
            let target = target(for: model)
            if installedModels[model.id]?.manifest.containsSameArtifact(as: target) == true {
                trackDownload(model.id, resume: false)
                remember(nil, for: model.id)
            } else { download(target) }
        }
    }

    private func trackDownload(_ id: String, resume: Bool) {
        guard let defaults = downloadDefaults else { return }
        var pending = Set(defaults.stringArray(forKey: LocalAIDownloadPolicy.resumeKey) ?? [])
        if resume { pending.insert(id) } else { pending.remove(id) }
        defaults.set(pending.sorted(), forKey: LocalAIDownloadPolicy.resumeKey)
    }

    private func startInstallation(_ model: LocalAIModelManifest, source: URL?) {
        guard let primary = models.first(where: { $0.id == model.id }), variants(for: primary).contains(model),
              operations[model.id] == nil, !stopping.contains(model.id),
              !isRefreshing, !isRemoving else { return }
        errorMessage = nil
        trackDownload(model.id, resume: source == nil)
        remember(model, for: model.id, persist: source == nil)
        let policy = downloadDefaults.map(LocalAIDownloadPolicy.configured) ?? .init()
        let meter: DownloadMeter? = source == nil ? DownloadMeter() : nil
        let monitor = meter.map { meter in
            meter.setLimit(policy.connections)
            meter.setProgress(0, total: model.downloadSize)
            let monitor = downloadMonitors[model.id] ?? DownloadMonitor()
            downloadMonitors[model.id] = monitor
            monitor.start(meter)
            return monitor
        }
        states[model.id] = source == nil ? .downloading(completed: 0, total: model.downloadSize) : .verifying
        operations[model.id] = Task { [weak self, storage] in
            guard let self else { return }
            do {
                let runtime = self.runtime
                let beforeCommit: @Sendable () async throws -> Void = {
                    await runtime?.unload()
                }
                let progress: @Sendable (Int64, Int64, Bool) async -> Void = { [weak self] completed, total, verifying in
                    await self?.updateProgress(model.id, completed: completed, total: total, verifying: verifying)
                }
                let installed: InstalledAIModel
                if let source {
                    installed = try await storage.importModel(model, from: source, beforeCommit: beforeCommit, progress: progress)
                } else {
                    installed = try await storage.install(model, policy: policy, meter: meter, beforeCommit: beforeCommit, progress: progress)
                }
                self.trackDownload(model.id, resume: false)
                self.remember(nil, for: model.id)
                self.installedModels[model.id] = installed
                self.states[model.id] = self.idleState(for: primary)
                if self.preferences.selectedModelID == nil {
                    self.preferences.selectedModelID = model.id
                    try await storage.savePreferences(self.preferences)
                }
            } catch {
                if Task.isCancelled {
                    self.states[model.id] = source == nil ? .paused
                        : self.idleState(for: primary)
                }
                else {
                    if source != nil || (error as? URLError).map(LocalAIStorage.isRetryable) != true {
                        self.trackDownload(model.id, resume: false)
                    }
                    self.states[model.id] = .failed(error.localizedDescription)
                }
            }
            if let monitor, let meter { monitor.finish(meter) }
            self.operations[model.id] = nil
            self.storageUsage = (try? await storage.usage()) ?? self.storageUsage
        }
    }

    private func updateProgress(_ id: String, completed: Int64, total: Int64, verifying: Bool) {
        guard !stopping.contains(id) else { return }
        states[id] = verifying ? .verifying : .downloading(completed: completed, total: total)
    }

    private func stop(_ id: String) async {
        stopping.insert(id)
        if let task = operations[id] {
            task.cancel()
            await task.value
        }
        stopping.remove(id)
    }

    func pauseDownload(_ modelID: String) async {
        trackDownload(modelID, resume: false)
        await stop(modelID)
    }

    func resumeDownload(_ modelID: String) {
        guard let model = models.first(where: { $0.id == modelID }) else { return }
        download(target(for: model))
    }

    func cancelDownload(_ modelID: String) async {
        guard !isRefreshing, !isRemoving, let primary = models.first(where: { $0.id == modelID }) else { return }
        isRemoving = true
        defer { isRemoving = false }
        let candidate = target(for: primary)
        trackDownload(modelID, resume: false)
        await stop(modelID)
        do {
            try await storage.removePartial(candidate)
            remember(nil, for: modelID)
            states[modelID] = idleState(for: primary)
            storageUsage = try await storage.usage()
        } catch { errorMessage = error.localizedDescription }
    }

    func delete(_ modelID: String) async {
        guard models.contains(where: { $0.id == modelID }), !isRemoving, !isRefreshing else { return }
        isRemoving = true
        defer { isRemoving = false }
        trackDownload(modelID, resume: false)
        await stop(modelID)
        await runtime?.unload()
        do {
            try await storage.delete(modelID)
            if let model = models.first(where: { $0.id == modelID }) {
                for candidate in variants(for: model) { try await storage.removePartial(candidate) }
            }
            remember(nil, for: modelID)
            installedModels[modelID] = nil
            states[modelID] = .notInstalled
            if preferences.selectedModelID == modelID { preferences.selectedModelID = nil }
            try await storage.savePreferences(preferences)
            storageUsage = try await storage.usage()
        } catch { errorMessage = error.localizedDescription }
    }

    func select(_ modelID: String) async throws {
        guard let manifest = models.first(where: { $0.id == modelID }), !isRemoving, !isRefreshing,
              operations.isEmpty else { throw LocalAIError.modelNotInstalled }
        guard let installed = try await storage.installed(modelID) else { throw LocalAIError.modelNotInstalled }
        guard accepts(installed, for: manifest) else { throw LocalAIError.invalidManifest }
        await runtime?.unload()
        var updated = preferences
        updated.selectedModelID = modelID
        try await storage.savePreferences(updated)
        installedModels[modelID] = installed
        preferences = updated
    }

    func setAutomaticSelection(_ enabled: Bool) async {
        var updated = preferences
        updated.automaticSelection = enabled
        do {
            try await storage.savePreferences(updated)
            preferences = updated
        } catch { errorMessage = error.localizedDescription }
    }

    func verify(_ modelID: String) async throws -> Bool {
        try await storage.installed(modelID) != nil
    }

    private func accepts(_ installed: InstalledAIModel, for manifest: LocalAIModelManifest) -> Bool {
        let variants = variants(for: manifest)
        if variants.count > 1 || manifest.id == LocalAIModelCatalog.miniCPM5.id || manifest.isLocalImport {
            return variants.contains { installed.manifest.containsSameArtifact(as: $0) }
        }
        return true
    }

    func modelForRequest(needsEnhancedUnderstanding: Bool) -> InstalledAIModel? {
        if !preferences.automaticSelection {
            return preferences.selectedModelID.flatMap { installedModels[$0] }
        }
        return models.compactMap { installedModels[$0.id] }.first
    }

    func clearCache() async {
        guard !isRemoving, !isRefreshing else { return }
        isRemoving = true
        defer { isRemoving = false }
        downloadDefaults?.removeObject(forKey: LocalAIDownloadPolicy.resumeKey)
        for id in Array(operations.keys) { await stop(id) }
        await runtime?.unload()
        do {
            try await storage.clearCache()
            storageUsage = try await storage.usage()
        } catch { errorMessage = error.localizedDescription }
        // Interrupted downloads no longer exist after clearing cache.
        for model in models {
            remember(nil, for: model.id)
            states[model.id] = idleState(for: model)
        }
    }

    func removeAllModels() async {
        guard !isRemoving, !isRefreshing else { return }
        isRemoving = true
        defer { isRemoving = false }
        downloadDefaults?.removeObject(forKey: LocalAIDownloadPolicy.resumeKey)
        for id in Array(operations.keys) { await stop(id) }
        await runtime?.unload()
        do {
            try await storage.removeAllModels()
            installedModels.removeAll()
            preferences.selectedModelID = nil
            try await storage.savePreferences(preferences)
            for model in models {
                remember(nil, for: model.id)
                states[model.id] = .notInstalled
            }
            storageUsage = try await storage.usage()
        } catch { errorMessage = error.localizedDescription }
    }
}

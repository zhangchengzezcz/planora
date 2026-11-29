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
    private(set) var states: [String: LocalAIModelState] = [:]
    private(set) var installedModels: [String: InstalledAIModel] = [:]
    private(set) var preferences = LocalAIPreferences()
    private(set) var storageUsage = AIStorageUsage()
    private(set) var errorMessage: String?
    private(set) var isRefreshing = false
    private(set) var isRemoving = false
    @ObservationIgnored private let storage: LocalAIStorage
    @ObservationIgnored private let runtime: (any LocalAIRuntime)?
    @ObservationIgnored private let downloadDefaults: UserDefaults?
    @ObservationIgnored private var operations: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var stopping: Set<String> = []

    init(storage: LocalAIStorage, models: [LocalAIModelManifest] = LocalAIModelCatalog.models,
         runtime: (any LocalAIRuntime)? = nil, downloadDefaults: UserDefaults? = nil) {
        self.storage = storage
        self.models = models
        self.runtime = runtime
        self.downloadDefaults = downloadDefaults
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
                        states[manifest.id] = installed.manifest.containsSameArtifact(as: manifest) ? .installed : .updateAvailable
                    } else {
                        installedModels[manifest.id] = nil
                        states[manifest.id] = try await storage.hasPartial(manifest) ? .paused : .notInstalled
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

    func restoreDownloads() async {
        await refreshModels()
        retryInterruptedDownloads()
    }

    func retryInterruptedDownloads() {
        guard !isRefreshing else { return }
        let resumed = downloadDefaults?.stringArray(forKey: LocalAIDownloadPolicy.resumeKey) ?? []
        for model in models where resumed.contains(model.id) {
            if states[model.id] == .installed { trackDownload(model.id, resume: false) }
            else { download(model) }
        }
    }

    private func trackDownload(_ id: String, resume: Bool) {
        guard let defaults = downloadDefaults else { return }
        var pending = Set(defaults.stringArray(forKey: LocalAIDownloadPolicy.resumeKey) ?? [])
        if resume { pending.insert(id) } else { pending.remove(id) }
        defaults.set(pending.sorted(), forKey: LocalAIDownloadPolicy.resumeKey)
    }

    private func startInstallation(_ model: LocalAIModelManifest, source: URL?) {
        guard models.contains(model), operations[model.id] == nil, !stopping.contains(model.id),
              !isRefreshing, !isRemoving else { return }
        errorMessage = nil
        trackDownload(model.id, resume: source == nil)
        let policy = downloadDefaults.map(LocalAIDownloadPolicy.configured) ?? .init()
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
                    installed = try await storage.install(model, policy: policy, beforeCommit: beforeCommit, progress: progress)
                }
                self.trackDownload(model.id, resume: false)
                self.installedModels[model.id] = installed
                self.states[model.id] = .installed
                if self.preferences.selectedModelID == nil {
                    self.preferences.selectedModelID = model.id
                    try await storage.savePreferences(self.preferences)
                }
            } catch {
                if Task.isCancelled {
                    self.states[model.id] = source == nil ? .paused
                        : self.installedModels[model.id] == nil ? .notInstalled : .installed
                }
                else {
                    if source != nil || (error as? URLError).map(LocalAIStorage.isRetryable) != true {
                        self.trackDownload(model.id, resume: false)
                    }
                    self.states[model.id] = .failed(error.localizedDescription)
                }
            }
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
        download(model)
    }

    func cancelDownload(_ modelID: String) async {
        guard !isRefreshing, !isRemoving else { return }
        trackDownload(modelID, resume: false)
        await stop(modelID)
        guard let model = models.first(where: { $0.id == modelID }) else { return }
        do {
            try await storage.removePartial(model)
            states[modelID] = installedModels[modelID].map {
                $0.manifest.containsSameArtifact(as: model) ? .installed : .updateAvailable
            } ?? .notInstalled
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
            if let model = models.first(where: { $0.id == modelID }) { try await storage.removePartial(model) }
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
        if manifest.containsSameArtifact(as: LocalAIModelCatalog.miniCPM5) {
            return LocalAIModelCatalog.isPinnedMiniCPM5(installed.manifest)
        }
        if manifest.id == LocalAIModelCatalog.miniCPM5.id || manifest.isLocalImport {
            return installed.manifest.containsSameArtifact(as: manifest)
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
        for model in models where installedModels[model.id] == nil { states[model.id] = .notInstalled }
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
            for model in models { states[model.id] = .notInstalled }
            storageUsage = try await storage.usage()
        } catch { errorMessage = error.localizedDescription }
    }
}

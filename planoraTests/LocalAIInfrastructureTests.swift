import CryptoKit
import XCTest
#if os(macOS)
import AppKit
import SwiftUI
import SwiftData
#endif
@testable import planora

@MainActor
final class LocalAIInfrastructureTests: XCTestCase {
    private func temporaryRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("Planora-AI-Test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func manifest(id: String = "mini", version: String = "1", data: Data,
                          local: Bool = false) -> LocalAIModelManifest {
        LocalAIModelManifest(id: id, displayName: "Test Mini", version: version, parameterCount: "test",
            quantization: "4-bit", minimumMemoryGB: 8, recommendedMemoryGB: 8,
            capabilities: AIModelCapabilities(), files: [LocalAIModelFile(path: "model.safetensors",
                downloadURL: local ? nil : URL(string: "https://example.com/model")!, size: Int64(data.count),
                sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())],
            license: "Test", sourceURL: URL(string: "https://example.com")!)
    }

    func testCatalogPinsAndValidatesEveryFile() throws {
        XCTAssertEqual(LocalAIModelCatalog.models.map(\.id), ["planora-mini-minicpm5-v5"])
        let miniCPM = LocalAIModelCatalog.miniCPM5
        let legacy = LocalAIModelCatalog.previousMiniCPM5
        XCTAssertEqual(miniCPM.id, legacy.id)
        XCTAssertEqual(miniCPM.version, "10.0-6bit-body-4bit-emb")
        XCTAssertNotEqual(miniCPM, legacy)
        XCTAssertTrue(LocalAIModelCatalog.isPinnedMiniCPM5(legacy))
        XCTAssertFalse(LocalAIModelCatalog.isPinnedMiniCPM5(manifest(id: miniCPM.id, data: Data("fake".utf8))))
        XCTAssertTrue(miniCPM.files.allSatisfy { $0.downloadURL?.path.contains("/mini-minicpm5-v10-hybrid/") == true })
        XCTAssertFalse(miniCPM.isLocalImport)
        XCTAssertTrue(miniCPM.files.allSatisfy { $0.downloadURL?.host == "github.com" })
        XCTAssertEqual(miniCPM.downloadSize, 787_876_636)
        XCTAssertEqual(Set(miniCPM.files.map(\.path)), Set(["README.md", "chat_template.jinja", "config.json",
            "generation_config.json", "model.safetensors", "model.safetensors.index.json", "tokenizer.json", "tokenizer_config.json"]))
        for model in LocalAIModelCatalog.models {
            try model.validate()
            XCTAssertFalse(model.files.contains { $0.downloadURL?.path.contains("/main/") == true })
            XCTAssertLessThan(model.downloadSize, 1_100_000_000)
        }
    }

    func testLocalImportIsPinnedAndInvalidReplacementLeavesExistingModelIntact() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let package = root.appendingPathComponent("package", isDirectory: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: false)
        let weights = package.appendingPathComponent("model.safetensors")
        let bytes = Data("known weights".utf8)
        try bytes.write(to: weights)
        try Data("not an installed file".utf8).write(to: package.appendingPathComponent("unused.safetensors"))
        let model = manifest(data: bytes, local: true)
        let storage = LocalAIStorage(root: root.appendingPathComponent("AI"), transport: AIModelTransport { _, _ in
            XCTFail("Local import must not use the downloader")
            throw LocalAIError.invalidResponse
        })
        let installed = try await storage.importModel(model, from: package) { _, _, _ in }
        let verified = try await storage.installed(model.id)
        XCTAssertEqual(verified, installed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: installed.directory.appendingPathComponent("unused.safetensors").path))
        try Data(repeating: 0, count: bytes.count).write(to: weights)
        do {
            _ = try await storage.importModel(model, from: package) { _, _, _ in }
            XCTFail("Same-size corrupted weights must fail verification")
        } catch LocalAIError.verificationFailed("model.safetensors") { }
        let preserved = try await storage.installed(model.id)
        let usage = try await storage.usage()
        XCTAssertEqual(preserved, installed)
        XCTAssertEqual(usage.cache, 0)
    }

    func testAppCatalogIgnoresLegacyInstallAndSelection() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let bytes = Data("synthetic selection weights".utf8)
        let legacy = manifest(id: "planora-mini", data: bytes)
        let recorder = AITransportRecorder(root: root, bytes: bytes)
        let storage = LocalAIStorage(root: root, transport: await recorder.transport())
        _ = try await storage.install(legacy) { _, _, _ in }
        try await storage.savePreferences(LocalAIPreferences(selectedModelID: legacy.id, automaticSelection: false))
        let manager = LocalAIModelManager(storage: storage)
        await manager.refreshModels()
        XCTAssertNil(manager.modelForRequest(needsEnhancedUnderstanding: false))
        XCTAssertNil(manager.preferences.selectedModelID)
        do {
            try await manager.select(legacy.id)
            XCTFail("Legacy model must not be selectable in the App")
        } catch LocalAIError.modelNotInstalled { }
        await manager.setAutomaticSelection(true)
        XCTAssertNil(manager.modelForRequest(needsEnhancedUnderstanding: false))
        let preserved = try await storage.installed(legacy.id)
        XCTAssertNotNil(preserved, "Removing a catalog entry does not erase cache files")
    }

    func testAutomaticSelectionDoesNotTreatLargerModelAsQualityUpgrade() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let bytes = Data("synthetic selection weights".utf8)
        let recorder = AITransportRecorder(root: root, bytes: bytes)
        let storage = LocalAIStorage(root: root, transport: await recorder.transport())
        let mini = manifest(id: "mini", data: bytes)
        let plus = manifest(id: "plus", data: bytes)
        _ = try await storage.install(mini) { _, _, _ in }
        _ = try await storage.install(plus) { _, _, _ in }
        let manager = LocalAIModelManager(storage: storage, models: [mini, plus], runtime: nil)
        await manager.refreshModels()
        await manager.setAutomaticSelection(true)
        XCTAssertEqual(manager.modelForRequest(needsEnhancedUnderstanding: false)?.manifest.id, mini.id)
        XCTAssertEqual(manager.modelForRequest(needsEnhancedUnderstanding: true)?.manifest.id, mini.id)
        await manager.setAutomaticSelection(false)
        try await manager.select(plus.id)
        XCTAssertEqual(manager.modelForRequest(needsEnhancedUnderstanding: false)?.manifest.id, plus.id)
    }

    func testInstallationAndDeletionLeaveUserFilesUntouched() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let userFile = root.appendingPathComponent("LearningProfile.json")
        let userData = Data("user data".utf8)
        try userData.write(to: userFile)
        let bytes = Data("test weights".utf8)
        let recorder = AITransportRecorder(root: root, bytes: bytes)
        let storage = LocalAIStorage(root: root.appendingPathComponent("AI"), transport: await recorder.transport())
        let model = manifest(data: bytes)
        let installed = try await storage.install(model) { _, _, _ in }
        XCTAssertEqual(installed.manifest, model)
        let verified = try await storage.installed(model.id)
        XCTAssertEqual(verified, installed)
        try await storage.removeAllModels()
        let removed = try await storage.installed(model.id)
        XCTAssertNil(removed)
        XCTAssertEqual(try Data(contentsOf: userFile), userData)
        let usage = try await storage.usage()
        XCTAssertEqual(usage.total, 0)
    }

    func testInterruptedDownloadResumesFromPersistedRange() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let bytes = Data(repeating: 42, count: 5 * 1_024 * 1_024)
        let recorder = AITransportRecorder(root: root, bytes: bytes, failsCall: 2)
        let transport = await recorder.transport()
        let storage = LocalAIStorage(root: root.appendingPathComponent("AI"), transport: transport)
        let model = manifest(data: bytes)
        do {
            _ = try await storage.install(model) { _, _, _ in }
            XCTFail("Interrupted download must not install")
        } catch { }
        let uninstalled = try await storage.installed(model.id)
        XCTAssertNil(uninstalled)
        let paused = try await storage.hasPartial(model)
        XCTAssertTrue(paused)
        // A fresh storage instance also resumes, without relying on in-memory state.
        let reopened = LocalAIStorage(root: root.appendingPathComponent("AI"), transport: transport)
        _ = try await reopened.install(model) { _, _, _ in }
        let starts = await recorder.starts
        XCTAssertEqual(starts, [0, 4 * 1_024 * 1_024, 4 * 1_024 * 1_024])
    }

    func testParallelDownloadKeepsOutOfOrderRangesAcrossRestart() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let part = 4 * 1_024 * 1_024
        let bytes = Data(repeating: 17, count: part) + Data(repeating: 29, count: part) + Data([93])
        let model = manifest(data: bytes)
        let interrupted = ParallelTransportFixture(root: root, data: bytes, breakFirstRange: true)
        let storage = LocalAIStorage(root: root, transport: await interrupted.transport())
        do {
            _ = try await storage.install(model, policy: .init(connections: 3)) { _, _, _ in }
            XCTFail("A broken connection must not install the model")
        } catch let error as URLError where error.code == .networkConnectionLost { }
        let peak = await interrupted.peak
        XCTAssertEqual(peak, 3)
        let restored = ParallelTransportFixture(root: root, data: bytes, breakFirstRange: false)
        let reopened = LocalAIStorage(root: root, transport: await restored.transport())
        let installed = try await reopened.install(model, policy: .init(connections: 1)) { _, _, _ in }
        let starts = await restored.starts
        XCTAssertEqual(starts, [0], "Already persisted higher offsets should not be fetched again")
        XCTAssertEqual(try Data(contentsOf: installed.directory.appendingPathComponent("model.safetensors")), bytes)
    }

    func testDownloadPolicyDefaultsTo64AndCanDisableParallelism() throws {
        let suite = "AI-Download-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(LocalAIDownloadPolicy.configured(defaults).connections, 64)
        defaults.set(16, forKey: LocalAIDownloadPolicy.connectionsKey)
        XCTAssertEqual(LocalAIDownloadPolicy.configured(defaults).connections, 16)
        defaults.set(false, forKey: LocalAIDownloadPolicy.parallelKey)
        XCTAssertEqual(LocalAIDownloadPolicy.configured(defaults).connections, 1)
    }

    func testRepeatedConnectionLossReducesConcurrencyWithoutLosingRanges() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let part = 4 * 1_024 * 1_024
        let bytes = Data(repeating: 81, count: 2 * part + 1)
        let model = manifest(data: bytes)
        let fixture = ParallelTransportFixture(root: root, data: bytes, breakFirstRange: true)
        let storage = LocalAIStorage(root: root, transport: await fixture.transport())
        _ = try await storage.install(model, policy: .init(connections: 3, retries: 1)) { _, _, _ in }
        let starts = await fixture.starts
        let resets = await fixture.resets
        XCTAssertEqual(resets, 1)
        XCTAssertEqual(starts.filter { $0 == 0 }.count, 3)
        XCTAssertEqual(starts.filter { $0 == Int64(part) }.count, 1)
        XCTAssertEqual(starts.filter { $0 == Int64(2 * part) }.count, 1)
    }

    func testWeightRangeMapsToHostedPart() throws {
        let file = try XCTUnwrap(LocalAIModelCatalog.miniCPM5.files.first { $0.path == "model.safetensors" })
        let part = try XCTUnwrap(file.downloadPartSize)
        let rangeSize = LocalAIDownloadPolicy.rangeSize
        let start = part * 3 + rangeSize
        let segment = try file.location(for: start..<(start + rangeSize))
        XCTAssertEqual(segment.url.lastPathComponent, "model.safetensors.part-003")
        XCTAssertEqual(segment.range, rangeSize..<(rangeSize * 2))
        XCTAssertEqual(segment.total, part)
        let tail = try file.location(for: (file.size - 1)..<file.size)
        XCTAssertEqual(tail.url.lastPathComponent, "model.safetensors.part-023")
        XCTAssertEqual(tail.range.upperBound, file.size % part)
        XCTAssertThrowsError(try file.location(for: (part - 1)..<(part + 1)))
    }

    func testPublishedModelDownloadWhenExplicitlyEnabled() async throws {
        guard ProcessInfo.processInfo.environment["PLANORA_VERIFY_RELEASE_MODEL"] == "1" else {
            throw XCTSkip("Set PLANORA_VERIFY_RELEASE_MODEL=1 to download and verify the published model.")
        }
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = LocalAIStorage(root: root)
        let manifest = LocalAIModelCatalog.miniCPM5
        let installed = try await storage.install(manifest, policy: .init(connections: 64, retries: 4)) { _, _, _ in }
        XCTAssertEqual(installed.manifest, manifest)
    }

    func testVerificationFailureNeverCreatesInstalledState() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let recorder = AITransportRecorder(root: root, bytes: Data("bad".utf8))
        let storage = LocalAIStorage(root: root.appendingPathComponent("AI"), transport: await recorder.transport())
        let model = manifest(data: Data("yes".utf8))
        do {
            _ = try await storage.install(model) { _, _, _ in }
            XCTFail("Corrupt weights must not install")
        } catch LocalAIError.verificationFailed { }
        let installed = try await storage.installed(model.id)
        XCTAssertNil(installed)
        try await storage.removePartial(model)
        let partial = try await storage.hasPartial(model)
        XCTAssertFalse(partial)
    }

    func testFailedUpdatePreservesVerifiedOldModel() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let bytes = Data("old weights".utf8)
        let recorder = AITransportRecorder(root: root, bytes: bytes)
        let storage = LocalAIStorage(root: root.appendingPathComponent("AI"), transport: await recorder.transport())
        let old = manifest(data: bytes)
        _ = try await storage.install(old) { _, _, _ in }
        let update = manifest(version: "2", data: Data("new weights".utf8))
        do {
            _ = try await storage.install(update) { _, _, _ in }
            XCTFail("Invalid update must fail")
        } catch LocalAIError.verificationFailed { }
        let retained = try await storage.installed(old.id)
        XCTAssertEqual(retained?.manifest, old)
    }

    func testVerifiedUpdateReplacesOldInstallation() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let oldBytes = Data("old weights".utf8)
        let newBytes = Data("new weights".utf8)
        let recorder = AITransportRecorder(root: root, bytes: oldBytes)
        let storage = LocalAIStorage(root: root.appendingPathComponent("AI"), transport: await recorder.transport())
        _ = try await storage.install(manifest(data: oldBytes)) { _, _, _ in }
        await recorder.setBytes(newBytes)
        let update = manifest(version: "2", data: newBytes)
        _ = try await storage.install(update) { _, _, _ in }
        let installed = try await storage.installed(update.id)
        XCTAssertEqual(installed?.manifest, update)
        let partial = try await storage.hasPartial(update)
        XCTAssertFalse(partial)
    }

    func testManagerPauseResumeAndCancelAreConsistent() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let bytes = Data(repeating: 42, count: 5 * 1_024 * 1_024)
        let recorder = AITransportRecorder(root: root, bytes: bytes, delayFromCall: 2)
        let storage = LocalAIStorage(root: root.appendingPathComponent("AI"), transport: await recorder.transport())
        let model = manifest(data: bytes)
        let manager = LocalAIModelManager(storage: storage, models: [model])
        await manager.refreshModels()
        manager.download(model)
        for _ in 0..<100 {
            if await recorder.starts.count >= 2 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        await manager.pauseDownload(model.id)
        XCTAssertEqual(manager.states[model.id], .paused)
        XCTAssertNil(manager.installedModels[model.id])
        manager.resumeDownload(model.id)
        for _ in 0..<200 {
            if manager.states[model.id] == .installed { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(manager.states[model.id], .installed)
        let starts = await recorder.starts
        XCTAssertEqual(starts, [0, 4 * 1_024 * 1_024, 4 * 1_024 * 1_024])
        await manager.delete(model.id)
        manager.download(model)
        try await Task.sleep(for: .milliseconds(30))
        await manager.cancelDownload(model.id)
        XCTAssertEqual(manager.states[model.id], .notInstalled)
        let partial = try await storage.hasPartial(model)
        XCTAssertFalse(partial)
    }

    func testSingleSlotAlternateCanBeCancelledAndReplaced() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = "Planora-Alternate-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let currentData = Data("current v7".utf8)
        let alternateData = Data(repeating: 5, count: 5 * 1_024 * 1_024)
        let current = manifest(version: "7", data: currentData)
        let alternate = manifest(version: "5", data: alternateData)
        let source = root.appendingPathComponent("source", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: false)
        try currentData.write(to: source.appendingPathComponent("model.safetensors"))
        let recorder = AITransportRecorder(root: root, bytes: alternateData, delayFromCall: 1)
        let storage = LocalAIStorage(root: root.appendingPathComponent("AI"), transport: await recorder.transport())
        _ = try await storage.importModel(current, from: source) { _, _, _ in }
        let manager = LocalAIModelManager(storage: storage, models: [current], alternatives: [alternate], downloadDefaults: defaults)
        await manager.refreshModels()
        XCTAssertEqual(manager.variants(for: current).map(\.version), ["7", "5"])
        manager.download(alternate)
        for _ in 0..<100 {
            if await recorder.starts.count > 0 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(manager.modelForRequest(needsEnhancedUnderstanding: false)?.manifest.version, "7")
        await manager.pauseDownload(current.id)
        let restarted = LocalAIModelManager(storage: storage, models: [current], alternatives: [alternate], downloadDefaults: defaults)
        await restarted.refreshModels()
        XCTAssertEqual(restarted.states[current.id], .paused)
        XCTAssertEqual(restarted.downloadTargets[current.id]?.version, "5")
        await restarted.cancelDownload(current.id)
        let remaining = try await storage.hasPartial(alternate)
        XCTAssertFalse(remaining)
        XCTAssertEqual(restarted.modelForRequest(needsEnhancedUnderstanding: false)?.manifest.version, "7")

        restarted.download(alternate)
        for _ in 0..<350 {
            if restarted.modelForRequest(needsEnhancedUnderstanding: false)?.manifest.version == "5" { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let final = try await storage.installed(current.id)
        XCTAssertEqual(final?.manifest.version, "5")
        let locations = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("AI/Models").path)
        XCTAssertEqual(locations, [current.id])
        XCTAssertEqual(restarted.variants(for: current).map(\.version), ["7", "5"])
    }

    func testInsufficientStorageDoesNotStartNetwork() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let bytes = Data("test weights".utf8)
        let recorder = AITransportRecorder(root: root, bytes: bytes)
        let storage = LocalAIStorage(root: root.appendingPathComponent("AI"), transport: await recorder.transport(), availableBytes: { 0 })
        do {
            _ = try await storage.install(manifest(data: bytes)) { _, _, _ in }
            XCTFail("Storage check must fail before network")
        } catch LocalAIError.insufficientStorage { }
        let calls = await recorder.starts
        XCTAssertTrue(calls.isEmpty)
    }

    func testCorruptedInstalledFileIsRejected() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let bytes = Data("weights".utf8)
        let recorder = AITransportRecorder(root: root, bytes: bytes)
        let storage = LocalAIStorage(root: root.appendingPathComponent("AI"), transport: await recorder.transport())
        let model = manifest(data: bytes)
        let installed = try await storage.install(model) { _, _, _ in }
        try Data("damaged".utf8).write(to: installed.directory.appendingPathComponent("model.safetensors"))
        do {
            _ = try await storage.installed(model.id)
            XCTFail("Installed metadata must not bypass verification")
        } catch LocalAIError.verificationFailed { }
    }

    func testSymlinkCannotDeleteOutsideAIStorage() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let outside = root.appendingPathComponent("UserData")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let storage = LocalAIStorage(root: root.appendingPathComponent("AI"))
        _ = try await storage.usage()
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("AI/Models/mini"), withDestinationURL: outside)
        do {
            try await storage.delete("mini")
            XCTFail("Symlink must be rejected")
        } catch LocalAIError.unsafeStorage { }
        XCTAssertTrue(FileManager.default.fileExists(atPath: outside.path))
    }

    func testSelectionAndDeletingActiveModelUnloadRuntime() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let bytes = Data("weights".utf8)
        let recorder = AITransportRecorder(root: root, bytes: bytes)
        let storage = LocalAIStorage(root: root.appendingPathComponent("AI"), transport: await recorder.transport())
        let first = manifest(id: "mini", data: bytes)
        let second = manifest(id: "plus", data: bytes)
        _ = try await storage.install(first) { _, _, _ in }
        _ = try await storage.install(second) { _, _, _ in }
        let runtime = AITestRuntime()
        let manager = LocalAIModelManager(storage: storage, models: [first, second], runtime: runtime)
        await manager.refreshModels()
        try await manager.select(first.id)
        try await manager.select(second.id)
        XCTAssertEqual(manager.preferences.selectedModelID, second.id)
        await manager.delete(second.id)
        XCTAssertNil(manager.preferences.selectedModelID)
        XCTAssertNil(manager.installedModels[second.id])
        XCTAssertNotNil(manager.installedModels[first.id])
        let unloads = await runtime.unloadCount
        XCTAssertEqual(unloads, 3)
    }

    func testUninstalledModelCannotBeSelectedAndCloudIsNotUsed() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = LocalAIModelManager(storage: LocalAIStorage(root: root.appendingPathComponent("AI")))
        await manager.refreshModels()
        do {
            try await manager.select("planora-mini")
            XCTFail("Selection must not trigger a download")
        } catch LocalAIError.modelNotInstalled { }
        XCTAssertNil(manager.preferences.selectedModelID)
        let router = AIProviderRouter(local: nil)
        do {
            _ = try await router.generate(request: AIRequest(systemPrompt: "test", input: "Hello", maximumOutputTokens: 128))
            XCTFail("Unavailable local runtime must fail without cloud fallback")
        } catch LocalAIError.runtimeUnavailable { }
    }

#if os(macOS)
    func testSettingsLayoutFitsExistingWindowSize() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = LocalAIModelManager(storage: LocalAIStorage(root: root.appendingPathComponent("AI")))
        await manager.refreshModels()
        let view = NSHostingView(rootView: IntelligenceSettingsView(manager: manager))
        view.frame = NSRect(x: 0, y: 0, width: 588, height: 440)
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        view.layoutSubtreeIfNeeded()
        let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        XCTAssertGreaterThan(image.pixelsWide, 0)
        let attachment = XCTAttachment(data: try XCTUnwrap(image.representation(using: .png, properties: [:])), uniformTypeIdentifier: "public.png")
        attachment.name = "Intelligence Settings at existing window size"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testSettingsWithIntelligenceEntryRenders() async throws {
        let container = try ModelContainer(for: Schema(PlanoraPersistence.models),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let store = PlanoraStore(storage: .preview, loadSavedProfile: false)
        let controller = NSHostingController(rootView: MacSettingsView(store: store).modelContainer(container))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 520),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = controller
        window.orderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(200))
        let view = try XCTUnwrap(window.contentView?.superview)
        view.layoutSubtreeIfNeeded()
        let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        let attachment = XCTAttachment(data: try XCTUnwrap(image.representation(using: .png, properties: [:])), uniformTypeIdentifier: "public.png")
        attachment.name = "Settings with Intelligence entry"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
#endif
}

private actor AITransportRecorder {
    let root: URL
    var bytes: Data
    let failsCall: Int?
    let delayFromCall: Int?
    var starts: [Int64] = []

    init(root: URL, bytes: Data, failsCall: Int? = nil, delayFromCall: Int? = nil) {
        self.root = root
        self.bytes = bytes
        self.failsCall = failsCall
        self.delayFromCall = delayFromCall
    }

    func setBytes(_ data: Data) { bytes = data }

    func transport() -> AIModelTransport {
        AIModelTransport { [self] file, range in try await chunk(file: file, range: range) }
    }

    private func chunk(file: LocalAIModelFile, range: Range<Int64>) async throws -> AIModelDownloadChunk {
        starts.append(range.lowerBound)
        if starts.count == failsCall { throw URLError(.networkConnectionLost) }
        if let delayFromCall, starts.count >= delayFromCall { try await Task.sleep(for: .milliseconds(300)) }
        try Task.checkCancellation()
        let data = bytes.subdata(in: Int(range.lowerBound)..<Int(range.upperBound))
        let url = root.appendingPathComponent("download-\(UUID().uuidString)")
        try data.write(to: url)
        return AIModelDownloadChunk(temporaryURL: url, length: Int64(data.count))
    }
}

private actor AITestRuntime: LocalAIRuntime {
    var state: AIRuntimeState = .unloaded
    var unloadCount = 0
    func load(model: InstalledAIModel) async throws { state = .ready }
    func unload() async { unloadCount += 1; state = .unloaded }
    func generate(request: AIRequest) async throws -> String { "test" }
}

private actor ParallelTransportFixture {
    let root: URL
    let data: Data
    private var breakFirstRange: Bool
    private(set) var peak = 0
    private(set) var starts: [Int64] = []
    private(set) var resets = 0
    private var active = 0

    init(root: URL, data: Data, breakFirstRange: Bool) {
        self.root = root
        self.data = data
        self.breakFirstRange = breakFirstRange
    }

    func transport() -> AIModelTransport {
        AIModelTransport(download: { [self] _, range in try await get(range) }, resetConnections: { [self] in await reset() })
    }

    private func reset() {
        resets += 1
        breakFirstRange = false
    }

    private func get(_ range: Range<Int64>) async throws -> AIModelDownloadChunk {
        starts.append(range.lowerBound)
        active += 1
        peak = max(peak, active)
        defer { active -= 1 }
        if breakFirstRange && range.lowerBound == 0 {
            try await Task.sleep(for: .milliseconds(500))
            throw URLError(.networkConnectionLost)
        }
        try await Task.sleep(for: .milliseconds(100))
        let output = root.appendingPathComponent("download-\(UUID())")
        try data.subdata(in: Int(range.lowerBound)..<Int(range.upperBound)).write(to: output)
        return .init(temporaryURL: output, length: range.upperBound - range.lowerBound)
    }
}

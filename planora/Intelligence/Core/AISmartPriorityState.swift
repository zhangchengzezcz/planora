#if os(macOS)
import Foundation
import Observation
import SwiftData

enum AIPriorityMode: String, CaseIterable {
    case automatic, manual
    static let storageKey = "planora.priorityMode"
}

@MainActor @Observable
final class AISmartPriorityState {
    static let shared = AISmartPriorityState(root: LocalAIStorage.defaultRoot.appendingPathComponent("State", isDirectory: true))
    nonisolated struct Entry: Codable { var lastAppliedPriority: Int? }
    private var entries: [String: Entry] = [:]
    private(set) var errorMessage: String?
    private let root: URL

    init(root: URL) {
        self.root = root
        do {
            let file = try url()
            if FileManager.default.fileExists(atPath: file.path) {
                let data = try Data(contentsOf: file)
                guard data.count <= 500_000 else { throw AIOutputError.invalidDraft }
                entries = try JSONDecoder().decode([String: Entry].self, from: data)
            }
        } catch { errorMessage = error.localizedDescription }
    }

    func followsAutomatic(_ task: PlanoraTask, defaults: UserDefaults = .standard) -> Bool {
        guard errorMessage == nil, defaults.string(forKey: AIPriorityMode.storageKey) != AIPriorityMode.manual.rawValue else { return false }
        if let entry = entries[task.id.uuidString] { return entry.lastAppliedPriority == task.importance }
        return true
    }

    func enableAutomatic(_ task: PlanoraTask) {
        storeEntry(Entry(lastAppliedPriority: task.importance), id: task.id)
    }

    func markManual(_ id: UUID) {
        if let entry = entries[id.uuidString], entry.lastAppliedPriority == nil { return }
        storeEntry(Entry(lastAppliedPriority: nil), id: id)
    }

    private func storeEntry(_ entry: Entry, id: UUID) {
        let old = entries[id.uuidString]
        entries[id.uuidString] = entry
        do { try persist() } catch { entries[id.uuidString] = old; errorMessage = error.localizedDescription }
    }

    func applyAutomatic(_ assessment: AIPriorityAssessment, task: PlanoraTask, context: ModelContext,
                        defaults: UserDefaults = .standard) {
        guard !context.hasChanges, followsAutomatic(task, defaults: defaults), assessment.input == AIPriorityInput(task: task),
              !task.isDeleted, !task.isArchived, !task.isCompleted else { return }
        persistPriority(assessment.recommendedPriority, task: task, context: context)
    }

    private func persistPriority(_ value: Int, task: PlanoraTask, context: ModelContext) {
        if entries[task.id.uuidString]?.lastAppliedPriority == value, task.importance == value { return }
        let old = entries
        entries[task.id.uuidString] = Entry(lastAppliedPriority: value)
        do {
            try persist()
            if task.importance == value { return }
            task.importance = value
            if !PlanoraTaskPersistence.save(context) {
                entries = old
                try persist()
                throw AIOutputError.saveFailed
            }
        } catch { entries = old; errorMessage = error.localizedDescription }
    }

    private func url() throws -> URL {
        guard root.path == root.resolvingSymlinksInPath().path else { throw LocalAIError.unsafeStorage }
        let file = root.appendingPathComponent("smart-priority.json")
        guard file.path == file.resolvingSymlinksInPath().path else { throw LocalAIError.unsafeStorage }
        return file
    }

    private func persist() throws {
        let file = try url()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(entries).write(to: file, options: .atomic)
    }
}
#endif

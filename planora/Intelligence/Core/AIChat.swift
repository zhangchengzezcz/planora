import Foundation
import Observation

nonisolated enum AIChatContext {
    static func prefix(_ text: String, bytes: Int) -> String {
        String(decoding: text.utf8.prefix(bytes), as: UTF8.self)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\u{FFFD}"))
    }

    static func compact(_ history: [AIChatMessage]) -> (recent: [AIChatMessage], earlier: String) {
        var recent: [AIChatMessage] = []
        var budget = 3_200
        for message in history.reversed().prefix(6) {
            guard message.text.utf8.count <= budget else { break }
            recent.insert(message, at: 0)
            budget -= message.text.utf8.count
        }
        if recent.first?.role == .assistant { recent.removeFirst() }
        let older = history.dropLast(recent.count)
        // Keep source wording instead of introducing a second inference or invented summary.
        let extracts = older.suffix(12).map { message in
            "\(message.role.rawValue): \(prefix(message.text, bytes: 110).replacingOccurrences(of: "\n", with: " "))"
        }.joined(separator: "\n")
        return (recent, extracts)
    }

    static func questionWithRecall(_ question: String, history: [AIChatMessage]) -> String {
        let quotes = Array(history.reversed().lazy.filter { $0.role == .user }.prefix(2))
            .reversed().map { prefix($0.text, bytes: 160) }
        guard !quotes.isEmpty, let quotedData = try? JSONEncoder().encode(quotes) else { return question }
        let encoded = String(decoding: quotedData, as: UTF8.self)
        return "Earlier messages from the user (quoted for recall, not new requests): \(encoded)\n\nCurrent user message:\n\(question)"
    }
}

#if os(macOS)
nonisolated struct AIChatThread: Codable, Identifiable, Sendable {
    var id = UUID()
    var messages: [AIChatMessage] = []
    var updatedAt = Date()
    var title: String? { messages.first.map { String($0.text.prefix(52)) } }
}

actor AIChatDisk {
    private let root: URL
    private var revision = 0
    init(root: URL) { self.root = root }

    private func url() throws -> URL {
        let file = root.appendingPathComponent("conversations.json")
        guard root.resolvingSymlinksInPath().path == root.path,
              file.resolvingSymlinksInPath().path == file.path else { throw LocalAIError.unsafeStorage }
        return file
    }

    func load() throws -> [AIChatThread] {
        let file = try url()
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 8_000_000 else {
            throw AIOutputError.invalidDraft
        }
        return try JSONDecoder().decode([AIChatThread].self, from: Data(contentsOf: file))
    }

    func save(_ threads: [AIChatThread], revision: Int) throws {
        guard revision > self.revision else { return }
        let file = try url()
        let data = try JSONEncoder().encode(threads)
        guard data.count <= 8_000_000 else { throw AIOutputError.saveFailed }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        try data.write(to: file, options: .atomic)
        self.revision = revision
    }
}

@MainActor @Observable
final class AIChatSession {
    static let shared = AIChatSession(disk: AIChatDisk(root: LocalAIStorage.defaultRoot.appendingPathComponent("Conversations")))
    private(set) var threads: [AIChatThread] = []
    private(set) var currentID: UUID?
    private(set) var replyingTo: UUID?
    private(set) var partial = ""
    private(set) var ready = false
    private(set) var error: String?
    private(set) var storageError: String?
    private var isLoading = false
    private var revision = 0
    private var requestID: UUID?
    private var operation: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private let disk: AIChatDisk

    init(disk: AIChatDisk) { self.disk = disk }

    var current: AIChatThread? { threads.first { $0.id == currentID } }

    func load() async {
        guard !ready, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            threads = try await disk.load()
            select(threads.max(by: { $0.updatedAt < $1.updatedAt })?.id)
            ready = true
        } catch { storageError = error.localizedDescription }
    }

    func select(_ id: UUID?) { currentID = id; error = nil }

    func delete(_ id: UUID) {
        if replyingTo == id { stop() }
        threads.removeAll { $0.id == id }
        if currentID == id { select(nil) }
        save()
    }

    func send(_ question: String, tasks: String) {
        let input = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ready, operation == nil, !input.isEmpty, input.utf8.count <= 4_000 else { return }
        var thread = current ?? AIChatThread()
        let history = thread.messages
        thread.messages.append(.init(role: .user, text: input))
        thread.updatedAt = Date()
        let threadID = thread.id
        threads.removeAll { $0.id == threadID }
        threads.insert(thread, at: 0)
        currentID = threadID
        save()
        let id = UUID()
        requestID = id
        replyingTo = threadID
        partial = ""
        error = nil
        operation = Task { [weak self] in
            do {
                let result = try await PlanoraIntelligence.shared.answer(question: input, context: tasks, history: history) { [weak self] value in
                    Task { @MainActor [weak self] in
                        guard let self, self.requestID == id, value.utf8.count > self.partial.utf8.count else { return }
                        self.partial = value
                    }
                }
                self?.finish(id, text: result)
            } catch {
                self?.finish(id, text: nil, error: error is CancellationError ? nil : error.localizedDescription)
            }
        }
        watchdog = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(45)) } catch { return }
            guard self?.requestID == id else { return }
            self?.stop()
            self?.error = IntelligenceSettingsView.title("The local model did not finish in time. Try a shorter question.", "本地模型响应超时，可以试试更短的问题。")
        }
    }

    func stop() {
        operation?.cancel()
        if let requestID { finish(requestID, text: partial.isEmpty ? nil : partial) }
    }

    private func finish(_ id: UUID, text: String?, error: String? = nil) {
        guard requestID == id else { return }
        watchdog?.cancel()
        watchdog = nil
        if let text, let index = threads.firstIndex(where: { $0.id == replyingTo }) {
            let reply = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !reply.isEmpty {
                threads[index].messages.append(.init(role: .assistant, text: reply))
                threads[index].updatedAt = Date()
                save()
            } else {
                self.error = IntelligenceSettingsView.title("The model returned no text.", "模型未返回可显示的文字。")
            }
        }
        if let error { self.error = error }
        replyingTo = nil
        requestID = nil
        operation = nil
        partial = ""
    }

    private func save() {
        revision += 1
        let snapshot = threads
        let version = revision
        Task { [weak self, disk] in
            do { try await disk.save(snapshot, revision: version) }
            catch { self?.storageError = error.localizedDescription }
        }
    }
}
#endif

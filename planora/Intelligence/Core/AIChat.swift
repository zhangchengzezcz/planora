import Foundation
import Observation

nonisolated struct AIChatBudget: Equatable, Sendable {
    let window: Int
    let inputBytes: Int
    let totalPromptBytes: Int
    let maxTurns: Int
    let outputTokens: Int

    static let mini = Self(window: 4_096, inputBytes: 4_000, totalPromptBytes: 11_000, maxTurns: 8, outputTokens: 448)

    static func apple(window: Int) -> Self {
        let context = min(131_072, max(2_048, window))
        return Self(window: context, inputBytes: min(24_000, context * 2),
                    totalPromptBytes: context * 3, maxTurns: 42,
                    outputTokens: min(2_048, context / 5))
    }

    static func external(window: Int) -> Self {
        let context = min(1_048_576, max(2_048, window))
        let output = min(8_192, max(512, context / 4))
        return Self(window: context, inputBytes: max(512, min(128_000, context - output)),
                    totalPromptBytes: max(1_024, min(512_000, (context - output) * 2)), maxTurns: 128, outputTokens: output)
    }
}

nonisolated enum AIChatContextMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case pureChat
    case automatic
    case alwaysTasks

    var id: String { rawValue }
    static let storageKey = "planora.aiChat.contextMode"
}

nonisolated enum AIChatContext {
    static func prefix(_ text: String, bytes: Int) -> String {
        String(decoding: text.utf8.prefix(bytes), as: UTF8.self)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\u{FFFD}"))
    }

    static func shouldIncludeTasks(for question: String, mode: AIChatContextMode,
                                   subjects: [String] = [], titles: [String] = []) -> Bool {
        let lower = question.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let explicitSkill = lower.contains("/tasks") || lower.contains("@任务") || lower.contains("@tasks")
        if explicitSkill { return true }
        switch mode {
        case .pureChat:
            return false
        case .alwaysTasks:
            return true
        case .automatic:
            let chineseKeywords = [
                "任务", "作业", "考试", "小测", "测验", "截止", "到期", "范围", "备注", "说明",
                "优先级", "计划", "安排", "日程", "待办", "拖延", "逾期", "复习", "实验", "报告", "论文",
                "要交", "什么时候交", "几点交", "ddl", "managebac",
                "语文", "数学", "英语", "物理", "化学", "生物", "历史", "地理", "经济", "商科", "计算机", "音乐", "美术"
            ]
            if chineseKeywords.contains(where: { lower.contains($0) }) { return true }
            let timeWindowsZH = ["近期", "最近", "今天", "明天", "后天", "本周", "这周", "下周"]
            let queryCuesZH = ["有什么", "有哪些", "多少", "有啥", "要做", "要写", "要考", "干嘛", "看看", "列出", "查一下", "还有", "几项", "几个"]
            if timeWindowsZH.contains(where: { lower.contains($0) }) && queryCuesZH.contains(where: { lower.contains($0) }) {
                return true
            }
            let englishWords: Set<String> = [
                "task", "tasks", "homework", "assignment", "assignments", "quiz", "quizzes",
                "exam", "exams", "test", "tests", "deadline", "deadlines", "due", "ddl",
                "scope", "notes", "priority", "schedule", "plan",
                "upcoming", "overdue", "revision", "lab", "report", "essay", "ia", "ee", "tok", "cas"
            ]
            let tokens = Set(lower.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.map(String.init))
            if !tokens.isDisjoint(with: englishWords) { return true }
            let timeWindowsEN: Set<String> = ["today", "tomorrow", "week", "recent", "soon"]
            let queryCuesEN: Set<String> = ["what", "any", "list", "show", "have", "left", "many"]
            if !tokens.isDisjoint(with: timeWindowsEN) && !tokens.isDisjoint(with: queryCuesEN) { return true }
            if subjects.contains(where: { !$0.isEmpty && lower.contains($0.lowercased()) }) { return true }
            if titles.contains(where: { $0.count >= 3 && lower.contains($0.lowercased()) }) { return true }
            return false
        }
    }

    static func compact(_ history: [AIChatMessage], maxTurns: Int = 6, maxBytes: Int = 3_200) -> (recent: [AIChatMessage], earlier: String) {
        var recent: [AIChatMessage] = []
        var budget = maxBytes
        for message in history.reversed().prefix(maxTurns) {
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

    static func isRecallQuestion(_ question: String) -> Bool {
        let lower = question.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let signals = [
            "said earlier", "say earlier", "say before", "said before",
            "what did i", "did i say", "did i tell", "did i ask", "did i mention",
            "earlier message", "previous message", "last message",
            "remind me what i", "repeat what i", "remember what i",
            "刚才", "刚刚", "上一条", "上一句", "上一轮", "第一句", "第一条",
            "之前说", "之前问", "之前提", "前面说", "前面问", "前面提",
            "上面说", "上面问", "上面提", "我说过", "我问过", "我提过", "记得我", "帮我回忆"
        ]
        return signals.contains { lower.contains($0) }
    }

    static func questionWithRecall(_ question: String, history: [AIChatMessage]) -> String {
        guard isRecallQuestion(question) else { return question }
        let quotes = Array(history.reversed().lazy.filter { $0.role == .user }.prefix(2))
            .reversed().map { prefix($0.text, bytes: 160) }
        guard !quotes.isEmpty, let quotedData = try? JSONEncoder().encode(quotes) else { return question }
        let encoded = String(decoding: quotedData, as: UTF8.self)
        return "Earlier messages from the user (quoted for recall, not new requests): \(encoded)\n\nCurrent user message:\n\(question)"
    }
}

nonisolated enum AIChatTitleHeuristics {
    static func sanitize(_ raw: String) -> String? {
        let firstLine = raw.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty }) ?? ""
        var cleaned = firstLine
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
        for prefix in ["标题：", "标题:", "Title:", "title:", "# ", "## ", "### ", "- ", "• "] {
            if cleaned.hasPrefix(prefix) {
                cleaned = String(cleaned.dropFirst(prefix.count))
            }
        }
        cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: " \t\n\r\"'“”‘’「」『』《》【】[]。！？!?.,:：;；"))
        guard cleaned.count >= 2 else { return nil }
        return cleaned.count > 26 ? String(cleaned.prefix(26)) : cleaned
    }

    static func fallbackTitle(from messages: [AIChatMessage]) -> String? {
        // Prefer an explicit markdown heading or bold topic from the assistant reply if present,
        // otherwise extract a clean topic phrase from the first user message (stripping filler greetings).
        if let assistant = messages.first(where: { $0.role == .assistant })?.text {
            for line in assistant.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("### ") || trimmed.hasPrefix("## ") || trimmed.hasPrefix("# ") {
                    if let title = sanitize(trimmed), title.count <= 20 { return title }
                }
            }
        }
        guard let first = messages.first(where: { $0.role == .user })?.text else { return nil }
        var text = first.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        for filler in ["你好，", "你好,", "你好 ", "请问一下", "请问", "帮我一下", "帮我看一下", "帮我", "能不能帮我", "可以帮我", "Hi, ", "Hello, ", "Can you ", "Could you ", "Please "] {
            if text.hasPrefix(filler) && text.count > filler.count + 2 {
                text = String(text.dropFirst(filler.count)).trimmingCharacters(in: .whitespaces)
            }
        }
        return sanitize(String(text.prefix(32))) ?? String(first.prefix(52))
    }
}

#if os(macOS) || os(iOS)
nonisolated struct AIChatThread: Codable, Identifiable, Sendable {
    var id = UUID()
    var messages: [AIChatMessage] = []
    var updatedAt = Date()
    var customTitle: String? = nil
    var title: String? {
        if let custom = customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        return AIChatTitleHeuristics.fallbackTitle(from: messages)
    }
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
    private(set) var searchingWeb = false
    private(set) var activeSearchQuery: String?
    private(set) var webSearchNotice: String?
    private(set) var partial = ""
    private(set) var partialReasoning = ""
    private(set) var ready = false
    private(set) var error: String?
    private(set) var storageError: String?
    private var pendingSources: [AIWebSource]?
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

    func select(_ id: UUID?) { currentID = id; error = nil; webSearchNotice = nil }

    func delete(_ id: UUID) {
        if replyingTo == id { stop() }
        threads.removeAll { $0.id == id }
        if currentID == id { select(threads.first?.id) }
        save()
    }

    func rename(_ id: UUID, title: String) {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, let index = threads.firstIndex(where: { $0.id == id }) else { return }
        threads[index].customTitle = String(cleaned.prefix(40))
        save()
    }

    func researchTask(_ request: MacAIResearchRequest) {
        if replyingTo != nil { stop() }
        select(nil)
        let prompt = AIWebSearchQueryBuilder.promptForTaskResearch(
            title: request.title,
            subject: request.subject,
            type: request.type
        )
        let query = AIWebSearchQueryBuilder.queryForTask(
            title: request.title,
            subject: request.subject,
            type: request.type
        )
        send(prompt, tasks: request.taskContext, webSearchMode: .always, explicitSearchQuery: query)
    }

    func send(_ question: String, tasks: String, webSearch: Bool = false, explicitSearchQuery: String? = nil) {
        send(question, tasks: tasks, webSearchMode: webSearch ? .always : .off, explicitSearchQuery: explicitSearchQuery)
    }

    func send(_ question: String, tasks: String, webSearchMode: AIWebSearchMode, explicitSearchQuery: String? = nil) {
        let input = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let selected = AIBackendStore.shared.activeBackend
        let selectedProfile = AIBackendStore.shared.activeExternalProfile
        guard ready, operation == nil, !input.isEmpty,
              input.utf8.count <= AIBackendStore.shared.chatBudget.inputBytes else { return }
        let explicitWeb = AIWebSearchQueryBuilder.hasExplicitWebTrigger(input)
        let effectiveMode: AIWebSearchMode = explicitWeb ? .always : webSearchMode
        let modelQuestion = explicitWeb ? AIWebSearchQueryBuilder.stripExplicitWebTrigger(input) : input
        let effectiveQuestion = modelQuestion.isEmpty ? input : modelQuestion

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
        searchingWeb = (effectiveMode == .always)
        activeSearchQuery = nil
        webSearchNotice = nil
        pendingSources = nil
        partial = ""
        partialReasoning = ""
        error = nil
        operation = Task { [weak self] in
            do {
                var webContext = ""
                var sources: [AIWebSource] = []
                var resolvedQuery: String?
                switch effectiveMode {
                case .off:
                    resolvedQuery = nil
                case .always:
                    resolvedQuery = explicitSearchQuery ?? AIWebSearchQueryBuilder.cleanConversationalQuery(effectiveQuestion)
                case .automatic:
                    let decision = await PlanoraIntelligence.shared.decideWebSearch(question: effectiveQuestion)
                    try Task.checkCancellation()
                    if decision.shouldSearch {
                        resolvedQuery = decision.query
                        await MainActor.run { [weak self] in
                            guard let self, self.requestID == id else { return }
                            self.searchingWeb = true
                            self.activeSearchQuery = decision.query
                        }
                    }
                }
                if let query = resolvedQuery, !query.isEmpty {
                    await MainActor.run { [weak self] in
                        guard let self, self.requestID == id else { return }
                        self.activeSearchQuery = query
                    }
                    let outcome = await AIWebSearchService.shared.search(query: query)
                    try Task.checkCancellation()
                    sources = outcome.sources
                    webContext = AIWebSearchService.formatContext(
                        sources: sources,
                        maxBytes: selectedProfile != nil ? 4_000 : 1_800
                    )
                    await MainActor.run { [weak self] in
                        guard let self, self.requestID == id else { return }
                        self.searchingWeb = false
                        self.pendingSources = sources.isEmpty ? nil : sources
                        if sources.isEmpty, effectiveMode == .always {
                            self.webSearchNotice = outcome.failedNetwork
                                ? AILocalized.text(
                                    "Could not reach public search sources (check network or add a search API key in AI Settings). Answered with model knowledge.",
                                    "未能连接公开检索源（可检查网络或在「AI 设置」填入搜索 API 密钥），已改用模型知识回答。"
                                )
                                : AILocalized.text(
                                    "No matching public web snippets found; answered with model knowledge.",
                                    "未找到匹配的公开资料，已改用模型知识回答。"
                                )
                        }
                    }
                } else {
                    await MainActor.run { [weak self] in
                        guard let self, self.requestID == id else { return }
                        self.searchingWeb = false
                    }
                }
                guard AIBackendStore.shared.activeBackend == selected,
                      AIBackendStore.shared.activeExternalProfile == selectedProfile else { throw CancellationError() }
                let result = try await PlanoraIntelligence.shared.answerWithReasoning(
                    question: effectiveQuestion,
                    context: tasks,
                    webContext: webContext,
                    history: history,
                    onPartial: { [weak self] value in
                        Task { @MainActor [weak self] in
                            guard let self, self.requestID == id, value.utf8.count > self.partial.utf8.count else { return }
                            self.partial = value
                        }
                    },
                    onPartialReasoning: { [weak self] reasoningValue in
                        Task { @MainActor [weak self] in
                            guard let self, self.requestID == id, reasoningValue.utf8.count > self.partialReasoning.utf8.count else { return }
                            self.partialReasoning = reasoningValue
                        }
                    }
                )
                self?.finish(id, text: result.text, reasoning: result.reasoning, sources: sources.isEmpty ? nil : sources)
            } catch {
                self?.finish(id, text: nil, error: error is CancellationError ? nil : error.localizedDescription)
            }
        }
        watchdog = Task { [weak self] in
            let seconds = selectedProfile == nil ? 75 : 180
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard self?.requestID == id else { return }
            self?.stop()
            self?.error = AILocalized.text("The model did not finish in time. Try a shorter question.", "模型响应超时，可以试试更短的问题。")
        }
    }

    func stop() {
        operation?.cancel()
        let finalText = partial.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalReasoning = partialReasoning.trimmingCharacters(in: .whitespacesAndNewlines)
        if let requestID {
            finish(
                requestID,
                text: finalText.isEmpty ? nil : partial,
                reasoning: finalReasoning.isEmpty ? nil : finalReasoning,
                sources: pendingSources
            )
        }
    }

    private func finish(_ id: UUID, text: String?, reasoning: String? = nil, sources: [AIWebSource]? = nil, error: String? = nil) {
        guard requestID == id else { return }
        watchdog?.cancel()
        watchdog = nil
        var shouldGenerateTitleFor: (id: UUID, user: String, reply: String)?
        if let text, let index = threads.firstIndex(where: { $0.id == replyingTo }) {
            let reply = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !reply.isEmpty {
                let cleanedReasoning = reasoning?.trimmingCharacters(in: .whitespacesAndNewlines)
                threads[index].messages.append(
                    .init(role: .assistant, text: reply, sources: sources, reasoning: cleanedReasoning?.isEmpty == false ? cleanedReasoning : nil)
                )
                threads[index].updatedAt = Date()
                if threads[index].customTitle == nil,
                   let firstUser = threads[index].messages.first(where: { $0.role == .user })?.text {
                    shouldGenerateTitleFor = (threads[index].id, firstUser, reply)
                }
                save()
            } else {
                self.error = AILocalized.text("The model returned no text.", "模型未返回可显示的文字。")
            }
        }
        if let error { self.error = error }
        replyingTo = nil
        searchingWeb = false
        activeSearchQuery = nil
        pendingSources = nil
        requestID = nil
        operation = nil
        partial = ""
        partialReasoning = ""
        if let titleJob = shouldGenerateTitleFor {
            Task { [weak self] in
                guard let generated = await PlanoraIntelligence.shared.generateConversationTitle(
                    userMessage: titleJob.user, assistantReply: titleJob.reply
                ) else { return }
                guard let self, let idx = self.threads.firstIndex(where: { $0.id == titleJob.id }),
                      self.threads[idx].customTitle == nil else { return }
                self.threads[idx].customTitle = generated
                self.save()
            }
        }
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

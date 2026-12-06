import Foundation
import Observation

nonisolated struct AIChatBudget: Equatable, Sendable {
    let window: Int
    let inputBytes: Int
    let totalPromptBytes: Int
    let maxTurns: Int
    let outputTokens: Int

    static func mini(window: Int? = nil) -> Self {
        #if os(iOS)
        let defaultWindow = 32_768
        let resolved = min(65_536, max(4_096, window ?? defaultWindow))
        return Self(
            window: resolved,
            inputBytes: min(32_000, resolved),
            totalPromptBytes: min(96_000, resolved * 2),
            maxTurns: 48,
            outputTokens: 2_048
        )
        #else
        let defaultWindow = 131_072
        let resolved = min(131_072, max(4_096, window ?? defaultWindow))
        return Self(
            window: resolved,
            inputBytes: min(96_000, resolved),
            totalPromptBytes: min(262_144, resolved * 2),
            maxTurns: 80,
            outputTokens: 2_048
        )
        #endif
    }

    static let mini = AIChatBudget.mini()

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

    static func shouldIncludeTasks(for question: String, history: [AIChatMessage] = [],
                                   mode: AIChatContextMode,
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
            if hasDirectTaskIntent(lower: lower, subjects: subjects, titles: titles) {
                return true
            }
            // Preserve task grounding smoothly across natural follow-up turns.
            if !history.isEmpty, isFollowUpContinuation(lower: lower) {
                for prior in history.suffix(4).reversed() {
                    let priorLower = prior.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if hasDirectTaskIntent(lower: priorLower, subjects: subjects, titles: titles) {
                        return true
                    }
                    if prior.role == .assistant && titles.contains(where: { $0.count >= 3 && priorLower.contains($0.lowercased()) }) {
                        return true
                    }
                }
            }
            return false
        }
    }

    private static func hasDirectTaskIntent(lower: String, subjects: [String], titles: [String]) -> Bool {
        guard !lower.isEmpty else { return false }
        if lower.contains("/tasks") || lower.contains("@任务") || lower.contains("@tasks") { return true }

        let directTaskWordsZH = [
            "任务", "作业", "截止", "到期", "待办", "逾期", "拖延", "ddl", "managebac",
            "待完成", "未完成", "要交", "什么时候交", "几点交", "作业要求", "老师要求",
            "考试范围", "任务详情", "清单", "提醒", "排期", "日程", "计划表", "学习计划",
            "规划一下", "安排一下"
        ]
        if directTaskWordsZH.contains(where: { lower.contains($0) }) { return true }

        let timeWindowsZH = ["今天", "明天", "后天", "这周", "本周", "下周", "近期", "最近", "接下来"]
        let queryCuesZH = ["有什么", "有哪些", "多少", "有啥", "要做", "要写", "要考", "干嘛", "干啥", "看看", "列出", "查一下", "还有", "几项", "几个", "安排", "计划", "复习", "要忙", "任务", "作业"]
        if timeWindowsZH.contains(where: { lower.contains($0) }) && queryCuesZH.contains(where: { lower.contains($0) }) {
            return true
        }

        let personalWorkloadCuesZH = ["我的", "我这", "我有", "帮我排", "帮我规划", "帮我安排", "要交", "截止", "待完成", "未完成", "范围"]
        let academicWorkWordsZH = ["作业", "课", "考试", "小测", "测验", "实验报告", "论文", "quiz", "ia", "ee", "tok", "cas"]
        let matchesSubject = subjects.contains(where: { !$0.isEmpty && lower.contains($0.lowercased()) })
        if (personalWorkloadCuesZH.contains(where: { lower.contains($0) }) && (matchesSubject || academicWorkWordsZH.contains(where: { lower.contains($0) }))) {
            return true
        }
        // Specific exam/quiz + query/scope/date cues
        let specificAssessmentZH = ["quiz", "小测", "测验", "考试", "月考", "期中", "期末"]
        let assessmentDetailCuesZH = ["范围", "什么时候", "几点", "哪天", "准备", "复习", "要求", "内容"]
        if specificAssessmentZH.contains(where: { lower.contains($0) }) && assessmentDetailCuesZH.contains(where: { lower.contains($0) }) {
            return true
        }

        let englishTaskWords: Set<String> = [
            "task", "tasks", "homework", "assignment", "assignments", "deadline", "deadlines",
            "due", "ddl", "overdue", "upcoming", "todo", "managebac", "schedule", "workload",
            "syllabus", "rubric"
        ]
        let tokens = Set(lower.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.map(String.init))
        if !tokens.isDisjoint(with: englishTaskWords) { return true }
        if lower.contains("to-do") { return true }

        let timeWindowsEN: Set<String> = ["today", "tomorrow", "week", "recent", "soon"]
        let queryCuesEN: Set<String> = ["what", "any", "list", "show", "have", "left", "many"]
        if !tokens.isDisjoint(with: timeWindowsEN) && !tokens.isDisjoint(with: queryCuesEN) { return true }

        let personalEN: Set<String> = ["my", "i"]
        let academicEN: Set<String> = ["quiz", "quizzes", "exam", "exams", "test", "tests", "essay", "report", "lab", "ia", "ee", "tok", "cas", "revision", "plan", "study"]
        if !tokens.isDisjoint(with: personalEN) && (!tokens.isDisjoint(with: academicEN) || matchesSubject) {
            return true
        }

        if titles.contains(where: { $0.count >= 3 && lower.contains($0.lowercased()) }) { return true }
        return false
    }

    private static func isFollowUpContinuation(lower: String) -> Bool {
        let anaphoricCues = [
            "它", "这个", "那个", "这项", "那项", "第一个", "第二个", "第三个", "最后一个",
            "上面", "前面", "刚才", "继续", "展开", "详细", "具体", "多久", "怎么安排",
            "怎么拆", "先做", "优先", "老师", "要求", "范围", "备注", "还有吗", "其他的", "哪个", "哪门",
            "it", "that", "this", "first", "second", "third", "more", "detail", "details",
            "how long", "break it down", "which one", "what else", "teacher", "priority", "priorities"
        ]
        if anaphoricCues.contains(where: { lower.contains($0) }) { return true }
        let topicShiftSignals = [
            "换个话题", "不说这个", "顺便问下", "另外问一下", "写一段代码", "写个代码",
            "python", "swift", "javascript", "翻译", "讲个笑话", "写首诗", "无关"
        ]
        if topicShiftSignals.contains(where: { lower.contains($0) }) { return false }
        return lower.count <= 24
    }

    static func compact(_ history: [AIChatMessage], maxTurns: Int = 40, maxBytes: Int = 96_000) -> (recent: [AIChatMessage], earlier: String) {
        var recent: [AIChatMessage] = []
        var budget = maxBytes
        for message in history.reversed().prefix(maxTurns) {
            guard message.text.utf8.count <= budget else { break }
            recent.insert(message, at: 0)
            budget -= message.text.utf8.count
        }
        if recent.first?.role == .assistant { recent.removeFirst() }
        let older = history.dropLast(recent.count)
        let extracts = older.suffix(12).map { message in
            "\(message.role.rawValue): \(prefix(message.text, bytes: 180).replacingOccurrences(of: "\n", with: " "))"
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
        // Preserve natural user phrasing without artificial JSON wrapper injection;
        // full multi-turn history already supplies conversational continuity.
        question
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
                    let decision = await PlanoraIntelligence.shared.decideWebSearch(question: effectiveQuestion, history: history)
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
                        maxBytes: selectedProfile != nil ? 6_000 : 4_000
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
            let seconds = selectedProfile == nil ? 120 : 180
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

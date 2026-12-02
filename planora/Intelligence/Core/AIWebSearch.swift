import Foundation

nonisolated struct AIWebSource: Codable, Identifiable, Equatable, Hashable, Sendable {
    var id: String { url }
    let title: String
    let url: String
    let snippet: String
    let provider: String
}

nonisolated enum AIWebSearchMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case off
    case automatic
    case always

    var id: String { rawValue }
    static let storageKey = "planora.aiChat.webSearchMode"

    var title: String {
        switch self {
        case .off: AILocalized.text("Off", "关闭联网")
        case .automatic: AILocalized.text("Auto Search", "智能联网")
        case .always: AILocalized.text("Always Search", "始终联网")
        }
    }

    var subtitle: String {
        switch self {
        case .off: AILocalized.text("Only use /web to trigger search manually.", "默认不联网，仅输入 /web 时单次检索。")
        case .automatic: AILocalized.text("Model decides if live web info is needed and picks keywords.", "由模型自主判断是否需要联网，并自动提炼搜索关键词。")
        case .always: AILocalized.text("Search public study sources on every message.", "每次提问都检索公开参考资料。")
        }
    }
}

nonisolated enum AIWebSearchSettings {
    static let enabledKey = "planora.aiChat.webSearchEnabled"
    static let modeKey = AIWebSearchMode.storageKey
    static let tavilyAPIKey = "planora.aiWebSearch.tavilyAPIKey"
    static let braveAPIKey = "planora.aiWebSearch.braveAPIKey"
    static let googleAPIKey = "planora.aiWebSearch.googleAPIKey"
    static let googleCX = "planora.aiWebSearch.googleCX"

    static func trimmedKey(_ key: String, defaults: UserDefaults = .standard) -> String? {
        let value = (defaults.string(forKey: key) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    static func resolvedMode(defaults: UserDefaults = .standard) -> AIWebSearchMode {
        if let raw = defaults.string(forKey: modeKey), let mode = AIWebSearchMode(rawValue: raw) {
            return mode
        }
        return defaults.bool(forKey: enabledKey) ? .always : .automatic
    }
}

nonisolated struct AIWebSearchOutcome: Equatable, Sendable {
    let query: String
    let sources: [AIWebSource]
    let failedNetwork: Bool
}

nonisolated enum AIWebSearchQueryBuilder {
    static func hasExplicitWebTrigger(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.hasPrefix("/web ") || lower == "/web"
            || lower.hasPrefix("/search ") || lower == "/search" || lower.contains(" /web ")
            || lower.hasPrefix("@联网") || lower.hasPrefix("@搜索")
            || lower.contains("联网搜索") || lower.contains("上网查") || lower.contains("网上查")
    }

    static func stripExplicitWebTrigger(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for pattern in [#"^(?:/web|/search)(?:\s+|$)"#, #"^(?:@联网|@搜索)\s*"#, #"\s+/web(?:\s+|$)"#] {
            text = text.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        for phrase in ["联网搜索", "上网查", "网上查"] {
            text = text.replacingOccurrences(of: phrase, with: " ")
        }
        text = text.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Produces a privacy-safe, concise public search query (strips URLs, emails, slash commands, excess length).
    static func sanitize(_ raw: String) -> String {
        var text = stripExplicitWebTrigger(raw)
        for token in ["/tasks", "@任务", "@tasks"] {
            text = text.replacingOccurrences(of: token, with: " ", options: .caseInsensitive)
        }
        // Strip email addresses and raw URLs so private identifiers are never leaked.
        text = text.replacingOccurrences(of: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"https?://\S+"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"[\r\n\t]+"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count > 120 {
            text = String(text.prefix(120)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    /// Builds a privacy-safe academic query using ONLY task subject + title (never notes, deadlines, or names).
    static func queryForTask(title: String, subject: String, type: String = "") -> String {
        var cleanedTitle = title
            .replacingOccurrences(of: #"(?i)\b(due|submit|upload|pdf|docx|managebac|homework|assignment|task)\b"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"(提交|上传|截止|作业|任务|请完成)"#, with: " ", options: .regularExpression)
        cleanedTitle = sanitize(cleanedTitle)
        let cleanedSubject = sanitize(subject)
            .replacingOccurrences(of: #"(?i)\b(HL|SL|MYP|DP|IGCSE|IB|AP|Grade\s*\d+)\b"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let combined: String
        if cleanedSubject.isEmpty || cleanedTitle.localizedCaseInsensitiveContains(cleanedSubject) {
            combined = cleanedTitle
        } else {
            combined = "\(cleanedSubject) \(cleanedTitle)"
        }
        return sanitize(combined)
    }

    /// Removes conversational filler phrases so search engines receive crisp topic keywords.
    static func cleanConversationalQuery(_ raw: String) -> String {
        var text = sanitize(raw)
        let chineseFillers = [
            "请帮我查一下", "请帮我搜一下", "请帮我查", "请帮我", "帮我查一下", "帮我搜一下", "帮我找一下",
            "我想了解一下", "我想知道", "请你告诉我", "能不能告诉我", "能告诉我", "请问一下", "请问",
            "什么是", "介绍一下", "解释一下", "总结一下", "分析一下", "比较一下",
            "联网搜索", "上网查一下", "上网查", "网上查一下", "网上查", "搜一下", "查一下",
            "是什么", "是什么意思", "有什么区别", "怎么理解", "有哪些", "吗？", "吗?", "呢？", "呢?"
        ]
        for phrase in chineseFillers {
            text = text.replacingOccurrences(of: phrase, with: " ")
        }
        let englishPattern = #"(?i)\b(please|can you|could you|would you|tell me about|explain|search for|look up|find out|what is|what are|who is|how does|how to|why does|why is)\b"#
        text = text.replacingOccurrences(of: englishPattern, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"[？?！!。，“”"'\(\)（）【】]+"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? sanitize(raw) : cleaned
    }

    /// Tokenizes Latin words and CJK unigrams/bigrams for web-result relevance scoring.
    static func queryTokens(for query: String) -> [String] {
        let lower = query.lowercased()
        let stopWords: Set<String> = [
            "the", "and", "for", "with", "from", "into", "that", "this", "what", "when", "where",
            "which", "about", "how", "why", "are", "was", "were", "have", "has", "will", "can", "you"
        ]
        var tokens: [String] = []
        var latin = ""
        var cjkChars: [Character] = []

        func flushLatin() {
            if latin.count >= 2, !stopWords.contains(latin) { tokens.append(latin) }
            latin = ""
        }
        func flushCJK() {
            if cjkChars.count >= 2 {
                for i in 0..<(cjkChars.count - 1) {
                    tokens.append(String([cjkChars[i], cjkChars[i + 1]]))
                }
            } else if cjkChars.count == 1 {
                tokens.append(String(cjkChars[0]))
            }
            cjkChars.removeAll()
        }

        for ch in lower {
            if ch.isASCII && (ch.isLetter || ch.isNumber) {
                flushCJK()
                latin.append(ch)
            } else if ch.unicodeScalars.allSatisfy({ (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) }) {
                flushLatin()
                cjkChars.append(ch)
            } else {
                flushLatin()
                flushCJK()
            }
        }
        flushLatin()
        flushCJK()
        return Array(Set(tokens))
    }

    static func promptForTaskResearch(title: String, subject: String, type: String = "") -> String {
        let isChinese = containsCJK(title) || containsCJK(subject)
            || PlanoraLocalization.preferredLocale.language.languageCode?.identifier == "zh"
        let subjectPart = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        if isChinese {
            let prefix = subjectPart.isEmpty ? "「\(title)」" : "「\(subjectPart) · \(title)」"
            return "请帮我围绕任务\(prefix)整理核心概念、参考资料要点和学习切入步骤。"
        } else {
            let prefix = subjectPart.isEmpty ? "\"\(title)\"" : "\"\(subjectPart): \(title)\""
            return "Help me research key concepts, reference points, and a concise study approach for the task \(prefix)."
        }
    }

    static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
                || (0x3400...0x4DBF).contains(scalar.value)
                || (0x3040...0x30FF).contains(scalar.value)
        }
    }
}

actor AIWebSearchService {
    static let shared = AIWebSearchService()

    func search(query rawQuery: String, defaults: UserDefaults = .standard) async -> AIWebSearchOutcome {
        let query = AIWebSearchQueryBuilder.cleanConversationalQuery(rawQuery)
        guard !query.isEmpty else {
            return AIWebSearchOutcome(query: "", sources: [], failedNetwork: false)
        }
        let proxySession = makeSession(useProxy: true, defaults: defaults)
        let directSession = makeSession(useProxy: false, defaults: defaults)
        defer {
            proxySession.finishTasksAndInvalidate()
            directSession.finishTasksAndInvalidate()
        }

        // 1. Optional user-configured full web search APIs (Google CSE / Tavily / Brave) take priority when configured.
        if let googleKey = AIWebSearchSettings.trimmedKey(AIWebSearchSettings.googleAPIKey, defaults: defaults),
           let googleCX = AIWebSearchSettings.trimmedKey(AIWebSearchSettings.googleCX, defaults: defaults) {
            if let results = try? await searchGoogleCSE(query: query, apiKey: googleKey, cx: googleCX, session: proxySession) {
                let unique = Self.deduplicateSources(results, limit: 4)
                if !unique.isEmpty {
                    return AIWebSearchOutcome(query: query, sources: unique, failedNetwork: false)
                }
            }
        }
        if let tavilyKey = AIWebSearchSettings.trimmedKey(AIWebSearchSettings.tavilyAPIKey, defaults: defaults) {
            if let results = try? await searchTavily(query: query, apiKey: tavilyKey, session: proxySession) {
                let unique = Self.deduplicateSources(results, limit: 4)
                if !unique.isEmpty {
                    return AIWebSearchOutcome(query: query, sources: unique, failedNetwork: false)
                }
            }
        }
        if let braveKey = AIWebSearchSettings.trimmedKey(AIWebSearchSettings.braveAPIKey, defaults: defaults) {
            if let results = try? await searchBrave(query: query, apiKey: braveKey, session: proxySession) {
                let unique = Self.deduplicateSources(results, limit: 4)
                if !unique.isEmpty {
                    return AIWebSearchOutcome(query: query, sources: unique, failedNetwork: false)
                }
            }
        }

        // 2. Built-in zero-key multi-region search:
        //    - Mainland China direct (no proxy needed): Bing China RSS + Baidu Baike OpenAPI
        //    - International (auto-adapts to Clash/Stash/system proxy): Google News RSS + Bing Global RSS + Wikipedia + DuckDuckGo + OpenAlex
        let isCJK = AIWebSearchQueryBuilder.containsCJK(query)
        let (sources, anySucceeded) = await withTaskGroup(of: (results: [AIWebSource], succeeded: Bool).self) { group in
            // China mainland direct sources
            group.addTask { await self.safeFetch { try await self.searchBingRSS(query: query, host: "cn.bing.com", provider: "必应", session: directSession) } }
            if isCJK {
                group.addTask { await self.safeFetch { try await self.searchBaiduBaike(query: query, session: directSession) } }
                group.addTask { await self.safeFetch { try await self.searchWikipedia(query: query, lang: "zh", session: proxySession) } }
            }
            // International / proxy-adapted sources (Google + Global Bing + Wikipedia + DuckDuckGo + OpenAlex)
            group.addTask { await self.safeFetch { try await self.searchGoogleNewsRSS(query: query, isCJK: isCJK, session: proxySession) } }
            group.addTask { await self.safeFetch { try await self.searchBingRSS(query: query, host: "www.bing.com", provider: "Bing", session: proxySession) } }
            group.addTask { await self.safeFetch { try await self.searchWikipedia(query: query, lang: "en", session: proxySession) } }
            group.addTask { await self.safeFetch { try await self.searchDuckDuckGo(query: query, session: proxySession) } }
            group.addTask { await self.safeFetch { try await self.searchOpenAlex(query: query, session: proxySession) } }

            var collected: [AIWebSource] = []
            var ok = false
            for await item in group {
                if item.succeeded { ok = true }
                collected.append(contentsOf: item.results)
            }
            return (collected, ok)
        }

        let ranked = Self.deduplicateAndRank(sources, preferChinese: isCJK, limit: 4, query: query)
        return AIWebSearchOutcome(query: query, sources: ranked, failedNetwork: !anySucceeded && ranked.isEmpty)
    }

    /// Formats retrieved web sources into a tight byte-bounded context block suitable for a 1B local model.
    nonisolated static func formatContext(sources: [AIWebSource], maxBytes: Int = 1_800) -> String {
        guard !sources.isEmpty else { return "" }
        var lines: [String] = []
        var used = 0
        for (idx, source) in sources.prefix(4).enumerated() {
            let cleanTitle = cleanSnippet(source.title, maxChars: 90)
            let cleanBody = cleanSnippet(source.snippet, maxChars: 340)
            guard !cleanTitle.isEmpty, !cleanBody.isEmpty else { continue }
            let block = "[\(idx + 1)] \(cleanTitle) (\(source.provider))\n\(cleanBody)"
            let cost = block.utf8.count + (lines.isEmpty ? 0 : 2)
            if used + cost > maxBytes {
                if lines.isEmpty {
                    lines.append(AIChatContext.prefix(block, bytes: maxBytes))
                }
                break
            }
            lines.append(block)
            used += cost
        }
        return lines.joined(separator: "\n\n")
    }

    // MARK: - Transport (Auto-Adapts to System / Clash / Stash Proxy)

    private func makeSession(useProxy: Bool, defaults: UserDefaults) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 11
        config.waitsForConnectivity = false
        config.httpAdditionalHeaders = [
            "User-Agent": "Planora/2.4 (macOS; Local Study Assistant)",
            "Accept": "application/json, application/rss+xml, application/xml, */*"
        ]
        #if os(macOS)
        if useProxy {
            let resolved = DownloadProxyResolver.resolve(defaults: defaults)
            if let dict = resolved.dictionary {
                config.connectionProxyDictionary = dict
            }
        } else {
            config.connectionProxyDictionary = [:]
        }
        #endif
        return URLSession(configuration: config)
    }

    private func safeFetch(_ work: () async throws -> [AIWebSource]) async -> (results: [AIWebSource], succeeded: Bool) {
        do {
            return (try await work(), true)
        } catch {
            return ([], false)
        }
    }

    // MARK: - China Mainland & International Public Search Providers

    private func fetchCheckedData(url: URL, session: URLSession) async throws -> Data {
        try await fetchCheckedData(request: URLRequest(url: url), session: session)
    }

    private func fetchCheckedData(request: URLRequest, session: URLSession) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    private func searchBingRSS(query: String, host: String, provider: String, session: URLSession) async throws -> [AIWebSource] {
        var components = URLComponents(string: "https://\(host)/search")
        components?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "format", value: "rss")
        ]
        guard let url = components?.url else { return [] }
        let data = try await fetchCheckedData(url: url, session: session)
        return Self.parseRSSResponse(data, provider: provider, limit: 3)
    }

    private func searchBaiduBaike(query: String, session: URLSession) async throws -> [AIWebSource] {
        // Extract primary concept keyword for Baidu Baike lemma lookup (first whitespace-separated phrase or whole short query).
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = trimmed.count <= 18 ? trimmed : (trimmed.split(separator: " ").first.map(String.init) ?? trimmed)
        var components = URLComponents(string: "https://baike.baidu.com/api/openapi/BaikeLemmaCardApi")
        components?.queryItems = [
            URLQueryItem(name: "scope", value: "103"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "appid", value: "379020"),
            URLQueryItem(name: "bk_key", value: key),
            URLQueryItem(name: "bk_length", value: "360")
        ]
        guard let url = components?.url else { return [] }
        let data = try await fetchCheckedData(url: url, session: session)
        return Self.parseBaiduBaikeResponse(data)
    }

    private func searchGoogleNewsRSS(query: String, isCJK: Bool, session: URLSession) async throws -> [AIWebSource] {
        var components = URLComponents(string: "https://news.google.com/rss/search")
        components?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "hl", value: isCJK ? "zh-CN" : "en-US"),
            URLQueryItem(name: "gl", value: isCJK ? "CN" : "US"),
            URLQueryItem(name: "ceid", value: isCJK ? "CN:zh-Hans" : "US:en")
        ]
        guard let url = components?.url else { return [] }
        let data = try await fetchCheckedData(url: url, session: session)
        return Self.parseRSSResponse(data, provider: "Google", limit: 3)
    }

    private func searchGoogleCSE(query: String, apiKey: String, cx: String, session: URLSession) async throws -> [AIWebSource] {
        var components = URLComponents(string: "https://www.googleapis.com/customsearch/v1")
        components?.queryItems = [
            URLQueryItem(name: "key", value: apiKey),
            URLQueryItem(name: "cx", value: cx),
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "num", value: "4")
        ]
        guard let url = components?.url else { return [] }
        let data = try await fetchCheckedData(url: url, session: session)
        return Self.parseGoogleCSEResponse(data)
    }

    private func searchWikipedia(query: String, lang: String, session: URLSession) async throws -> [AIWebSource] {
        var components = URLComponents(string: "https://\(lang).wikipedia.org/w/api.php")
        components?.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "generator", value: "search"),
            URLQueryItem(name: "gsrsearch", value: query),
            URLQueryItem(name: "gsrlimit", value: "3"),
            URLQueryItem(name: "prop", value: "extracts|info"),
            URLQueryItem(name: "exintro", value: "1"),
            URLQueryItem(name: "explaintext", value: "1"),
            URLQueryItem(name: "exchars", value: "420"),
            URLQueryItem(name: "inprop", value: "url"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "utf8", value: "1")
        ]
        guard let url = components?.url else { return [] }
        let data = try await fetchCheckedData(url: url, session: session)
        return Self.parseWikipediaResponse(data, lang: lang)
    }

    private func searchDuckDuckGo(query: String, session: URLSession) async throws -> [AIWebSource] {
        var components = URLComponents(string: "https://api.duckduckgo.com/")
        components?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "no_html", value: "1"),
            URLQueryItem(name: "skip_disambig", value: "1")
        ]
        guard let url = components?.url else { return [] }
        let data = try await fetchCheckedData(url: url, session: session)
        return Self.parseDuckDuckGoResponse(data)
    }

    private func searchOpenAlex(query: String, session: URLSession) async throws -> [AIWebSource] {
        var components = URLComponents(string: "https://api.openalex.org/works")
        components?.queryItems = [
            URLQueryItem(name: "search", value: query),
            URLQueryItem(name: "per-page", value: "2"),
            URLQueryItem(name: "select", value: "display_name,doi,primary_location,publication_year,abstract_inverted_index")
        ]
        guard let url = components?.url else { return [] }
        let data = try await fetchCheckedData(url: url, session: session)
        return Self.parseOpenAlexResponse(data)
    }

    private func searchTavily(query: String, apiKey: String, session: URLSession) async throws -> [AIWebSource] {
        guard let url = URL(string: "https://api.tavily.com/search") else { return [] }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "api_key": apiKey,
            "query": query,
            "search_depth": "basic",
            "max_results": 4,
            "include_answer": false
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data = try await fetchCheckedData(request: req, session: session)
        return Self.parseTavilyResponse(data)
    }

    private func searchBrave(query: String, apiKey: String, session: URLSession) async throws -> [AIWebSource] {
        var components = URLComponents(string: "https://api.search.brave.com/res/v1/web/search")
        components?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "count", value: "4")
        ]
        guard let url = components?.url else { return [] }
        var req = URLRequest(url: url)
        req.setValue(apiKey, forHTTPHeaderField: "X-Subscription-Token")
        let data = try await fetchCheckedData(request: req, session: session)
        return Self.parseBraveResponse(data)
    }

    // MARK: - Pure JSON & RSS Parsers (Unit-Testable)

    nonisolated static func parseRSSResponse(_ data: Data, provider: String, limit: Int = 3) -> [AIWebSource] {
        final class RSSDelegate: NSObject, XMLParserDelegate {
            var items: [(title: String, link: String, description: String)] = []
            private var inItem = false
            private var currentElement = ""
            private var currentTitle = ""
            private var currentLink = ""
            private var currentDescription = ""

            func parser(_ parser: XMLParser, didStartElement elementName: String,
                        namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
                currentElement = elementName.lowercased()
                if currentElement == "item" {
                    inItem = true
                    currentTitle = ""
                    currentLink = ""
                    currentDescription = ""
                }
            }

            func parser(_ parser: XMLParser, foundCharacters string: String) {
                append(string)
            }

            func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
                if let text = String(data: CDATABlock, encoding: .utf8) {
                    append(text)
                }
            }

            private func append(_ string: String) {
                guard inItem else { return }
                switch currentElement {
                case "title": currentTitle += string
                case "link": currentLink += string
                case "description": currentDescription += string
                default: break
                }
            }

            func parser(_ parser: XMLParser, didEndElement elementName: String,
                        namespaceURI: String?, qualifiedName qName: String?) {
                if elementName.lowercased() == "item" {
                    inItem = false
                    items.append((currentTitle, currentLink, currentDescription))
                }
                currentElement = ""
            }
        }
        let delegate = RSSDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else { return [] }
        return delegate.items.prefix(limit).compactMap { item in
            let title = cleanSnippet(item.title, maxChars: 90)
            let url = item.link.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, isSafePublicURL(url) else { return nil }
            let rawDesc = cleanSnippet(item.description, maxChars: 340)
            let snippet = rawDesc.isEmpty ? title : rawDesc
            return AIWebSource(title: title, url: url, snippet: snippet, provider: provider)
        }
    }

    nonisolated static func parseBaiduBaikeResponse(_ data: Data) -> [AIWebSource] {
        struct Payload: Decodable {
            let title: String?
            let desc: String?
            let abstract: String?
            let url: String?
        }
        guard let decoded = try? JSONDecoder().decode(Payload.self, from: data),
              let title = decoded.title, !title.isEmpty,
              let url = decoded.url, isSafePublicURL(url) else { return [] }
        let body = cleanSnippet(decoded.abstract ?? decoded.desc ?? "", maxChars: 360)
        guard !body.isEmpty else { return [] }
        let secureURL = url.hasPrefix("http://baike.baidu.com")
            ? url.replacingOccurrences(of: "http://", with: "https://")
            : url
        return [AIWebSource(title: title, url: secureURL, snippet: body, provider: "百度百科")]
    }

    nonisolated static func parseGoogleCSEResponse(_ data: Data) -> [AIWebSource] {
        struct Payload: Decodable {
            struct Item: Decodable {
                let title: String?
                let link: String?
                let snippet: String?
            }
            let items: [Item]?
        }
        guard let decoded = try? JSONDecoder().decode(Payload.self, from: data) else { return [] }
        return (decoded.items ?? []).compactMap { item in
            guard let title = item.title, !title.isEmpty,
                  let url = item.link, isSafePublicURL(url) else { return nil }
            let snippet = cleanSnippet(item.snippet ?? "", maxChars: 360)
            guard !snippet.isEmpty else { return nil }
            return AIWebSource(title: title, url: url, snippet: snippet, provider: "Google")
        }
    }

    nonisolated static func parseWikipediaResponse(_ data: Data, lang: String) -> [AIWebSource] {
        struct Payload: Decodable {
            struct Query: Decodable {
                struct Page: Decodable {
                    let index: Int?
                    let title: String?
                    let extract: String?
                    let fullurl: String?
                }
                let pages: [String: Page]?
            }
            let query: Query?
        }
        guard let decoded = try? JSONDecoder().decode(Payload.self, from: data),
              let pages = decoded.query?.pages?.values else { return [] }
        let provider = lang == "zh" ? "维基百科" : "Wikipedia"
        return pages
            .sorted { ($0.index ?? 99) < ($1.index ?? 99) }
            .compactMap { page in
                guard let title = page.title, !title.isEmpty,
                      let url = page.fullurl, isSafePublicURL(url) else { return nil }
                let snippet = cleanSnippet(page.extract ?? "", maxChars: 360)
                guard !snippet.isEmpty else { return nil }
                return AIWebSource(title: title, url: url, snippet: snippet, provider: provider)
            }
    }

    nonisolated static func parseDuckDuckGoResponse(_ data: Data) -> [AIWebSource] {
        struct Topic: Decodable {
            let Text: String?
            let FirstURL: String?
            let Topics: [Topic]?
        }
        struct Payload: Decodable {
            let Heading: String?
            let AbstractText: String?
            let AbstractURL: String?
            let AbstractSource: String?
            let RelatedTopics: [Topic]?
        }
        guard let decoded = try? JSONDecoder().decode(Payload.self, from: data) else { return [] }
        var results: [AIWebSource] = []
        if let text = decoded.AbstractText, !text.isEmpty,
           let url = decoded.AbstractURL, isSafePublicURL(url) {
            let title = (decoded.Heading?.isEmpty == false ? decoded.Heading! : "Reference")
            let provider = (decoded.AbstractSource?.isEmpty == false ? decoded.AbstractSource! : "DuckDuckGo")
            results.append(AIWebSource(title: title, url: url, snippet: cleanSnippet(text, maxChars: 360), provider: provider))
        }
        func collect(_ topics: [Topic]?) {
            for item in topics ?? [] {
                if results.count >= 3 { return }
                if let text = item.Text, !text.isEmpty, let url = item.FirstURL, isSafePublicURL(url) {
                    let parts = text.components(separatedBy: " - ")
                    let title = parts.count > 1 ? parts[0] : String(text.prefix(48))
                    results.append(AIWebSource(title: cleanSnippet(title, maxChars: 80), url: url,
                                               snippet: cleanSnippet(text, maxChars: 280), provider: "DuckDuckGo"))
                } else if let nested = item.Topics {
                    collect(nested)
                }
            }
        }
        collect(decoded.RelatedTopics)
        return results
    }

    nonisolated static func parseOpenAlexResponse(_ data: Data) -> [AIWebSource] {
        struct Payload: Decodable {
            struct Work: Decodable {
                struct Location: Decodable {
                    let landing_page_url: String?
                }
                let display_name: String?
                let doi: String?
                let primary_location: Location?
                let publication_year: Int?
                let abstract_inverted_index: [String: [Int]]?
            }
            let results: [Work]?
        }
        guard let decoded = try? JSONDecoder().decode(Payload.self, from: data) else { return [] }
        return (decoded.results ?? []).compactMap { work in
            guard let title = work.display_name, !title.isEmpty else { return nil }
            let rawURL = work.primary_location?.landing_page_url ?? work.doi ?? ""
            guard isSafePublicURL(rawURL) else { return nil }
            let abstract = reconstructOpenAlexAbstract(work.abstract_inverted_index)
            let yearTag = work.publication_year.map { " (\($0))" } ?? ""
            let snippet = abstract.isEmpty ? "\(title)\(yearTag)" : cleanSnippet(abstract, maxChars: 340)
            return AIWebSource(title: "\(cleanSnippet(title, maxChars: 88))\(yearTag)", url: rawURL, snippet: snippet, provider: "OpenAlex")
        }
    }

    nonisolated static func parseTavilyResponse(_ data: Data) -> [AIWebSource] {
        struct Payload: Decodable {
            struct Item: Decodable {
                let title: String?
                let url: String?
                let content: String?
            }
            let results: [Item]?
        }
        guard let decoded = try? JSONDecoder().decode(Payload.self, from: data) else { return [] }
        return (decoded.results ?? []).compactMap { item in
            guard let title = item.title, !title.isEmpty,
                  let url = item.url, isSafePublicURL(url) else { return nil }
            let snippet = cleanSnippet(item.content ?? "", maxChars: 360)
            guard !snippet.isEmpty else { return nil }
            return AIWebSource(title: title, url: url, snippet: snippet, provider: "Tavily")
        }
    }

    nonisolated static func parseBraveResponse(_ data: Data) -> [AIWebSource] {
        struct Payload: Decodable {
            struct Web: Decodable {
                struct Item: Decodable {
                    let title: String?
                    let url: String?
                    let description: String?
                }
                let results: [Item]?
            }
            let web: Web?
        }
        guard let decoded = try? JSONDecoder().decode(Payload.self, from: data) else { return [] }
        return (decoded.web?.results ?? []).compactMap { item in
            guard let title = item.title, !title.isEmpty,
                  let url = item.url, isSafePublicURL(url) else { return nil }
            let snippet = cleanSnippet(item.description ?? "", maxChars: 360)
            guard !snippet.isEmpty else { return nil }
            return AIWebSource(title: title, url: url, snippet: snippet, provider: "Brave")
        }
    }

    nonisolated static func reconstructOpenAlexAbstract(_ index: [String: [Int]]?) -> String {
        guard let index, !index.isEmpty else { return "" }
        var positioned: [(Int, String)] = []
        for (word, positions) in index {
            for pos in positions where pos >= 0 && pos < 120 {
                positioned.append((pos, word))
            }
        }
        return positioned.sorted { $0.0 < $1.0 }.map(\.1).joined(separator: " ")
    }

    nonisolated static func deduplicateSources(_ sources: [AIWebSource], limit: Int) -> [AIWebSource] {
        var seen = Set<String>()
        var seenTitles = Set<String>()
        var unique: [AIWebSource] = []
        for item in sources {
            let trimmedSnippet = item.snippet.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmedSnippet.count >= 8, !isNoisyResult(item) else { continue }
            let key = item.url.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let titleKey = item.title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if seen.insert(key).inserted && seenTitles.insert(titleKey).inserted {
                unique.append(item)
                if unique.count >= limit { break }
            }
        }
        return unique
    }

    nonisolated static func deduplicateAndRank(
        _ sources: [AIWebSource],
        preferChinese: Bool,
        limit: Int,
        query: String = ""
    ) -> [AIWebSource] {
        let unique = deduplicateSources(sources, limit: sources.count)
        let tokens = AIWebSearchQueryBuilder.queryTokens(for: query)
        let scored = unique.map { source -> (source: AIWebSource, points: Int, matchCount: Int) in
            let matchCount = overlapCount(source: source, tokens: tokens)
            let pts = score(source, preferChinese: preferChinese, matchCount: matchCount)
            return (source, pts, matchCount)
        }
        let hasRelevantMatch = !tokens.isEmpty && scored.contains { $0.matchCount > 0 }
        let filtered = hasRelevantMatch ? scored.filter { $0.matchCount > 0 } : scored
        let sorted = filtered.sorted { $0.points > $1.points }
        return Array(sorted.prefix(limit).map(\.source))
    }

    private nonisolated static func overlapCount(source: AIWebSource, tokens: [String]) -> Int {
        guard !tokens.isEmpty else { return 0 }
        let haystack = (source.title + " " + source.snippet).lowercased()
        var matches = 0
        for token in tokens where haystack.contains(token) {
            matches += 1
        }
        return matches
    }

    private nonisolated static func isNoisyResult(_ source: AIWebSource) -> Bool {
        let lowerTitle = source.title.lowercased()
        let lowerSnippet = source.snippet.lowercased()
        let lowerURL = source.url.lowercased()
        let spamSignals = ["sign in", "log in", "enable javascript", "403 forbidden", "404 not found", "access denied", "captcha", "请开启javascript", "登录后查看"]
        if spamSignals.contains(where: { lowerSnippet.contains($0) || lowerTitle.contains($0) }) {
            return true
        }
        if lowerURL.contains("/login") || lowerURL.contains("/signup") || lowerURL.contains("/tag/") {
            return true
        }
        return false
    }

    private nonisolated static func score(_ source: AIWebSource, preferChinese: Bool, matchCount: Int = 0) -> Int {
        var points = min(140, source.snippet.count / 2)
        points += matchCount * 220

        let lowerURL = source.url.lowercased()
        let trustedHosts = [
            "wikipedia.org", "baike.baidu.com", "britannica.com", "arxiv.org",
            "openalex.org", "doi.org", "scholar.google", ".edu", ".gov",
            "developer.apple.com", "docs.python.org", "ibo.org", "nature.com", "science.org"
        ]
        if trustedHosts.contains(where: { lowerURL.contains($0) }) {
            points += 110
        }

        if preferChinese {
            switch source.provider {
            case "Tavily", "Brave", "Google": points += 150
            case "百度百科", "维基百科": points += 140
            case "必应": points += 120
            default:
                if AIWebSearchQueryBuilder.containsCJK(source.title) { points += 80 }
            }
        } else {
            switch source.provider {
            case "Tavily", "Brave", "Google": points += 150
            case "Wikipedia", "OpenAlex": points += 130
            case "Bing": points += 115
            default: break
            }
        }
        return points
    }

    private nonisolated static func isSafePublicURL(_ raw: String) -> Bool {
        guard let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(), (scheme == "https" || scheme == "http"),
              let host = url.host, !host.isEmpty else { return false }
        return true
    }

    nonisolated static func cleanSnippet(_ raw: String, maxChars: Int) -> String {
        var text = raw.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"[\r\n\t]+"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count > maxChars {
            text = String(text.prefix(maxChars)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
        }
        return text
    }
}

#if os(macOS) || os(iOS)
nonisolated struct AIResearchRequest: Equatable, Sendable {
    let title: String
    let subject: String
    let type: String
    var taskContext: String = ""
}

@MainActor
enum PlanoraAIResearchRoute {
    private static var pendingRequest: AIResearchRequest?
    static let notification = Notification.Name("planora.open-ai-research")

    static func request(title: String, subject: String, type: String = "", notificationCenter: NotificationCenter = .default) {
        pendingRequest = AIResearchRequest(title: title, subject: subject, type: type)
        notificationCenter.post(name: notification, object: nil)
    }

    static func takePending() -> AIResearchRequest? {
        defer { pendingRequest = nil }
        return pendingRequest
    }
}

typealias MacAIResearchRequest = AIResearchRequest
typealias MacAIResearchRoute = PlanoraAIResearchRoute
#endif

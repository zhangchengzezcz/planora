import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

nonisolated enum AITableAlignment: Equatable {
    case leading, center, trailing
}

nonisolated struct AIReplyTable: Equatable {
    let headers: [String]
    let alignments: [AITableAlignment]
    let rows: [[String]]

    private static func escapeCell(_ raw: String) -> String {
        raw.replacingOccurrences(of: "|", with: "\\|")
            .replacingOccurrences(of: "\r\n", with: "<br>")
            .replacingOccurrences(of: "\n", with: "<br>")
    }

    var markdown: String {
        let headerLine = "| " + headers.map(Self.escapeCell).joined(separator: " | ") + " |"
        let sepLine = "| " + alignments.map { align in
            switch align {
            case .leading: ":---"
            case .center: ":---:"
            case .trailing: "---:"
            }
        }.joined(separator: " | ") + " |"
        let bodyLines = rows.map { row in
            "| " + row.map(Self.escapeCell).joined(separator: " | ") + " |"
        }
        return ([headerLine, sepLine] + bodyLines).joined(separator: "\n")
    }
}

nonisolated enum AIReplyBlock: Equatable {
    case prose(String)
    case heading(level: Int, text: String)
    case bulletList([String])
    case numberedList([(index: String, text: String)])
    case blockquote(String)
    case table(AIReplyTable)
    case mathBlock(String)
    case divider
    case code(language: String, text: String)

    static func == (lhs: AIReplyBlock, rhs: AIReplyBlock) -> Bool {
        switch (lhs, rhs) {
        case (.prose(let a), .prose(let b)): return a == b
        case (.heading(let l1, let t1), .heading(let l2, let t2)): return l1 == l2 && t1 == t2
        case (.bulletList(let a), .bulletList(let b)): return a == b
        case (.numberedList(let a), .numberedList(let b)):
            return a.count == b.count && zip(a, b).allSatisfy { $0.index == $1.index && $0.text == $1.text }
        case (.blockquote(let a), .blockquote(let b)): return a == b
        case (.table(let a), .table(let b)): return a == b
        case (.mathBlock(let a), .mathBlock(let b)): return a == b
        case (.divider, .divider): return true
        case (.code(let l1, let t1), .code(let l2, let t2)): return l1 == l2 && t1 == t2
        default: return false
        }
    }

    static func stripHiddenThinkingTags(_ raw: String) -> String {
        var text = raw
        for tag in ["think", "thought"] {
            let pattern = "<\(tag)\\b[^>]*>[\\s\\S]*?</\(tag)>"
            text = text.replacingOccurrences(
                of: pattern,
                with: "",
                options: [.regularExpression, .caseInsensitive]
            )
            if let openRange = text.range(of: "<\(tag)", options: [.caseInsensitive]) {
                let tail = String(text[openRange.lowerBound...])
                if !tail.contains("</\(tag)>") {
                    text = String(text[..<openRange.lowerBound])
                }
            }
        }
        return text
    }

    static func parse(_ rawText: String) -> [AIReplyBlock] {
        let text = stripHiddenThinkingTags(rawText)
        var blocks: [AIReplyBlock] = []
        var proseLines: [String] = []
        var quoteLines: [String] = []
        var bulletItems: [String] = []
        var numberedItems: [(index: String, text: String)] = []

        var codeLanguage = ""
        var codeLines: [String] = []
        var codeFenceChar: Character = "`"
        var codeFenceLength = 3
        var inCode = false
        var mathLines: [String] = []
        var mathCloser = ""
        var inMath = false

        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        func flushProse() {
            let joined = proseLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { blocks.append(.prose(joined)) }
            proseLines.removeAll()
        }

        func flushQuote() {
            let joined = quoteLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { blocks.append(.blockquote(joined)) }
            quoteLines.removeAll()
        }

        func flushBullets() {
            if !bulletItems.isEmpty { blocks.append(.bulletList(bulletItems)) }
            bulletItems.removeAll()
        }

        func flushNumbered() {
            if !numberedItems.isEmpty { blocks.append(.numberedList(numberedItems)) }
            numberedItems.removeAll()
        }

        func flushNonCode() {
            flushProse()
            flushQuote()
            flushBullets()
            flushNumbered()
        }

        func parseOpeningFence(_ trimmed: String) -> (char: Character, length: Int, info: String)? {
            guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
            let count = trimmed.prefix(while: { $0 == first }).count
            guard count >= 3 else { return nil }
            let rest = String(trimmed.dropFirst(count))
            if first == "`", rest.contains(String(repeating: "`", count: count)) {
                return nil // handled as single-line inline/fence block
            }
            return (first, count, rest.trimmingCharacters(in: .whitespaces))
        }

        func parseSingleLineFence(_ trimmed: String) -> (language: String, code: String)? {
            guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
            let count = trimmed.prefix(while: { $0 == first }).count
            guard count >= 3 else { return nil }
            let fence = String(repeating: String(first), count: count)
            let afterOpen = String(trimmed.dropFirst(count))
            guard afterOpen.hasSuffix(fence) else { return nil }
            let inner = String(afterOpen.dropLast(count)).trimmingCharacters(in: .whitespaces)
            guard !inner.isEmpty else { return nil }
            if let space = inner.firstIndex(where: { $0 == " " || $0 == "\t" }) {
                let maybeLang = String(inner[..<space])
                let maybeCode = String(inner[space...]).trimmingCharacters(in: .whitespaces)
                if maybeLang.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }) && !maybeCode.isEmpty {
                    return (maybeLang, maybeCode)
                }
            }
            return ("", inner)
        }

        var idx = 0
        while idx < lines.count {
            let line = lines[idx]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if inCode {
                let closePrefix = trimmed.prefix(while: { $0 == codeFenceChar })
                if closePrefix.count >= codeFenceLength && trimmed.dropFirst(closePrefix.count).trimmingCharacters(in: .whitespaces).isEmpty {
                    blocks.append(.code(language: codeLanguage, text: codeLines.joined(separator: "\n")))
                    codeLanguage = ""
                    codeLines.removeAll()
                    inCode = false
                } else {
                    codeLines.append(line)
                }
                idx += 1
                continue
            }

            if inMath {
                if let closeRange = line.range(of: mathCloser) {
                    let before = String(line[..<closeRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                    if !before.isEmpty { mathLines.append(before) }
                    let formula = mathLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !formula.isEmpty { blocks.append(.mathBlock(formula)) }
                    mathLines.removeAll()
                    mathCloser = ""
                    inMath = false
                    let trailing = String(line[closeRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                    if !trailing.isEmpty { proseLines.append(trailing) }
                } else {
                    mathLines.append(line)
                }
                idx += 1
                continue
            }

            if let single = parseSingleLineFence(trimmed) {
                flushNonCode()
                blocks.append(.code(language: single.language, text: single.code))
                idx += 1
                continue
            }

            if let opener = parseOpeningFence(trimmed) {
                flushNonCode()
                codeFenceChar = opener.char
                codeFenceLength = opener.length
                codeLanguage = opener.info
                inCode = true
                idx += 1
                continue
            }

            if trimmed.hasPrefix("$$") || trimmed.hasPrefix("\\[") {
                flushNonCode()
                let isBracket = trimmed.hasPrefix("\\[")
                let closer = isBracket ? "\\]" : "$$"
                let after = String(trimmed.dropFirst(2))
                if let closeRange = after.range(of: closer) {
                    let single = String(after[..<closeRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                    if !single.isEmpty { blocks.append(.mathBlock(single)) }
                    let trailing = String(after[closeRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                    if !trailing.isEmpty { proseLines.append(trailing) }
                } else {
                    let first = after.trimmingCharacters(in: .whitespaces)
                    if !first.isEmpty { mathLines.append(first) }
                    mathCloser = closer
                    inMath = true
                }
                idx += 1
                continue
            }

            // Markdown table detection: header line with `|` followed by alignment separator line.
            if trimmed.contains("|"), idx + 1 < lines.count,
               let parsedAlignments = parseTableSeparator(lines[idx + 1]) {
                let rawHeaders = splitTableRow(line)
                if !rawHeaders.isEmpty && abs(parsedAlignments.count - rawHeaders.count) <= 1 {
                    let alignments: [AITableAlignment]
                    if parsedAlignments.count == rawHeaders.count {
                        alignments = parsedAlignments
                    } else if parsedAlignments.count > rawHeaders.count {
                        alignments = Array(parsedAlignments.prefix(rawHeaders.count))
                    } else {
                        alignments = parsedAlignments + Array(
                            repeating: .leading,
                            count: rawHeaders.count - parsedAlignments.count
                        )
                    }
                    flushNonCode()
                    var rows: [[String]] = []
                    idx += 2
                    while idx < lines.count {
                        let rowLine = lines[idx]
                        let rowTrimmed = rowLine.trimmingCharacters(in: .whitespaces)
                        guard !rowTrimmed.isEmpty, rowTrimmed.contains("|") else { break }
                        var cells = splitTableRow(rowLine)
                        if cells.count < rawHeaders.count {
                            cells.append(contentsOf: Array(repeating: "", count: rawHeaders.count - cells.count))
                        } else if cells.count > rawHeaders.count {
                            cells = Array(cells.prefix(rawHeaders.count))
                        }
                        rows.append(cells)
                        idx += 1
                    }
                    blocks.append(.table(AIReplyTable(headers: rawHeaders, alignments: alignments, rows: rows)))
                    continue
                }
            }

            if isHorizontalRule(trimmed) {
                flushNonCode()
                blocks.append(.divider)
                idx += 1
                continue
            }

            if let heading = parseHeading(trimmed) {
                flushNonCode()
                blocks.append(.heading(level: heading.level, text: heading.text))
                idx += 1
                continue
            }

            if trimmed.hasPrefix(">") {
                flushProse()
                flushBullets()
                flushNumbered()
                let after = trimmed.dropFirst().trimmingCharacters(in: .whitespaces)
                quoteLines.append(after)
                idx += 1
                continue
            }

            if let bullet = parseBullet(trimmed) {
                flushProse()
                flushQuote()
                flushNumbered()
                bulletItems.append(bullet)
                idx += 1
                continue
            }

            if let numbered = parseNumbered(trimmed) {
                flushProse()
                flushQuote()
                flushBullets()
                numberedItems.append(numbered)
                idx += 1
                continue
            }

            if trimmed.isEmpty {
                flushNonCode()
                idx += 1
                continue
            }

            flushQuote()
            flushBullets()
            flushNumbered()
            proseLines.append(line)
            idx += 1
        }

        if inCode {
            blocks.append(.code(language: codeLanguage, text: codeLines.joined(separator: "\n")))
        } else if inMath {
            let formula = mathLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !formula.isEmpty { blocks.append(.mathBlock(formula)) }
        } else {
            flushNonCode()
        }
        return blocks
    }

    static func inlineMarkdown(_ text: String) -> AttributedString {
        let protected = protectInlineMath(text)
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        if var parsed = try? AttributedString(markdown: protected.text, options: options) {
            for (token, math) in protected.replacements {
                while let range = parsed.range(of: token) {
                    var replacement = AttributedString(math)
                    replacement.font = .system(.body, design: .monospaced)
                    parsed.replaceSubrange(range, with: replacement)
                }
            }
            return parsed
        }
        return AttributedString(text)
    }

    private static func protectInlineMath(_ input: String) -> (text: String, replacements: [(String, String)]) {
        var out = ""
        var replacements: [(String, String)] = []
        var i = input.startIndex
        var tokenIndex = 0

        func makeToken(_ rawMath: String) -> String {
            let token = "ZZMATHTOKEN\(tokenIndex)ZZ"
            tokenIndex += 1
            replacements.append((token, rawMath))
            return token
        }

        while i < input.endIndex {
            let ch = input[i]
            // Inline code passes through verbatim
            if ch == "`" {
                let endTicks = input[i...].firstIndex(where: { $0 != "`" }) ?? input.endIndex
                let ticks = String(input[i..<endTicks])
                out.append(ticks)
                i = endTicks
                if let close = input[i...].range(of: ticks) {
                    out.append(contentsOf: input[i..<close.upperBound])
                    i = close.upperBound
                }
                continue
            }
            // Protect \( ... \)
            if ch == "\\", input.index(after: i) < input.endIndex, input[input.index(after: i)] == "(" {
                let searchStart = input.index(i, offsetBy: 2)
                if let close = input[searchStart...].range(of: "\\)") {
                    let mathBody = String(input[searchStart..<close.lowerBound]).trimmingCharacters(in: .whitespaces)
                    if !mathBody.isEmpty {
                        out.append(makeToken(mathBody))
                        i = close.upperBound
                        continue
                    }
                }
            }
            // Protect $ ... $ (but not $$ or currency like "$100")
            if ch == "$" {
                let next = input.index(after: i)
                let prevIsEscape = i > input.startIndex && input[input.index(before: i)] == "\\"
                let nextIsDollar = next < input.endIndex && input[next] == "$"
                if !prevIsEscape && !nextIsDollar && next < input.endIndex && !input[next].isWhitespace {
                    var scan = next
                    var foundClose: String.Index?
                    while scan < input.endIndex {
                        if input[scan] == "\\", input.index(after: scan) < input.endIndex {
                            scan = input.index(scan, offsetBy: 2)
                            continue
                        }
                        if input[scan] == "\n" { break }
                        if input[scan] == "$" {
                            let beforeDollar = input[input.index(before: scan)]
                            let afterDollar = input.index(after: scan)
                            let afterIsDigit = afterDollar < input.endIndex && input[afterDollar].isNumber
                            if !beforeDollar.isWhitespace && !afterIsDigit {
                                foundClose = scan
                            }
                            break
                        }
                        scan = input.index(after: scan)
                    }
                    if let closeIdx = foundClose {
                        let mathBody = String(input[next..<closeIdx])
                        let looksCurrency = mathBody.allSatisfy { $0.isNumber || $0 == "," || $0 == "." }
                        if !mathBody.isEmpty && !looksCurrency {
                            out.append(makeToken(mathBody))
                            i = input.index(after: closeIdx)
                            continue
                        }
                    }
                }
            }
            out.append(ch)
            i = input.index(after: i)
        }
        return (out, replacements)
    }

    static func prettyJSON(_ raw: String) -> String? {
        guard let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let formatted = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
              let string = String(data: formatted, encoding: .utf8) else { return nil }
        return string
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var working = line.trimmingCharacters(in: .whitespaces)
        if working.hasPrefix("|") { working.removeFirst() }
        if working.hasSuffix("|") {
            var slashCount = 0
            var probe = working.index(before: working.endIndex)
            while probe > working.startIndex {
                let prev = working.index(before: probe)
                if working[prev] == "\\" {
                    slashCount += 1
                    probe = prev
                } else {
                    break
                }
            }
            if slashCount.isMultiple(of: 2) {
                working.removeLast()
            }
        }
        var cells: [String] = []
        var current = ""
        var codeFenceTicks = 0
        var i = working.startIndex
        while i < working.endIndex {
            let ch = working[i]
            if ch == "`" {
                let endTicks = working[i...].firstIndex(where: { $0 != "`" }) ?? working.endIndex
                let count = working.distance(from: i, to: endTicks)
                if codeFenceTicks == 0 {
                    codeFenceTicks = count
                } else if count == codeFenceTicks {
                    codeFenceTicks = 0
                }
                current.append(contentsOf: working[i..<endTicks])
                i = endTicks
                continue
            }
            if codeFenceTicks == 0, ch == "\\", working.index(after: i) < working.endIndex {
                let nextIdx = working.index(after: i)
                let nextChar = working[nextIdx]
                if nextChar == "|" || nextChar == "\\" {
                    current.append(nextChar)
                    i = working.index(after: nextIdx)
                    continue
                }
            }
            if codeFenceTicks == 0, ch == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
                i = working.index(after: i)
                continue
            }
            current.append(ch)
            i = working.index(after: i)
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells.map { normalizeTableCell($0) }
    }

    private static func normalizeTableCell(_ cell: String) -> String {
        cell.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseTableSeparator(_ line: String) -> [AITableAlignment]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|"), trimmed.contains("-") else { return nil }
        let parts = splitTableRow(trimmed)
        guard !parts.isEmpty else { return nil }
        var alignments: [AITableAlignment] = []
        for part in parts {
            let token = part.trimmingCharacters(in: .whitespaces)
            guard !token.isEmpty else { return nil }
            let leftColon = token.hasPrefix(":")
            let rightColon = token.hasSuffix(":")
            let core = token.drop { $0 == ":" }.reversed().drop { $0 == ":" }
            guard core.count >= 1, core.allSatisfy({ $0 == "-" }) else { return nil }
            if leftColon && rightColon {
                alignments.append(.center)
            } else if rightColon {
                alignments.append(.trailing)
            } else {
                alignments.append(.leading)
            }
        }
        return alignments
    }

    private static func isHorizontalRule(_ trimmed: String) -> Bool {
        guard trimmed.count >= 3 else { return false }
        let compact = trimmed.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3, let first = compact.first, first == "-" || first == "*" || first == "_" else {
            return false
        }
        return compact.allSatisfy { $0 == first }
    }

    private static func parseHeading(_ line: String) -> (level: Int, text: String)? {
        let hashes = line.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(hashes), line.dropFirst(hashes).first == " " else { return nil }
        let content = String(line.dropFirst(hashes + 1)).trimmingCharacters(in: .whitespaces)
        return content.isEmpty ? nil : (hashes, content)
    }

    private static func parseBullet(_ trimmed: String) -> String? {
        for prefix in ["- ", "* ", "+ ", "• "] {
            if trimmed.hasPrefix(prefix) {
                let item = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                return item.isEmpty ? nil : item
            }
        }
        return nil
    }

    private static func parseNumbered(_ trimmed: String) -> (index: String, text: String)? {
        var digits = ""
        for ch in trimmed {
            if ch.isNumber {
                digits.append(ch)
            } else if (ch == "." || ch == ")"), !digits.isEmpty {
                let rest = trimmed.dropFirst(digits.count + 1)
                guard rest.first == " " else { return nil }
                let content = String(rest.dropFirst()).trimmingCharacters(in: .whitespaces)
                return content.isEmpty ? nil : ("\(digits).", content)
            } else {
                return nil
            }
        }
        return nil
    }
}

struct AIReplyContent: View {
    let message: AIChatMessage
    @State private var isReasoningExpanded = false
    private let t = AILocalized.text

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if message.role == .assistant,
               let reasoning = message.reasoning?.trimmingCharacters(in: .whitespacesAndNewlines),
               !reasoning.isEmpty {
                reasoningDisclosure(reasoning)
            }

            if message.role == .user {
                Text(message.text)
            } else {
                let blocks = AIReplyBlock.parse(message.text)
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    blockView(block)
                }
            }
        }
    }

    @ViewBuilder
    private func blockView(_ block: AIReplyBlock) -> some View {
        switch block {
        case .prose(let text):
            Text(AIReplyBlock.inlineMarkdown(text))
                .lineSpacing(3)
        case .heading(let level, let text):
            Text(AIReplyBlock.inlineMarkdown(text))
                .font(headingFont(level))
                .padding(.top, level <= 2 ? 4 : 2)
        case .bulletList(let items):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•")
                            .fontWeight(.semibold)
                            .foregroundStyle(.secondary)
                        Text(AIReplyBlock.inlineMarkdown(item))
                            .lineSpacing(2)
                    }
                }
            }
        case .numberedList(let items):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.index)
                            .font(.callout.monospacedDigit().weight(.medium))
                            .foregroundStyle(.secondary)
                        Text(AIReplyBlock.inlineMarkdown(item.text))
                            .lineSpacing(2)
                    }
                }
            }
        case .blockquote(let text):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Color.accentColor.opacity(0.75))
                    .frame(width: 3)
                Text(AIReplyBlock.inlineMarkdown(text))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        case .table(let table):
            tableBlock(table)
        case .mathBlock(let formula):
            mathCard(formula)
        case .divider:
            Divider().opacity(0.35)
                .padding(.vertical, 2)
        case .code(let language, let text):
            codeBlock(language: language, text: text)
        }
    }

    private func reasoningDisclosure(_ reasoning: String) -> some View {
        DisclosureGroup(isExpanded: $isReasoningExpanded) {
            Text(reasoning)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineSpacing(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "brain.head.profile")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                Text(t("Thought Process", "深度思考过程"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                .allowsHitTesting(false)
        )
    }

    private func tableBlock(_ table: AIReplyTable) -> some View {
        let widths = columnWidths(for: table)
        let totalWidth = widths.reduce(0, +)

        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(t("Table", "表格"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                copyButton(table.markdown)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.06))

            Rectangle()
                .fill(Color.primary.opacity(0.12))
                .frame(height: 1)

            ScrollView(.horizontal, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(Array(table.headers.enumerated()), id: \.offset) { col, header in
                            let align = col < table.alignments.count ? table.alignments[col] : .leading
                            Text(AIReplyBlock.inlineMarkdown(header))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(swiftUIAlignment(align))
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: frameAlignment(align))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .frame(width: widths[col], alignment: frameAlignment(align))
                                .overlay(alignment: .trailing) {
                                    if col < table.headers.count - 1 {
                                        Rectangle()
                                            .fill(Color.primary.opacity(0.10))
                                            .frame(width: 1)
                                    }
                                }
                        }
                    }
                    .frame(width: totalWidth, alignment: .leading)
                    .background(Color.primary.opacity(0.08))

                    ForEach(Array(table.rows.enumerated()), id: \.offset) { rowIndex, row in
                        Rectangle()
                            .fill(Color.primary.opacity(0.12))
                            .frame(width: totalWidth, height: 1)
                        HStack(alignment: .top, spacing: 0) {
                            ForEach(0..<widths.count, id: \.self) { col in
                                let align = col < table.alignments.count ? table.alignments[col] : .leading
                                let cell = col < row.count ? row[col] : ""
                                Text(AIReplyBlock.inlineMarkdown(cell))
                                    .font(.caption)
                                    .foregroundStyle(.primary.opacity(0.92))
                                    .multilineTextAlignment(swiftUIAlignment(align))
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: frameAlignment(align))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .frame(width: widths[col], alignment: frameAlignment(align))
                                    .overlay(alignment: .trailing) {
                                        if col < widths.count - 1 {
                                            Rectangle()
                                                .fill(Color.primary.opacity(0.08))
                                                .frame(width: 1)
                                        }
                                    }
                            }
                        }
                        .frame(width: totalWidth, alignment: .leading)
                        .background(rowIndex.isMultiple(of: 2) ? Color.clear : Color.primary.opacity(0.03))
                    }
                }
                .frame(width: totalWidth, alignment: .leading)
            }
        }
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                .allowsHitTesting(false)
        )
    }

    private func columnWidths(for table: AIReplyTable) -> [CGFloat] {
        func visualUnits(_ text: String) -> CGFloat {
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            var best: CGFloat = 0
            for line in lines {
                var units: CGFloat = 0
                for scalar in line.unicodeScalars {
                    let v = scalar.value
                    let wide = (0x4E00...0x9FFF).contains(v)
                        || (0x3400...0x4DBF).contains(v)
                        || (0x3000...0x30FF).contains(v)
                        || (0xFF00...0xFFEF).contains(v)
                    units += wide ? 2.0 : 1.0
                }
                best = max(best, units)
            }
            return best
        }

        return table.headers.indices.map { col in
            var maxUnits = visualUnits(table.headers[col])
            for row in table.rows where col < row.count {
                maxUnits = max(maxUnits, visualUnits(row[col]))
            }
            let raw = maxUnits * 7.2 + 28
            return min(240, max(88, raw))
        }
    }

    private func mathCard(_ formula: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(t("Formula", "公式"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                copyButton(formula)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Text(formula)
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(.primary)
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                .allowsHitTesting(false)
        )
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: .title3.weight(.semibold)
        case 2: .headline
        default: .subheadline.weight(.semibold)
        }
    }

    private func swiftUIAlignment(_ align: AITableAlignment) -> TextAlignment {
        switch align {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    private func frameAlignment(_ align: AITableAlignment) -> Alignment {
        switch align {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    private func codeBlock(language: String, text: String) -> some View {
        let displayed = language.lowercased() == "json" ? (AIReplyBlock.prettyJSON(text) ?? text) : text
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(language.isEmpty ? "text" : language.uppercased())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                copyButton(displayed)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Text(displayed)
                    .font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(10)
        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func copyButton(_ value: String) -> some View {
        CopyBlockButton(value: value)
    }
}

private struct CopyBlockButton: View {
    let value: String
    @State private var copied = false
    private let t = AILocalized.text

    var body: some View {
        Button {
            #if os(macOS)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
            #elseif os(iOS)
            UIPasteboard.general.string = value
            #endif
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                copied = false
            }
        } label: {
            Label(
                copied ? t("Copied", "已复制") : t("Copy", "复制"),
                systemImage: copied ? "checkmark" : "doc.on.doc"
            )
            .font(.caption2)
        }
        .buttonStyle(.borderless)
    }
}

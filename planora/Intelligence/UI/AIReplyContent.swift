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

    var markdown: String {
        let headerLine = "| " + headers.joined(separator: " | ") + " |"
        let sepLine = "| " + alignments.map { align in
            switch align {
            case .leading: ":---"
            case .center: ":---:"
            case .trailing: "---:"
            }
        }.joined(separator: " | ") + " |"
        let bodyLines = rows.map { row in
            "| " + row.joined(separator: " | ") + " |"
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

    static func parse(_ text: String) -> [AIReplyBlock] {
        var blocks: [AIReplyBlock] = []
        var proseLines: [String] = []
        var quoteLines: [String] = []
        var bulletItems: [String] = []
        var numberedItems: [(index: String, text: String)] = []

        var codeLanguage = ""
        var codeLines: [String] = []
        var inCode = false
        var mathLines: [String] = []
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

        var idx = 0
        while idx < lines.count {
            let line = lines[idx]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if inCode {
                if trimmed.hasPrefix("```") {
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
                if trimmed == "$$" || trimmed.hasSuffix("$$") {
                    let tail = trimmed == "$$" ? "" : String(trimmed.dropLast(2)).trimmingCharacters(in: .whitespaces)
                    if !tail.isEmpty { mathLines.append(tail) }
                    let formula = mathLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !formula.isEmpty { blocks.append(.mathBlock(formula)) }
                    mathLines.removeAll()
                    inMath = false
                } else {
                    mathLines.append(line)
                }
                idx += 1
                continue
            }

            if trimmed.hasPrefix("```") {
                flushNonCode()
                codeLanguage = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                inCode = true
                idx += 1
                continue
            }

            if trimmed.hasPrefix("$$") {
                flushNonCode()
                let after = String(trimmed.dropFirst(2))
                if after.hasSuffix("$$"), after.count >= 2 {
                    let single = String(after.dropLast(2)).trimmingCharacters(in: .whitespaces)
                    if !single.isEmpty { blocks.append(.mathBlock(single)) }
                } else {
                    let first = after.trimmingCharacters(in: .whitespaces)
                    if !first.isEmpty { mathLines.append(first) }
                    inMath = true
                }
                idx += 1
                continue
            }

            // Markdown table detection: header line with `|` followed by alignment separator line.
            if trimmed.contains("|"), idx + 1 < lines.count,
               let alignments = parseTableSeparator(lines[idx + 1]) {
                let rawHeaders = splitTableRow(line)
                if !rawHeaders.isEmpty && rawHeaders.count == alignments.count {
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
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        if let parsed = try? AttributedString(markdown: text, options: options) {
            return parsed
        }
        return AttributedString(text)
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
        if working.hasSuffix("|") && !working.hasSuffix("\\|") { working.removeLast() }
        var cells: [String] = []
        var current = ""
        var escaped = false
        for ch in working {
            if escaped {
                current.append(ch)
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else if ch == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(ch)
            }
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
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
    @State private var copied = false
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
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(t("Table", "表格"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                copyButton(table.markdown)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.05))

            Divider().opacity(0.25)

            ScrollView(.horizontal, showsIndicators: true) {
                Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        ForEach(Array(table.headers.enumerated()), id: \.offset) { col, header in
                            Text(AIReplyBlock.inlineMarkdown(header))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(swiftUIAlignment(table.alignments[col]))
                                .frame(minWidth: 72, maxWidth: 260, alignment: frameAlignment(table.alignments[col]))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                        }
                    }
                    .background(Color.primary.opacity(0.06))

                    ForEach(Array(table.rows.enumerated()), id: \.offset) { rowIndex, row in
                        Divider().opacity(0.18)
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { col, cell in
                                let align = col < table.alignments.count ? table.alignments[col] : .leading
                                Text(AIReplyBlock.inlineMarkdown(cell))
                                    .font(.caption)
                                    .foregroundStyle(.primary.opacity(0.92))
                                    .multilineTextAlignment(swiftUIAlignment(align))
                                    .frame(minWidth: 72, maxWidth: 260, alignment: frameAlignment(align))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                            }
                        }
                        .background(rowIndex.isMultiple(of: 2) ? Color.clear : Color.primary.opacity(0.028))
                    }
                }
            }
        }
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                .allowsHitTesting(false)
        )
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

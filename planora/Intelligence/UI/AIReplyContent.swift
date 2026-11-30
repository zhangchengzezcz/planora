import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

nonisolated enum AIReplyBlock: Equatable {
    case prose(String)
    case heading(Int, String)
    case code(language: String, text: String)

    static func parse(_ reply: String) -> [Self] {
        if jsonValue(reply) != nil { return [.code(language: "json", text: reply)] }

        var blocks: [Self] = []
        var paragraph: [String] = []
        var code: [String] = []
        var activeFence: (marker: Character, count: Int, language: String)?

        func flushProse() {
            guard !paragraph.isEmpty else { return }
            blocks.append(.prose(paragraph.joined(separator: "\n")))
            paragraph.removeAll(keepingCapacity: true)
        }

        let lines = reply.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let fence = activeFence {
                let markers = trimmed.prefix { $0 == fence.marker }
                if markers.count >= fence.count && trimmed.dropFirst(markers.count).isEmpty {
                    blocks.append(.code(language: fence.language, text: code.joined(separator: "\n")))
                    activeFence = nil
                    code.removeAll(keepingCapacity: true)
                } else {
                    code.append(line)
                }
            } else if let first = trimmed.first, first == "`" || first == "~",
                      case let length = trimmed.prefix(while: { $0 == first }).count, length >= 3,
                      !trimmed.dropFirst(length).contains(first) {
                flushProse()
                let hint = trimmed.dropFirst(length).split(whereSeparator: \.isWhitespace).first ?? ""
                activeFence = (first, length, String(hint.prefix(24)))
            } else if let heading = heading(in: line) {
                flushProse()
                blocks.append(heading)
            } else if trimmed.isEmpty {
                flushProse()
            } else {
                paragraph.append(line)
            }
        }
        flushProse()
        if let fence = activeFence {
            blocks.append(.code(language: fence.language, text: code.joined(separator: "\n")))
        }
        return blocks
    }

    private static func heading(in line: String) -> Self? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let hashes = trimmed.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes) else { return nil }
        let content = trimmed.dropFirst(hashes)
        // Providers sometimes omit the space before a CJK or English heading.
        guard content.first != nil, hashes >= 2 || content.first?.isWhitespace == true else { return nil }
        let title = content.trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? nil : .heading(hashes, title)
    }

    private static func jsonValue(_ string: String) -> Any? {
        let input = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = input.first, first == "{" || first == "[" else { return nil }
        return try? JSONSerialization.jsonObject(with: Data(input.utf8))
    }

    static func prettyJSON(_ string: String) -> String? {
        guard let value = jsonValue(string),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}

struct AIReplyContent: View {
    let message: AIChatMessage

    var body: some View {
        if message.role == .user {
            Text(verbatim: message.text)
        } else {
            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(AIReplyBlock.parse(message.text).enumerated()), id: \.offset) { _, block in
                    switch block {
                    case .prose(let text):
                        inline(text).lineSpacing(3)
                    case .heading(let depth, let title):
                        inline(title)
                            .font(depth <= 2 ? .title3.weight(.semibold) : .headline)
                            .accessibilityAddTraits(.isHeader)
                    case .code(let language, let text):
                        codeBlock(language: language, text: text)
                    }
                }
            }
        }
    }

    private func inline(_ text: String) -> Text {
        guard var parsed = try? AttributedString(
            markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) else { return Text(verbatim: text) }
        let unsafeLinks = parsed.runs.compactMap { run -> Range<AttributedString.Index>? in
            guard let link = run.link, !["http", "https"].contains(link.scheme?.lowercased() ?? "") else { return nil }
            return run.range
        }
        for range in unsafeLinks { parsed[range].link = nil }
        return Text(parsed)
    }

    private func codeBlock(language: String, text: String) -> some View {
        let displayed = language.lowercased() == "json" ? (AIReplyBlock.prettyJSON(text) ?? text) : text
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(verbatim: language.isEmpty ? AILocalized.text("Code", "代码") : language)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Button {
                    #if os(macOS)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    #elseif os(iOS)
                    UIPasteboard.general.string = text
                    #endif
                } label: {
                    Image(systemName: "document.on.document")
                        .frame(minWidth: 32, minHeight: 32)
                }
                .buttonStyle(.plain)
                .help(AILocalized.text("Copy Code", "复制代码"))
                .accessibilityLabel(AILocalized.text("Copy Code", "复制代码"))
            }
            .padding(.horizontal, 10)
            Divider()
            ScrollView(.horizontal) {
                Text(verbatim: displayed)
                    .font(.system(.callout, design: .monospaced))
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(10)
            }
        }
        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }
}

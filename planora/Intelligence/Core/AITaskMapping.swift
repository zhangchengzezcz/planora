import Foundation

nonisolated enum AISubjectMapping {
    private static let aliases: [([String], [String])] = [
        (["mathematics", "math", "maths", "数学", "數學"], ["aa", "ai", "aahl", "aasl", "aihl", "aisl", "hl", "sl"]),
        (["physics", "物理"], ["hl", "sl"]),
        (["chemistry", "化学", "化學"], ["hl", "sl"]),
        (["biology", "生物"], ["hl", "sl"]),
        (["economics", "经济", "经济学", "經濟學"], ["hl", "sl"]),
        (["history", "历史", "歷史"], ["hl", "sl"]),
        (["geography", "地理"], ["hl", "sl"]),
        (["business", "商科", "商业", "商業", "工商管理"], ["studies", "managementhl", "managementsl", "management"]),
        (["english", "英语", "英語"], ["firstlanguage", "secondlanguage", "literature", "asanadditionallanguage", "bhl", "bsl",
            "alanguageandliteraturehl", "alanguageandliteraturesl", "aliteraturehl", "aliteraturesl"]),
        (["chinese", "中文", "语文", "語文", "汉语", "漢語"], ["firstlanguage", "secondlanguage", "foreignlanguage", "bhl", "bsl", "abinitiosl",
            "alanguageandliteraturehl", "alanguageandliteraturesl", "aliteraturehl", "aliteraturesl"]),
        (["computerscience", "计算机科学", "計算機科學"], ["hl", "sl"]),
        (["general", "通用"], [])
    ]

    static func key(_ name: String) -> String {
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
    }

    private static func descriptor(for value: String) -> (family: String, qualifier: String) {
        for (names, qualifiers) in aliases {
            for stem in names where value.hasPrefix(stem) {
                let suffix = String(value.dropFirst(stem.count))
                if suffix.isEmpty || qualifiers.contains(suffix) { return (names[0], suffix) }
            }
        }
        return (value, "")
    }

    static func resolve(_ input: String, options: [String]) -> String? {
        let value = key(input)
        guard !value.isEmpty else { return nil }
        let exact = options.filter { key($0) == value }
        if !exact.isEmpty { return exact.count == 1 ? exact[0] : nil }
        let similar = options.filter { matches(input, candidate: $0) }
        return similar.count == 1 ? similar[0] : nil
    }

    static func matches(_ input: String, candidate: String) -> Bool {
        let value = key(input)
        guard !value.isEmpty else { return false }
        let source = descriptor(for: value)
        let option = descriptor(for: key(candidate))
        return option.family == source.family && (source.qualifier.isEmpty || option.qualifier == source.qualifier)
    }
}

nonisolated enum AIDeadlineMapping {
    private static let clock = #"(?:[0-2]?\d:[0-5]\d(?::[0-5]\d)?(?:\s*[ap]\.?m\.?)?|\d{1,2}\s*[ap]\.?m\.?|(?:上午|早上|中午|下午|晚上|凌晨)?\s*\d{1,2}\s*[点點時时](?:半|\d{1,2}\s*分?)?)"#
    private static let englishWeekdays = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    private static let chineseWeekdays = ["一", "二", "三", "四", "五", "六", "日"]

    static func referenceLabel(_ date: Date, calendar: Calendar) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = calendar.timeZone
        let weekday = (calendar.component(.weekday, from: date) + 5) % 7
        return "\(formatter.string(from: date)) (\(englishWeekdays[weekday].capitalized))"
    }

    static func evidence(_ text: String, in source: String) -> String? {
        guard !text.isEmpty else { return nil }
        var occurrences: [Range<String.Index>] = []
        var start = source.startIndex
        while let hit = source.range(of: text, options: [.caseInsensitive], range: start..<source.endIndex) {
            start = hit.upperBound
            let before = source[..<hit.lowerBound].last
            let after = source[hit.upperBound...].first
            if text.first?.isNumber == true, before?.isNumber == true { continue }
            if text.last?.isNumber == true, after?.isNumber == true { continue }
            occurrences.append(hit)
        }
        guard !occurrences.isEmpty else { return nil }
        let versions = Set(occurrences.map { range in
            let suffix = String(source[range.upperBound...].prefix(55))
            let prefix = String(source[..<range.lowerBound].suffix(16))
            var head = String(source[range])
            if text.caseInsensitiveCompare("tomorrow") == .orderedSame,
               let start = prefix.range(of: #"\bday after $"#, options: [.regularExpression, .caseInsensitive]) {
                head = String(prefix[start]) + head
            }
            if let match = suffix.range(of: #"^T\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}:\d{2})"#,
                                        options: .regularExpression) {
                return head + suffix[match]
            }
            var remainder = suffix[...]
            if head.range(of: clock, options: [.regularExpression, .caseInsensitive]) == nil {
                guard let match = suffix.range(of: #"^\h*(?:t|(?:at|by)\h+)?"# + clock, options: [.regularExpression, .caseInsensitive])
                else { return head }
                head += suffix[match]
                remainder = suffix[match.upperBound...]
            }
            if let zone = remainder.range(of: #"^\h+(?:UTC|GMT|[ECMP][DS]T|CET|CEST|JST|BST|HKT|SGT)\b"#,
                                          options: [.regularExpression, .caseInsensitive]) {
                head += remainder[zone]
            }
            return head
        })
        return versions.count == 1 ? versions.first : nil
    }

    static func date(_ wording: String, reference: Date, calendar supplied: Calendar) -> Date? {
        let text = wording.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let iso = ISO8601DateFormatter()
        if let exact = iso.date(from: wording) { return exact }
        iso.formatOptions.insert(.withFractionalSeconds)
        if let exact = iso.date(from: wording) { return exact }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = supplied.timeZone
        let weekday = #"(?:this|next)\h+(?:"# + englishWeekdays.joined(separator: "|") + #")|[本下这這][周週][一二三四五六日天]"#
        let pattern = #"^(?:(\d{4})[-年/](\d{1,2})[-月/](\d{1,2})(?:日|号)?|(\d{1,2})月(\d{1,2})(?:日|号)|(day after tomorrow|tomorrow|today|后天|後天|明天|今天|"# + weekday
            + #"))(?:[t\h]*(?:at\h+|by\h+)?("# + clock + #"))?$"#
        guard let parts = captures(pattern, in: text) else { return nil }
        let base: Date
        if let word = parts[6] {
            guard let relative = relativeDay(word, reference: reference, calendar: calendar) else { return nil }
            base = relative
        } else {
            let y = parts[1].flatMap(Int.init) ?? calendar.component(.year, from: reference)
            guard let m = (parts[2] ?? parts[4]).flatMap(Int.init), let d = (parts[3] ?? parts[5]).flatMap(Int.init),
                  let exact = calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12)),
                  calendar.component(.month, from: exact) == m, calendar.component(.day, from: exact) == d else { return nil }
            base = exact
        }
        guard let value = parts[7] else { return calendar.date(bySettingHour: 23, minute: 59, second: 0, of: base) }
        let hours = captures(#"^(上午|早上|中午|下午|晚上|凌晨)?\s*(\d{1,2})(?::(\d{2})(?::(\d{2}))?|\s*[点點時时](半|\d{1,2})?\s*分?)?\s*([ap]\.?m\.?)?$"#, in: value)
        guard let hours, var hour = hours[2].flatMap(Int.init) else { return nil }
        if let period = hours[6] {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (period.hasPrefix("p") ? 12 : 0)
        } else if let period = hours[1], ["中午", "下午", "晚上"].contains(period), hour < 12 { hour += 12 }
        else if let period = hours[1], ["凌晨", "早上", "上午"].contains(period), hour == 12 { hour = 0 }
        let minute = hours[5] == "半" ? 30 : (hours[3] ?? hours[5]).flatMap(Int.init) ?? 0
        let second = hours[4].flatMap(Int.init) ?? 0
        guard (0..<24).contains(hour), (0..<60).contains(minute),
              let result = calendar.date(bySettingHour: hour, minute: minute, second: second, of: base),
              calendar.isDate(result, inSameDayAs: base), calendar.component(.hour, from: result) == hour,
              calendar.component(.minute, from: result) == minute else { return nil }
        return result
    }

    private static func relativeDay(_ word: String, reference: Date, calendar: Calendar) -> Date? {
        let offset: Int
        if let days = ["today": 0, "tomorrow": 1, "day after tomorrow": 2, "今天": 0, "明天": 1, "后天": 2, "後天": 2][word] {
            offset = days
        } else {
            let day: Int
            if word.hasPrefix("this") || word.hasPrefix("next") {
                guard let name = word.split(whereSeparator: \.isWhitespace).last,
                      let index = englishWeekdays.firstIndex(of: String(name)) else { return nil }
                day = index
            } else if let last = word.last, let index = chineseWeekdays.firstIndex(of: last == "天" ? "日" : String(last)) {
                day = index
            } else {
                return nil
            }
            // Anchor both languages to Monday, independent of the user's locale.
            let current = (calendar.component(.weekday, from: reference) + 5) % 7
            offset = day - current + (word.hasPrefix("next") || word.hasPrefix("下") ? 7 : 0)
        }
        return calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: reference))
    }

    private static func captures(_ pattern: String, in text: String) -> [String?]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
    }
}

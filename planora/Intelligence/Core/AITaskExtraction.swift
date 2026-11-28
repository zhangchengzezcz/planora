import Foundation

nonisolated struct AITaskExtraction: Codable, Sendable {
    var tasks: [AITaskDraft]
}

nonisolated struct AITaskDraft: Codable, Identifiable, Sendable {
    var id: UUID = UUID()
    var title: String
    var subject: String
    var type: String
    var requirements: String
    var deadlineText: String
    var deadlineISO: String?
    var estimatedMinutes: Int
    var confidence: Double
    var importanceSignal: String? = nil

    enum CodingKeys: String, CodingKey {
        case title, subject, type, requirements, deadlineText, deadlineISO, estimatedMinutes, confidence, importanceSignal
    }
}

nonisolated struct AIValidatedTask: Identifiable, Sendable {
    var id: UUID
    var title: String
    var subject: String
    var type: String
    var requirements: String
    var deadlineText: String
    var deadline: Date?
    var estimatedMinutes: Int
    var priority: Int
    var needsReview: Bool
    var warnings: [String]
    var isIncluded = true
    var isReviewed = false
    var priorityWasSelected = false
}

nonisolated enum AIOutputError: LocalizedError {
    case invalidJSON, invalidDraft, invalidPlan, stalePlan, saveFailed
    var errorDescription: String? {
        switch self {
        case .invalidJSON: "The model did not return valid structured output. Please retry or create manually."
        case .invalidDraft: "The task proposal contains invalid or unreviewed fields."
        case .invalidPlan: "The plan has invalid dates, overlaps, unknown tasks or insufficient capacity."
        case .stalePlan: "Tasks changed after this preview. Please generate a fresh plan."
        case .saveFailed: "The changes could not be saved. No AI changes were applied."
        }
    }
}

nonisolated enum AITaskValidator {
    static let allowedTypes: Set<String> = ["assignment", "practical", "revision", "ia", "ee", "tok", "cas", "exam", "event", "custom"]

    static func decode(_ output: String) throws -> AITaskExtraction {
        try AIJSONOutput.decode(AITaskExtraction.self, from: output)
    }

    static func validate(_ extraction: AITaskExtraction, source: String, referenceDate: Date,
                         calendar: Calendar, existingTitles: Set<String> = []) throws -> [AIValidatedTask] {
        guard extraction.tasks.count <= 12 else { throw AIOutputError.invalidDraft }
        var seen = existingTitles
        return try extraction.tasks.map { draft in
            let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, title.count <= 200, draft.subject.count <= 120,
                  draft.requirements.count <= 2_000, draft.deadlineText.count <= 200,
                  allowedTypes.contains(draft.type), (0...1).contains(draft.confidence),
                  (0...1_440).contains(draft.estimatedMinutes) else { throw AIOutputError.invalidDraft }
            var warnings: [String] = []
            let key = title.lowercased()
            if !seen.insert(key).inserted { warnings.append("A task with this title already exists.") }
            let sourceDate = resolveSourceDate(draft.deadlineText, referenceDate: referenceDate, calendar: calendar)
            let modelDate = draft.deadlineISO.flatMap { parseDate($0, calendar: calendar) }
            let deadline = sourceDate ?? modelDate
            if sourceDate == nil, modelDate != nil {
                warnings.append("The model's date interpretation needs confirmation.")
            }
            if let sourceDate, let modelDate, !calendar.isDate(sourceDate, inSameDayAs: modelDate) {
                warnings.append("The model's date disagreed with the source; the source date was used.")
            }
            if !draft.deadlineText.isEmpty {
                if !source.localizedCaseInsensitiveContains(draft.deadlineText) {
                    warnings.append("The deadline wording could not be found in the source.")
                }
                if deadline == nil { warnings.append("The deadline needs confirmation.") }
            } else if deadline != nil {
                warnings.append("A date was suggested without source wording.")
            }
            if let deadline {
                if deadline < calendar.startOfDay(for: referenceDate) { warnings.append("The suggested deadline is in the past.") }
                if deadline > calendar.date(byAdding: .year, value: 2, to: referenceDate)! {
                    warnings.append("The suggested deadline is unusually far away.")
                }
            }
            if draft.confidence < 0.8 { warnings.append("The model marked this task as uncertain.") }
            let signal = groundedImportance(draft.importanceSignal, source: source)
            let priority = AIPriorityEngine.suggest(deadline: deadline, type: draft.type,
                remainingMinutes: draft.estimatedMinutes, progress: 0, referenceDate: referenceDate, semanticSignal: signal).priority
            return AIValidatedTask(id: draft.id, title: title, subject: draft.subject, type: draft.type,
                requirements: draft.requirements, deadlineText: draft.deadlineText,
                deadline: draft.deadlineText.isEmpty ? nil : deadline, estimatedMinutes: draft.estimatedMinutes,
                priority: priority, needsReview: !warnings.isEmpty, warnings: warnings)
        }
    }

    static func parseDate(_ value: String, calendar: Calendar) -> Date? {
        if value.count == 10 {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = "yyyy-MM-dd"
            formatter.isLenient = false
            guard let date = formatter.date(from: value), formatter.string(from: date) == value else { return nil }
            return calendar.date(bySettingHour: 23, minute: 59, second: 0, of: date)
        }
        return ISO8601DateFormatter().date(from: value)
    }

    static func resolveSourceDate(_ text: String, referenceDate: Date, calendar: Calendar) -> Date? {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let absolute = parseDate(text.trimmingCharacters(in: .whitespacesAndNewlines), calendar: calendar) { return absolute }
        let offsets = ["today": 0, "tomorrow": 1, "day after tomorrow": 2, "今天": 0, "明天": 1, "后天": 2]
        guard let offset = offsets[normalized], let date = calendar.date(byAdding: .day, value: offset, to: referenceDate) else { return nil }
        return calendar.date(bySettingHour: 23, minute: 59, second: 0, of: date)
    }

    static func groundedImportance(_ value: String?, source: String) -> String {
        switch value {
        case "optional" where ["optional", "if possible", "选做", "自愿"].contains(where: { source.localizedCaseInsensitiveContains($0) }): "optional"
        case "mandatory" where ["must submit", "important", "final exam", "必须", "重要", "期末"].contains(where: { source.localizedCaseInsensitiveContains($0) }): "mandatory"
        default: "normal"
        }
    }
}

nonisolated enum AIJSONOutput {
    static func decode<T: Decodable>(_ type: T.Type, from output: String) throws -> T {
        guard output.utf8.count <= 32_000 else { throw AIOutputError.invalidJSON }
        var text = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasSuffix("```") {
            if text.hasPrefix("```json\n") { text = String(text.dropFirst(8).dropLast(3)) }
            else if text.hasPrefix("```\n") { text = String(text.dropFirst(4).dropLast(3)) }
        }
        guard let data = text.data(using: .utf8), let value = try? JSONDecoder().decode(type, from: data) else {
            throw AIOutputError.invalidJSON
        }
        return value
    }
}

nonisolated struct AIPrioritySuggestion: Sendable {
    let priority: Int
    let reasons: [String]
}

nonisolated enum AIPriorityEngine {
    static func suggest(deadline: Date?, type: String, remainingMinutes: Int, progress: Double,
                        referenceDate: Date, manualPriority: Int? = nil, semanticSignal: String = "normal") -> AIPrioritySuggestion {
        if let manualPriority { return .init(priority: min(2, max(0, manualPriority)), reasons: ["Manual priority preserved."]) }
        var score = 0
        var reasons: [String] = []
        if let deadline {
            let hours = deadline.timeIntervalSince(referenceDate) / 3_600
            if hours <= 48 { score += 3; reasons.append("Due within two days.") }
            else if hours <= 168 { score += 1; reasons.append("Due this week.") }
        }
        if ["exam", "ia", "ee"].contains(type) { score += 1; reasons.append("Assessment or extended work.") }
        if remainingMinutes >= 120, progress < 0.5 { score += 1; reasons.append("Substantial work remains.") }
        if semanticSignal == "mandatory" { score += 1; reasons.append("Mandatory or important work in the source.") }
        if semanticSignal == "optional" { score -= 1; reasons.append("Optional work in the source.") }
        return .init(priority: score >= 3 ? 2 : score >= 1 ? 1 : 0, reasons: reasons)
    }
}

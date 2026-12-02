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
    var customTypeName: String? = nil

    enum CodingKeys: String, CodingKey {
        case title, subject, type, requirements, deadlineText, deadlineISO, estimatedMinutes, confidence, importanceSignal, customTypeName
    }
}

nonisolated struct AIValidatedTask: Identifiable, Sendable {
    var id: UUID
    var title: String
    var subject: String
    var type: String
    var customTypeName: String? = nil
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
                         calendar: Calendar, existingTitles: Set<String> = [], subjects: [String] = []) throws -> [AIValidatedTask] {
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
            let evidence = AIDeadlineMapping.evidence(draft.deadlineText, in: source)
            let deadline = evidence.flatMap { AIDeadlineMapping.date($0, reference: referenceDate, calendar: calendar) }
            let modelDate = draft.deadlineISO.flatMap { parseDate($0, calendar: calendar) }
            if let deadline, let modelDate, abs(deadline.timeIntervalSince(modelDate)) >= 60 {
                warnings.append("The model's date disagreed with the source; the source date was used.")
            }
            if !draft.deadlineText.isEmpty {
                if deadline == nil { warnings.append("The deadline needs confirmation.") }
            } else if modelDate != nil {
                warnings.append("A date was suggested without source wording.")
            }
            if let deadline {
                if deadline < calendar.startOfDay(for: referenceDate) { warnings.append("The suggested deadline is in the past.") }
                if deadline > calendar.date(byAdding: .year, value: 2, to: referenceDate)! {
                    warnings.append("The suggested deadline is unusually far away.")
                }
            }
            if draft.type == "custom" || draft.confidence < 0.8 {
                warnings.append(PlanoraLocalization.preferredLocale.language.languageCode?.identifier == "zh"
                    ? "请核对或选择任务类型。" : "Review or choose the task type.")
            }
            let typeName = draft.type == "custom" ? TaskType.normalizedCustomName(draft.customTypeName) : nil
            let subject: String
            if subjects.isEmpty || draft.subject.isEmpty { subject = draft.subject }
            else if let option = AISubjectMapping.resolve(draft.subject, options: subjects) { subject = option }
            else {
                subject = ""
                warnings.append("Choose a subject: \(draft.subject)")
            }
            let signal = groundedImportance(draft.importanceSignal, source: source)
            let priority = AIPriorityEngine.suggest(deadline: deadline, type: draft.type,
                remainingMinutes: draft.estimatedMinutes, progress: 0, referenceDate: referenceDate, semanticSignal: signal).priority
            return AIValidatedTask(id: draft.id, title: title, subject: subject, type: draft.type, customTypeName: typeName,
                requirements: draft.requirements, deadlineText: evidence ?? draft.deadlineText,
                deadline: deadline, estimatedMinutes: draft.estimatedMinutes,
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
        AIDeadlineMapping.date(text, reference: referenceDate, calendar: calendar)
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
        var text = OpenAICompatibleClient.stripReasoningTags(output)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```"), let firstNewline = text.firstIndex(of: "\n"), text.hasSuffix("```") {
            let afterOpen = text.index(after: firstNewline)
            let beforeClose = text.index(text.endIndex, offsetBy: -3)
            if afterOpen <= beforeClose {
                text = String(text[afterOpen..<beforeClose]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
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

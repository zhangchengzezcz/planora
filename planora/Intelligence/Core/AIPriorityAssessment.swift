import Foundation

nonisolated struct AIPriorityInput: Equatable, Sendable {
    let taskID: UUID
    let title: String
    let requirements: String
    let type: String
    let deadline: Date?
    let minutes: Int
    let progress: Double
    let currentPriority: Int

    var evidenceSource: String { String(title.prefix(200)) + "\n" + String(requirements.prefix(1_400)) }
}

@MainActor
extension AIPriorityInput {
    init(task: PlanoraTask, includesStoredPriority: Bool = true) {
        let requirements = [task.detailText, task.notes].filter { !$0.isEmpty }.joined(separator: "\n")
        self.init(taskID: task.id, title: task.title, requirements: requirements,
            type: task.typeRawValue, deadline: task.hasDeadline ? task.deadline : nil,
            minutes: task.estimatedMinutes, progress: task.progressFraction,
            currentPriority: includesStoredPriority ? task.importance : 0)
    }
}

nonisolated struct AIPriorityEvidence: Sendable {
    enum Signal: String, Sendable { case mandatory, normal, optional }

    let signal: Signal
    let evidence: String

    static func ground(_ signal: Signal, in source: String) -> AIPriorityEvidence? {
        if signal == .normal { return .init(signal: signal, evidence: "") }
        let clauses = source.components(separatedBy: CharacterSet(charactersIn: "\n.!?。！？;；"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let competingSignal: Signal = signal == .mandatory ? .optional : .mandatory
        guard !clauses.contains(where: { Self(signal: competingSignal, evidence: $0).verified(in: source) != nil }) else {
            return nil
        }
        return clauses.lazy.compactMap { Self(signal: signal, evidence: $0).verified(in: source) }.first
    }

    func verified(in source: String) -> AIPriorityEvidence? {
        if signal == .normal { return evidence.isEmpty ? self : nil }
        guard !evidence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, evidence.count <= 200,
              source.range(of: evidence, options: .literal) != nil else { return nil }
        let text = evidence.lowercased()
        let supported: Bool
        switch signal {
        case .mandatory:
            supported = !["not mandatory", "not required", "not important", "not a requirement", "don't have to", "do not have to",
                           "非必做", "不是必做", "不重要", "不必", "无需"].contains(where: text.contains)
                && (AITaskValidator.groundedImportance("mandatory", source: text) == "mandatory"
                    || text.range(of: #"\b(mandatory|required)\b"#, options: .regularExpression) != nil
                    || text.contains("必做"))
        case .optional:
            supported = !["not optional", "not an optional", "non-optional", "非选做", "不是选做", "不可选做"].contains(where: text.contains)
                && AITaskValidator.groundedImportance("optional", source: text) == "optional"
        case .normal:
            supported = false
        }
        guard supported else { return nil }
        return self
    }
}

nonisolated struct AIPriorityAssessment: Sendable {
    let input: AIPriorityInput
    let local: AIPrioritySuggestion
    let model: AIPriorityEvidence?
    let recommendedPriority: Int

    init(input: AIPriorityInput, model: AIPriorityEvidence?, now: Date) {
        self.input = input
        let model = model?.verified(in: input.evidenceSource)
        self.model = model
        local = AIPriorityEngine.suggest(deadline: input.deadline, type: input.type,
            remainingMinutes: input.minutes, progress: input.progress, referenceDate: now)
        let combined = AIPriorityEngine.suggest(deadline: input.deadline, type: input.type,
            remainingMinutes: input.minutes, progress: input.progress, referenceDate: now,
            semanticSignal: model?.signal.rawValue ?? "normal")
        // Optional wording never demotes an already urgent local recommendation.
        recommendedPriority = local.priority == 2 ? 2 : combined.priority
    }
}

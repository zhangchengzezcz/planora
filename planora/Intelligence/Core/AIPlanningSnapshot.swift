import Foundation

@MainActor
enum AIPlanningSnapshot {
    static func tasks(_ tasks: [PlanoraTask], includeNotes: Bool = false) -> [AIPlanningTask] {
        tasks.filter { !$0.isDeleted && !$0.isArchived && !$0.isCompleted }.map { task in
            let scope = includeNotes ? task.examScope.trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let instructions = includeNotes ? (task.remoteInstructions ?? "").trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let detail = includeNotes ? task.detailText : ""
            let userNotes = includeNotes ? task.notes.trimmingCharacters(in: .whitespacesAndNewlines) : ""

            let combinedNotes = includeNotes
                ? [scope, instructions, detail, userNotes]
                    .filter { !$0.isEmpty }
                    .map { String($0.prefix(4_000)) }
                    .joined(separator: "\n\n")
                : nil

            return AIPlanningTask(
                id: task.id,
                title: task.title,
                subject: task.subject,
                type: task.typeRawValue,
                deadline: task.hasDeadline ? task.deadline : nil,
                plannedDate: task.plannedDate,
                priority: task.importance,
                estimatedMinutes: task.estimatedMinutes,
                progress: min(1, max(0, task.progressFraction)),
                notes: combinedNotes?.isEmpty == true ? nil : combinedNotes,
                detail: detail.isEmpty ? nil : String(detail.prefix(4_000)),
                remoteInstructions: instructions.isEmpty ? nil : String(instructions.prefix(4_000)),
                examScope: scope.isEmpty ? nil : String(scope.prefix(2_000))
            )
        }
    }
}

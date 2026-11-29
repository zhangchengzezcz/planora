import Foundation

@MainActor
enum AIPlanningSnapshot {
    static func tasks(_ tasks: [PlanoraTask], includeNotes: Bool = false) -> [AIPlanningTask] {
        tasks.filter { !$0.isDeleted && !$0.isArchived && !$0.isCompleted }.map { task in
            let notes = includeNotes ? [task.examScope, task.remoteInstructions ?? "", task.detailText, task.notes]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { String($0.prefix(160)) }
                .joined(separator: "\n") : nil
            return AIPlanningTask(id: task.id, title: task.title, subject: task.subject, type: task.typeRawValue,
                deadline: task.hasDeadline ? task.deadline : nil, plannedDate: task.plannedDate,
                priority: task.importance, estimatedMinutes: task.estimatedMinutes,
                progress: min(1, max(0, task.progressFraction)), notes: notes)
        }
    }
}

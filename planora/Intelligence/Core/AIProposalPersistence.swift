import Foundation
import SwiftData

@MainActor
enum AIProposalPersistence {
    static func create(_ drafts: [AIValidatedTask], courses: [PlanoraCourse], container: ModelContainer) throws {
        guard !drafts.isEmpty, drafts.count <= 12 else { throw AIOutputError.invalidDraft }
        let context = ModelContext(container)
        context.autosaveEnabled = false
        var tasks: [PlanoraTask] = []
        for draft in drafts {
            let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, title.count <= 200, draft.subject.count <= 120,
                  draft.requirements.count <= 2_000, let type = TaskType(rawValue: draft.type),
                  (0...2).contains(draft.priority), (0...1_440).contains(draft.estimatedMinutes),
                  !draft.needsReview || draft.isReviewed else { throw AIOutputError.invalidDraft }
            let task = PlanoraTask(title: title, subject: draft.subject, type: type,
                deadline: draft.deadline, hasDeadline: draft.deadline != nil,
                tracksProgress: type.tracksProgressByDefault, progressState: type.defaultProgressState,
                notes: "", importance: draft.priority)
            task.detail = draft.requirements
            task.estimatedMinutes = draft.estimatedMinutes
            if type == .custom { task.customTypeName = TaskType.normalizedCustomName(draft.customTypeName) }
            if !draft.subject.isEmpty {
                let active = courses.filter { !$0.isArchived }
                let exact = active.filter { AISubjectMapping.key($0.displayName) == AISubjectMapping.key(draft.subject) }
                let aliases = active.filter { course in
                    [course.displayName, course.originalName].contains { AISubjectMapping.matches(draft.subject, candidate: $0) }
                }
                if exact.count == 1 { task.courseID = exact[0].id }
                else if exact.isEmpty, aliases.count == 1 { task.courseID = aliases[0].id }
            }
            tasks.append(task)
        }
        for task in tasks { context.insert(task) }
        guard PlanoraTaskPersistence.save(context) else { throw AIOutputError.saveFailed }
        #if os(macOS)
        for (draft, task) in zip(drafts, tasks) where draft.priorityWasSelected {
            AISmartPriorityState.shared.markManual(task.id)
        }
        #endif
        PlanoraTaskPersistence.reconcile(fallbackTasks: tasks, in: context)
    }
}

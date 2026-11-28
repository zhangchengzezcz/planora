import Foundation

extension PlanoraTask {
    func automaticHighPriority(at now: Date) -> Bool {
        guard hasDeadline, let deadline, !isCompleted, !isDeleted, !isArchived else { return false }
        return deadline <= now.addingTimeInterval(24 * 60 * 60)
    }

    var displayPriority: TaskPriority {
        #if os(macOS)
        priority
        #else
        automaticHighPriority(at: Date()) ? .high : priority
        #endif
    }

    var priorityDisplayTitle: String {
        #if !os(macOS)
        if priority != .high && automaticHighPriority(at: Date()) {
            return String(localized: "High (Automatic)")
        }
        #endif
        return priority.title
    }
}

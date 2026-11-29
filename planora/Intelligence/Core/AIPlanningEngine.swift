import Foundation

nonisolated struct AIPlanningTask: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let title: String
    let subject: String
    let type: String
    let deadline: Date?
    let plannedDate: Date?
    let priority: Int
    let estimatedMinutes: Int
    let progress: Double
    var notes: String? = nil
}

nonisolated struct AIStudySession: Codable, Equatable, Identifiable, Sendable {
    var id: UUID = UUID()
    let taskID: UUID
    let start: Date
    let minutes: Int
    var end: Date { start.addingTimeInterval(Double(minutes) * 60) }
}

nonisolated struct AIAvailableInterval: Sendable {
    let start: Date
    let end: Date
}

nonisolated struct AIPlanningConstraint: Codable, Equatable, Sendable {
    var reduceTodayWorkload = false
    var maximumDailyMinutes: Int? = nil
    var excludedWeekdays: [Int] = []
    var unsupported: [String] = []
}

nonisolated struct AIPlanProposal: Sendable {
    let sourceTasks: [AIPlanningTask]
    let sessions: [AIStudySession]
    let fixedSessions: [AIStudySession]
    let availability: [AIAvailableInterval]
    let constraint: AIPlanningConstraint
    let referenceDate: Date
    let unscheduledTaskIDs: [UUID]
    var priorAISessions: [AIStudySession] = []
    var replacementEnd: Date? = nil

    static func replaces(_ session: AIStudySession, taskIDs: Set<UUID>, from start: Date, until end: Date?) -> Bool {
        taskIDs.contains(session.taskID) && session.start >= start && (end.map { session.start < $0 } ?? true)
    }
}

nonisolated enum AIPlanningEngine {
    static func propose(tasks: [AIPlanningTask], availability: [AIAvailableInterval],
                        fixedSessions: [AIStudySession], constraint: AIPlanningConstraint,
                        referenceDate: Date, calendar: Calendar) throws -> AIPlanProposal {
        guard tasks.count <= 100, availability.count <= 100, fixedSessions.count <= 500,
              constraint.unsupported.isEmpty,
              constraint.maximumDailyMinutes.map({ (15...1_440).contains($0) }) ?? true,
              constraint.excludedWeekdays.allSatisfy({ (1...7).contains($0) }),
              Set(tasks.map(\.id)).count == tasks.count,
              tasks.allSatisfy({ (0...1_440).contains($0.estimatedMinutes) && $0.progress.isFinite && (0...1).contains($0.progress) }) else {
            throw AIOutputError.invalidPlan
        }
        let intervals = availability.sorted { $0.start < $1.start }
        guard intervals.allSatisfy({ $0.end > $0.start && $0.start >= referenceDate }),
              zip(intervals, intervals.dropFirst()).allSatisfy({ $0.end <= $1.start }) else { throw AIOutputError.invalidPlan }
        guard fixedSessions.allSatisfy({ $0.minutes > 0 && $0.minutes <= 1_440 }) else { throw AIOutputError.invalidPlan }
        var sessions = fixedSessions
        var proposed: [AIStudySession] = []
        var unscheduled: [UUID] = []
        let sorted = tasks.sorted {
            if $0.priority != $1.priority { return $0.priority > $1.priority }
            if $0.deadline != $1.deadline { return ($0.deadline ?? .distantFuture) < ($1.deadline ?? .distantFuture) }
            return $0.id.uuidString < $1.id.uuidString
        }
        for task in sorted where task.plannedDate == nil {
            try Task.checkCancellation()
            let required = max(0, Int(ceil(Double(max(30, task.estimatedMinutes)) * (1 - task.progress))))
            let alreadyScheduled = fixedSessions.filter { $0.taskID == task.id }.reduce(0) { $0 + $1.minutes }
            var remaining = max(0, required - alreadyScheduled)
            for interval in intervals where remaining > 0 {
                if constraint.excludedWeekdays.contains(calendar.component(.weekday, from: interval.start)) { continue }
                var cursor = interval.start
                while remaining > 0, cursor < interval.end {
                    try Task.checkCancellation()
                    let day = calendar.startOfDay(for: cursor)
                    let dailyUsed = sessions.filter { calendar.isDate($0.start, inSameDayAs: cursor) }.reduce(0) { $0 + $1.minutes }
                    var limit = constraint.maximumDailyMinutes ?? 1_440
                    if constraint.reduceTodayWorkload, calendar.isDate(day, inSameDayAs: referenceDate) { limit = min(limit, 60) }
                    let minutes = min(30, remaining, limit - dailyUsed)
                    if minutes <= 0 { break }
                    let end = cursor.addingTimeInterval(Double(minutes) * 60)
                    if end > interval.end || task.deadline.map({ end > $0 }) == true { break }
                    if let conflict = sessions.filter({ $0.start < end && $0.end > cursor }).min(by: { $0.start < $1.start }) {
                        cursor = conflict.end
                        continue
                    }
                    let session = AIStudySession(taskID: task.id, start: cursor, minutes: minutes)
                    proposed.append(session)
                    sessions.append(session)
                    remaining -= minutes
                    cursor = session.end
                }
            }
            if remaining > 0 { unscheduled.append(task.id) }
        }
        let proposal = AIPlanProposal(sourceTasks: tasks, sessions: proposed, fixedSessions: fixedSessions,
            availability: intervals, constraint: constraint, referenceDate: referenceDate, unscheduledTaskIDs: unscheduled)
        try validate(proposal, currentTasks: tasks, calendar: calendar)
        return proposal
    }

    static func validate(_ proposal: AIPlanProposal, currentTasks: [AIPlanningTask], calendar: Calendar) throws {
        guard Set(currentTasks.map(\.id)).count == currentTasks.count else { throw AIOutputError.invalidPlan }
        guard proposal.sourceTasks.sorted(by: { $0.id.uuidString < $1.id.uuidString }) ==
                currentTasks.sorted(by: { $0.id.uuidString < $1.id.uuidString }) else { throw AIOutputError.stalePlan }
        let tasks = Dictionary(uniqueKeysWithValues: currentTasks.map { ($0.id, $0) })
        let all = (proposal.fixedSessions + proposal.sessions).sorted { $0.start < $1.start }
        guard Set(all.map(\.id)).count == all.count,
              zip(all, all.dropFirst()).allSatisfy({ $0.end <= $1.start }) else { throw AIOutputError.invalidPlan }
        for session in proposal.sessions {
            guard let task = tasks[session.taskID], task.plannedDate == nil, (1...30).contains(session.minutes), session.start >= proposal.referenceDate,
                  proposal.availability.contains(where: { $0.start <= session.start && $0.end >= session.end }),
                  task.deadline.map({ session.end <= $0 }) ?? true,
                  !proposal.constraint.excludedWeekdays.contains(calendar.component(.weekday, from: session.start)) else {
                throw AIOutputError.invalidPlan
            }
            let total = all.filter { calendar.isDate($0.start, inSameDayAs: session.start) }.reduce(0) { $0 + $1.minutes }
            var limit = proposal.constraint.maximumDailyMinutes ?? 1_440
            if proposal.constraint.reduceTodayWorkload, calendar.isDate(session.start, inSameDayAs: proposal.referenceDate) {
                limit = min(limit, 60)
            }
            guard total <= limit else { throw AIOutputError.invalidPlan }
        }
        for task in currentTasks {
            let newMinutes = proposal.sessions.filter { $0.taskID == task.id }.reduce(0) { $0 + $1.minutes }
            let required = max(0, Int(ceil(Double(max(30, task.estimatedMinutes)) * (1 - task.progress))))
            let fixedMinutes = proposal.fixedSessions.filter { $0.taskID == task.id }.reduce(0) { $0 + $1.minutes }
            guard newMinutes <= max(0, required - fixedMinutes) else { throw AIOutputError.invalidPlan }
        }
    }
}

nonisolated enum AIContextBuilder {
    static func upcoming(tasks: [AIPlanningTask], now: Date, calendar: Calendar) -> [AIPlanningTask] {
        let end = calendar.date(byAdding: .day, value: 7, to: now) ?? now
        return Array(tasks.filter { $0.deadline.map({ $0 <= end }) ?? true }
            .sorted { ($0.deadline ?? .distantFuture) < ($1.deadline ?? .distantFuture) }.prefix(30))
    }

    static func text(tasks: [AIPlanningTask], now: Date, calendar: Calendar) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = calendar.timeZone
        let current = formatter.string(from: now)
        func encode(_ rows: [[String: String]]) -> Data? {
            try? JSONSerialization.data(withJSONObject: ["now": current, "tasks": rows], options: [.sortedKeys])
        }
        var rows: [[String: String]] = []
        var data = encode(rows) ?? Data()
        for task in upcoming(tasks: tasks, now: now, calendar: calendar) {
            var row = ["title": String(task.title.prefix(160)), "subject": String(task.subject.prefix(80)),
                "deadline": task.deadline.map(formatter.string(from:)) ?? "none", "priority": String(task.priority),
                "remainingMinutes": String(Int(Double(task.estimatedMinutes) * (1 - task.progress)))]
            if let notes = task.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                row["notes"] = AIChatContext.prefix(String(notes.prefix(160)), bytes: 640)
            }
            if let full = encode(rows + [row]), full.count <= 4_000 {
                data = full
                rows.append(row)
                continue
            }
            row["notes"] = nil
            if let core = encode(rows + [row]), core.count <= 4_000 {
                data = core
                rows.append(row)
            }
        }
        return String(decoding: data, as: UTF8.self)
    }
}

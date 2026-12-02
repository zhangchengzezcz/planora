import Foundation

actor AIPlanningStateStore {
    static let shared = AIPlanningStateStore(root: LocalAIStorage.defaultRoot.appendingPathComponent("State", isDirectory: true))
    private let root: URL
    init(root: URL) { self.root = root }

    func sessions() throws -> [AIStudySession] {
        let url = try fileURL()
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data = try Data(contentsOf: url)
        guard data.count <= 500_000 else { throw AIOutputError.invalidPlan }
        let values = try JSONDecoder().decode([AIStudySession].self, from: data)
        guard values.count <= 500, values.allSatisfy({ (1...1_440).contains($0.minutes) }),
              Set(values.map(\.id)).count == values.count else { throw AIOutputError.invalidPlan }
        return values
    }

    func apply(_ proposal: AIPlanProposal, currentTasks: [AIPlanningTask], calendar: Calendar) throws {
        try AIPlanningEngine.validate(proposal, currentTasks: currentTasks, calendar: calendar)
        let previous = try sessions()
        guard previous == proposal.priorAISessions,
              proposal.sessions.allSatisfy({ $0.start >= Date().addingTimeInterval(-300) }) else { throw AIOutputError.stalePlan }
        let proposedIDs = Set(proposal.sourceTasks.filter { $0.plannedDate == nil }.map(\.id))
        let retained = previous.filter {
            !AIPlanProposal.replaces($0, taskIDs: proposedIDs, from: proposal.referenceDate, until: proposal.replacementEnd)
        }
        let values = retained + proposal.sessions
        guard values.count <= 500 else { throw AIOutputError.invalidPlan }
        try JSONEncoder().encode(values).write(to: fileURL(), options: .atomic)
    }

    private func fileURL() throws -> URL {
        guard root.standardizedFileURL.path == root.resolvingSymlinksInPath().path else { throw LocalAIError.unsafeStorage }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("study-sessions.json")
        guard url.path == url.resolvingSymlinksInPath().path else { throw LocalAIError.unsafeStorage }
        return url
    }
}

#if os(macOS)
import Foundation
import Observation
import SwiftData

@MainActor @Observable
final class AISmartPriorityScanner {
    static let shared = AISmartPriorityScanner(state: .shared, defaults: .standard,
        ready: { LocalAIModelManager.shared.modelForRequest(needsEnhancedUnderstanding: false) != nil },
        assess: { try await PlanoraIntelligence.shared.assessPriority($0) })

    private(set) var activeTaskID: UUID?
    private var cached: [UUID: AIPriorityAssessment] = [:]
    private var scanning = false
    private let state: AISmartPriorityState
    private let defaults: UserDefaults
    private let ready: () -> Bool
    private let assess: (AIPriorityInput) async throws -> AIPriorityAssessment

    init(state: AISmartPriorityState, defaults: UserDefaults, ready: @escaping () -> Bool,
         assess: @escaping (AIPriorityInput) async throws -> AIPriorityAssessment) {
        self.state = state
        self.defaults = defaults
        self.ready = ready
        self.assess = assess
    }

    func assessment(for task: PlanoraTask) -> AIPriorityAssessment? {
        let input = AIPriorityInput(task: task)
        guard ready(), let result = cached[task.id], result.input.evidenceSource == input.evidenceSource else { return nil }
        return AIPriorityAssessment(input: input, model: result.model, now: Date())
    }

    func scan(_ tasks: [PlanoraTask], in context: ModelContext) async {
        guard !scanning else { return }
        scanning = true
        defer { activeTaskID = nil; scanning = false }
        let unfinished = tasks.filter { !$0.isDeleted && !$0.isArchived && !$0.isCompleted }
        let ids = Set(unfinished.map(\.id))
        cached = ready() ? cached.filter { ids.contains($0.key) } : [:]
        let eligible = unfinished.filter { state.followsAutomatic($0, defaults: defaults) }
            .sorted { ($0.deadline ?? .distantFuture) < ($1.deadline ?? .distantFuture) }

        // Apply deterministic urgency to the whole queue before any inference.
        for task in eligible {
            guard !Task.isCancelled else { return }
            apply(assessment(for: task) ?? AIPriorityAssessment(input: AIPriorityInput(task: task), model: nil, now: Date()),
                  to: task, in: context)
        }
        guard ready() else { return }
        for task in eligible where assessment(for: task) == nil {
            guard !Task.isCancelled else { return }
            guard !context.hasChanges, !task.isDeleted, !task.isArchived, !task.isCompleted,
                  state.followsAutomatic(task, defaults: defaults) else { continue }
            let input = AIPriorityInput(task: task)
            activeTaskID = task.id
            do {
                let result = try await assess(input)
                guard !Task.isCancelled else { return }
                guard result.input == AIPriorityInput(task: task), state.followsAutomatic(task, defaults: defaults),
                      !task.isDeleted, !task.isArchived, !task.isCompleted else { continue }
                cached[task.id] = result
                apply(result, to: task, in: context)
            } catch {
                // Interactive AI requests and missing models should not get a permanent fallback result.
                return
            }
            activeTaskID = nil
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
        }
    }

    private func apply(_ assessment: AIPriorityAssessment, to task: PlanoraTask, in context: ModelContext) {
        state.applyAutomatic(assessment, task: task, context: context, defaults: defaults)
    }
}
#endif

#if os(macOS)
import Foundation
import Observation
import SwiftData

@MainActor @Observable
final class AISmartPriorityScanner {
    static let shared = AISmartPriorityScanner(state: .shared, defaults: .standard,
        ready: { LocalAIModelManager.shared.modelForRequest(needsEnhancedUnderstanding: false) != nil },
        modelVersion: { LocalAIModelManager.shared.modelForRequest(needsEnhancedUnderstanding: false)?.manifest.version },
        assess: { try await PlanoraIntelligence.shared.assessPriority($0) })

    private(set) var activeTaskID: UUID?
    private var cached: [UUID: (version: String?, assessment: AIPriorityAssessment)] = [:]
    private var scanning = false
    private let state: AISmartPriorityState
    private let defaults: UserDefaults
    private let ready: () -> Bool
    private let modelVersion: () -> String?
    private let assess: (AIPriorityInput) async throws -> AIPriorityAssessment

    init(state: AISmartPriorityState, defaults: UserDefaults, ready: @escaping () -> Bool,
         modelVersion: @escaping () -> String? = { nil },
         assess: @escaping (AIPriorityInput) async throws -> AIPriorityAssessment) {
        self.state = state
        self.defaults = defaults
        self.ready = ready
        self.modelVersion = modelVersion
        self.assess = assess
    }

    func assessment(for task: PlanoraTask) -> AIPriorityAssessment? {
        let input = AIPriorityInput(task: task)
        guard ready(), let entry = cached[task.id], entry.version == modelVersion(),
              entry.assessment.input.evidenceSource == input.evidenceSource else { return nil }
        let result = entry.assessment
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
            let version = modelVersion()
            activeTaskID = task.id
            do {
                let result = try await assess(input)
                guard !Task.isCancelled else { return }
                guard version == modelVersion(), result.input == AIPriorityInput(task: task), state.followsAutomatic(task, defaults: defaults),
                      !task.isDeleted, !task.isArchived, !task.isCompleted else { continue }
                cached[task.id] = (version, result)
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

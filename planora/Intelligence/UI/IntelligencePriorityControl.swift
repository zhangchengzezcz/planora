#if os(macOS)
import SwiftUI
import SwiftData

struct IntelligencePriorityControl: View {
    @Bindable var task: PlanoraTask
    @Environment(\.modelContext) private var context
    @AppStorage(AIPriorityMode.storageKey) private var mode = AIPriorityMode.automatic
    @State private var state = AISmartPriorityState.shared
    @State private var scanner = AISmartPriorityScanner.shared
    @State private var error: String?
    @State private var showsAssessment = false
    private var t: (String, String) -> String { IntelligenceSettingsView.title }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                let tint = task.displayPriority.tint
                Image(systemName: "flag.fill")
                    .font(.headline)
                    .foregroundStyle(tint)
                    .frame(width: 36, height: 36)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                Text(String(localized: "Priority"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.planoraInk)
                Spacer(minLength: 12)
                Picker(String(localized: "Priority"), selection: Binding(
                    get: { task.priority }, set: setManualPriority)) {
                        ForEach(TaskPriority.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
            }
            .padding(.vertical, 12)

            if usesAutomatic {
                DisclosureGroup(t("AI & Local Assessment", "AI 与本地判断"), isExpanded: $showsAssessment) {
                    VStack(alignment: .leading, spacing: 10) {
                        let assessment = scanner.assessment(for: task)
                            ?? AIPriorityAssessment(input: AIPriorityInput(task: task), model: nil, now: Date())
                        assessmentDetails(assessment)
                        Button(t("Use Manual Priority", "改为手动")) { state.markManual(task.id) }
                    }
                    .padding(.vertical, 8)
                }
                .padding(.leading, 50)
                .padding(.bottom, 12)
                .overlay(alignment: .topTrailing) {
                    if scanner.activeTaskID == task.id {
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityLabel(t("Assessing priority…", "正在评估优先级…"))
                    }
                }
            } else if mode == .automatic && canEdit {
                Button(t("Use Automatic Priority", "使用自动优先级"), systemImage: "sparkles") {
                    state.enableAutomatic(task)
                }
                .padding(.leading, 50)
                .padding(.bottom, 12)
            }
            if let error = error ?? state.errorMessage {
                IntelligenceFeedback(message: error, isError: true)
                    .padding(.leading, 50)
                    .padding(.bottom, 12)
            }
        }
        .disabled(!canEdit)
    }

    private var canEdit: Bool { !task.isDeleted && !task.isArchived && !task.isCompleted }
    private var usesAutomatic: Bool { mode == .automatic && canEdit && state.followsAutomatic(task) }

    private func assessmentDetails(_ value: AIPriorityAssessment) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent(t("Calculated Priority", "计算优先级"), value: priorityTitle(value.recommendedPriority))
                .font(.headline)
            LabeledContent(t("Local Rules", "本地算法"), value: priorityTitle(value.local.priority))
            if !value.local.reasons.isEmpty {
                Text(value.local.reasons.map(localReason).joined(separator: " "))
                    .font(.callout).foregroundStyle(.secondary)
            }
            LabeledContent(t("AI Assessment", "AI 判断"), value: modelTitle(value.model?.signal))
            if let quote = value.model?.evidence, !quote.isEmpty {
                Text(quote).font(.callout).foregroundStyle(.secondary)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func priorityTitle(_ value: Int) -> String { (TaskPriority(rawValue: value) ?? .medium).title }

    private func modelTitle(_ signal: AIPriorityEvidence.Signal?) -> String {
        switch signal {
        case .mandatory: t("Mandatory or important", "必做或重要")
        case .optional: t("Optional", "选做")
        case .normal: t("No explicit signal", "无明确重要性说明")
        case nil: t("Not verified", "未验证")
        }
    }

    private func localReason(_ reason: String) -> String {
        switch reason {
        case "Due within two days.": t(reason, "两天内截止。")
        case "Due this week.": t(reason, "一周内截止。")
        case "Assessment or extended work.": t(reason, "属于考核或长期作业。")
        case "Substantial work remains.": t(reason, "仍有较多工作未完成。")
        default: reason
        }
    }

    private func setManualPriority(_ value: TaskPriority) {
        guard canEdit else { return }
        if value != task.priority {
            task.priority = value
            guard PlanoraTaskPersistence.save(context) else {
                error = t("Could not save the priority.", "无法保存优先级。")
                return
            }
        }
        state.markManual(task.id)
        error = nil
    }
}
#endif

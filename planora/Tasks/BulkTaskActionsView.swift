import SwiftData
import SwiftUI

private enum BulkTaskAction: String, CaseIterable, Identifiable {
    case complete
    case archive
    case subject
    case priority
    case plannedDate
    case exportJSON
    case delete

    var id: String { rawValue }

    var title: String {
        switch self {
        case .complete: String(localized: "Mark Complete")
        case .archive: String(localized: "Archive")
        case .subject: String(localized: "Change Subject")
        case .priority: String(localized: "Change Priority")
        case .plannedDate: String(localized: "Change Planned Date")
        case .exportJSON: AILocalized.text("Export JSON", "导出 JSON")
        case .delete: String(localized: "Delete")
        }
    }
}

struct BulkTaskActionsView: View {
    let store: PlanoraStore
    let selectedTasks: [PlanoraTask]
    let allTasks: [PlanoraTask]
    let onFinish: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var action: BulkTaskAction = .complete
    @State private var scopeIndex = 0
    @State private var subject = ""
    @State private var priority = TaskPriority.medium
    @State private var hasPlannedDate = true
    @State private var plannedDate = Date()
    @State private var isConfirmingDelete = false
    @State private var isConfirmingCompletion = false
    @State private var isExportingJSON = false
    @State private var exportDocument = TaskBackupDocument()
    @State private var exportError: String?

    private var includesRecurringTask: Bool {
        selectedTasks.contains(where: \.isRecurring)
    }

    private var scope: RecurrenceEditScope {
        switch scopeIndex {
        case 1: .future
        case 2: .entireSeries
        default: .occurrence
        }
    }

    private var subjects: [String] {
        Array(Set(store.selectedSubjectTitles + selectedTasks.map(\.subject)))
            .filter { !$0.isEmpty }
            .sorted()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(
                        String(localized: "Selected Tasks"),
                        value: "\(selectedTasks.count)"
                    )

                    Picker(String(localized: "Action"), selection: $action) {
                        ForEach(BulkTaskAction.allCases) { value in
                            Text(value.title).tag(value)
                        }
                    }
                }

                if includesRecurringTask {
                    Section(String(localized: "Repeat Scope")) {
                        Picker(String(localized: "Repeat Scope"), selection: $scopeIndex) {
                            Text(String(localized: "This Occurrence")).tag(0)
                            Text(String(localized: "This and Future")).tag(1)
                            Text(String(localized: "Entire Series")).tag(2)
                        }
                        .pickerStyle(.segmented)
                    }
                }

                actionOptions
            }
            #if os(macOS)
            .formStyle(.grouped)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            #endif
            .navigationTitle(String(localized: "Bulk Actions"))
            .planoraDetailNavigationBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(confirmationButtonTitle) {
                        if action == .delete {
                            isConfirmingDelete = true
                        } else if action == .complete {
                            isConfirmingCompletion = true
                        } else {
                            apply()
                        }
                    }
                    .tint(action == .delete ? .red : .accentColor)
                    .disabled(action == .subject && subject.isEmpty)
                }
            }
            .onAppear {
                subject = selectedTasks.first?.subject ?? subjects.first ?? ""
                priority = selectedTasks.first?.priority ?? .medium
                if let existingDate = selectedTasks.compactMap(\.plannedDate).first {
                    plannedDate = existingDate
                }
            }
            .alert(String(localized: "Mark Complete"), isPresented: $isConfirmingCompletion) {
                Button(String(localized: "Mark Complete")) { apply() }
                Button(String(localized: "Cancel"), role: .cancel) {}
            } message: {
                Text(String(localized: "Completing a task also completes its remaining subtasks."))
            }
            .alert(String(localized: "Delete Selected Tasks?"), isPresented: $isConfirmingDelete) {
                Button(String(localized: "Delete"), role: .destructive) { apply() }
                Button(String(localized: "Cancel"), role: .cancel) {}
            } message: {
                Text(String(localized: "This action can be undone immediately after deletion."))
            }
            .fileExporter(
                isPresented: $isExportingJSON,
                document: exportDocument,
                contentType: TaskBackupDocument.backupType,
                defaultFilename: "planora-selected-tasks"
            ) { result in
                switch result {
                case .success:
                    onFinish()
                    dismiss()
                case .failure(let error):
                    exportError = error.localizedDescription
                }
            }
            .alert(AILocalized.text("Export Failed", "导出失败"), isPresented: Binding(
                get: { exportError != nil },
                set: { if !$0 { exportError = nil } }
            )) {
                Button(String(localized: "OK"), role: .cancel) { exportError = nil }
            } message: {
                Text(exportError ?? "")
            }
        }
    }

    private var confirmationButtonTitle: String {
        switch action {
        case .delete: String(localized: "Delete")
        case .exportJSON: AILocalized.text("Export JSON", "导出 JSON")
        default: String(localized: "Apply")
        }
    }

    @ViewBuilder
    private var actionOptions: some View {
        switch action {
        case .subject:
            Section(String(localized: "Subject")) {
                Picker(String(localized: "Subject"), selection: $subject) {
                    ForEach(subjects, id: \.self) { value in
                        Text(PlanoraFormat.subjectDisplayName(value)).tag(value)
                    }
                }
            }
        case .priority:
            Section(String(localized: "Priority")) {
                Picker(String(localized: "Priority"), selection: $priority) {
                    ForEach(TaskPriority.allCases) { value in
                        Label(value.title, systemImage: value.symbol).tag(value)
                    }
                }
                .pickerStyle(.segmented)
            }
        case .plannedDate:
            Section(String(localized: "Planned Date")) {
                Toggle(String(localized: "Set Planned Date"), isOn: $hasPlannedDate)
                if hasPlannedDate {
                    DatePicker(
                        String(localized: "Planned Date"),
                        selection: $plannedDate,
                        displayedComponents: .date
                    )
                }
            }
        case .complete:
            Section {
                Text(String(localized: "Completing a task also completes its remaining subtasks."))
                    .foregroundStyle(.secondary)
            }
        case .archive:
            Section {
                Text(String(localized: "Archived tasks remain available in task history."))
                    .foregroundStyle(.secondary)
            }
        case .exportJSON:
            Section {
                Text(AILocalized.text(
                    "Export the selected tasks, deadlines, details, and teacher instructions as a Planora JSON file.",
                    "将所选任务及截止时间、详情和老师原文导出为 Planora JSON 文件。"
                ))
                .foregroundStyle(.secondary)
            }
        case .delete:
            Section {
                Text(String(localized: "Deleted tasks remain in Recently Deleted until permanently removed."))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func apply() {
        let targets = PlanoraTaskOperations.targets(
            for: selectedTasks,
            scope: scope,
            in: allTasks
        )

        switch action {
        case .complete:
            targets.forEach { $0.setCompleted(true) }
            PlanoraTaskPersistence.saveAndReconcile(fallbackTasks: allTasks, in: modelContext)
        case .archive:
            targets.forEach { $0.archivedDate = Date() }
            PlanoraTaskPersistence.saveAndReconcile(fallbackTasks: allTasks, in: modelContext)
        case .subject:
            targets.forEach { $0.subject = subject }
            PlanoraTaskPersistence.save(modelContext)
        case .priority:
            targets.forEach { $0.priority = priority }
            if PlanoraTaskPersistence.save(modelContext) {
                #if os(macOS)
                for target in targets { AISmartPriorityState.shared.markManual(target.id) }
                #endif
            }
        case .plannedDate:
            targets.forEach { $0.setPlannedDate(hasPlannedDate ? plannedDate : nil) }
            PlanoraTaskPersistence.save(modelContext)
        case .exportJSON:
            do {
                let json = try TaskBackupCodec.json(for: targets)
                exportDocument = TaskBackupDocument(text: json)
                isExportingJSON = true
            } catch {
                exportError = error.localizedDescription
            }
            return
        case .delete:
            PlanoraTaskOperations.delete(
                selectedTasks,
                scope: scope,
                allTasks: allTasks,
                modelContext: modelContext,
                store: store
            )
        }

        onFinish()
        dismiss()
    }
}

import SwiftData
import SwiftUI

struct CalendarTaskDetailsButton<Label: View>: View {
    let task: PlanoraTask
    var openTask: (() -> Void)?
    @ViewBuilder let label: () -> Label
    @State private var shown = false

    var body: some View {
        Button { shown = true } label: { label() }
            .buttonStyle(.plain)
            .popover(isPresented: $shown, arrowEdge: .trailing) {
                CalendarTaskDetails(task: task, close: { shown = false }, openTask: openTask.map { action in
                    { shown = false; action() }
                })
                .presentationCompactAdaptation(.sheet)
            }
    }
}

struct CalendarTaskDetails: View {
    let task: PlanoraTask
    let close: () -> Void
    var openTask: (() -> Void)?
    @Environment(\.modelContext) private var modelContext
    @State private var request: UUID?
    @State private var fetchedInstructions: String?
    @State private var loadMessage: String?
    @State private var contentHeight: CGFloat = 0

    private var isManageBac: Bool { task.externalSource == .manageBac }
    private var instructions: String? { fetchedInstructions ?? task.remoteInstructions }
    private var schoolHost: String? { ManageBacConnectionStorage.load()?.schoolHost }
    private var readURL: URL? { ManageBacTaskInstructions.destination(task.externalURLString, schoolHost: schoolHost) }

    static func text(_ english: String, _ chinese: String) -> String {
        PlanoraLocalization.preferredLocale.language.languageCode?.identifier == "zh" ? chinese : english
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: task.type.symbol)
                    .font(.title3).foregroundStyle(task.type.tint)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(task.title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(PlanoraFormat.subjectDisplayName(task.subject))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button(action: close) { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
                    .help(Self.text("Close", "关闭"))
                    .accessibilityLabel(Self.text("Close", "关闭"))
            }
            .padding(16)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let deadline = task.deadline, task.hasDeadline {
                        metadata(String(localized: "Deadline"), deadline)
                    }
                    if let plan = task.plannedDate {
                        metadata(Self.text("Planned Time", "计划时间"), plan)
                    }
                    if isManageBac {
                        Label("ManageBac", systemImage: "building.columns")
                            .font(.callout).foregroundStyle(.secondary)
                        Divider()
                        VStack(alignment: .leading, spacing: 7) {
                            Text(Self.text("Teacher Instructions", "老师说明")).font(.subheadline.weight(.semibold))
                            if let instructions {
                                bodyText(instructions)
                            } else if request != nil {
                                ProgressView(Self.text("Reading Instructions…", "正在读取说明…")).controlSize(.small)
                            } else {
                                if let loadMessage { Text(loadMessage).font(.callout).foregroundStyle(.secondary) }
                                if readURL != nil {
                                    Button(Self.text("Read Teacher Instructions", "读取老师说明"), systemImage: "doc.text") {
                                        loadMessage = nil
                                        request = UUID()
                                    }
                                } else if loadMessage == nil {
                                    Text(Self.text("Teacher instructions were not synced.", "未同步到老师说明。"))
                                        .font(.callout).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    if !task.examScope.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(Self.text("Exam Scope", "考试范围")).font(.subheadline.weight(.semibold))
                        bodyText(task.examScope)
                    }
                    if !task.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(Self.text("My Notes", "个人笔记")).font(.subheadline.weight(.semibold))
                        bodyText(task.notes)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .frame(height: min(330, contentHeight > 0 ? contentHeight : 220))
            .defaultScrollAnchor(.top)
            if let openTask {
                Divider()
                Button(Self.text("Open Task Details", "查看完整任务"), systemImage: "arrow.right", action: openTask)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        #if os(macOS)
        .frame(width: 390)
        #else
        .frame(idealWidth: 390, maxWidth: 440)
        #endif
        .task(id: request) {
            guard let request, let readURL, let schoolHost else { return }
            let reader = ManageBacTaskInstructions()
            do {
                let text = try await reader.read(readURL, schoolHost: schoolHost)
                guard !Task.isCancelled, self.request == request else { return }
                fetchedInstructions = text
                if let text, !modelContext.hasChanges, !task.isDeleted, task.remoteInstructions == nil,
                   ManageBacTaskInstructions.destination(task.externalURLString, schoolHost: schoolHost) == readURL,
                   ManageBacConnectionStorage.load()?.schoolHost == schoolHost {
                    task.remoteInstructions = text
                    PlanoraTaskPersistence.save(modelContext)
                } else if text == nil {
                    loadMessage = Self.text("No readable instructions were found for this task.", "这条任务没有可读取的老师说明。")
                }
            } catch {
                guard !Task.isCancelled, self.request == request else { return }
                loadMessage = Self.text("Could not read the instructions. Check the school connection and try again.",
                                        "暂时读取不到说明，请检查学校连接后重试。")
            }
            self.request = nil
        }
    }

    private func metadata(_ label: String, _ date: Date) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "clock").foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Text(date, format: .dateTime.year().month().day().hour().minute())
                    .font(.callout.monospacedDigit())
            }
        }
    }

    private func bodyText(_ value: String) -> some View {
        Text(verbatim: value).font(.callout)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}

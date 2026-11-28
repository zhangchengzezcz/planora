#if os(macOS)
import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import AppKit

struct IntelligenceCreateView: View {
    @Bindable var store: PlanoraStore
    var onComplete: (() -> Void)?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var courses: [PlanoraCourse]
    @Query private var tasks: [PlanoraTask]
    @State private var source = ""
    @State private var proposals: [AIValidatedTask] = []
    @State private var operation: Task<Void, Never>?
    @State private var activity: Activity?
    @State private var errorMessage: String?
    @State private var hasPreview = false
    @State private var importsFile = false
    @State private var showsModels = false
    @State private var summary = ""
    @FocusState private var focusesSource: Bool
    private var t: (String, String) -> String { IntelligenceSettingsView.title }
    private var isBusy: Bool { activity != nil }
    private var canReadSource: Bool {
        !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && source.utf8.count <= 12_000
    }
    private enum Activity { case importing, extracting, summarizing }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if !hasPreview {
                    Section(t("Notice", "通知原文")) {
                        ZStack(alignment: .topLeading) {
                            TextEditor(text: $source)
                                .font(.body).focused($focusesSource)
                                .frame(minHeight: 250)
                                .disabled(isBusy)
                                .accessibilityLabel(t("Notice Text", "通知文本"))
                            if source.isEmpty {
                                Text(t("Paste a notice or write a task…", "粘贴通知或输入任务…"))
                                    .foregroundStyle(Color(nsColor: .placeholderTextColor))
                                    .padding(.top, 1).padding(.leading, 5)
                                    .allowsHitTesting(false).accessibilityHidden(true)
                            }
                        }
                        HStack(spacing: 10) {
                            Button(t("Import…", "导入…"), systemImage: "doc.badge.plus") { importsFile = true }
                                .disabled(isBusy)
                            Button(t("Paste", "粘贴"), systemImage: "document.on.clipboard") { paste() }
                                .disabled(isBusy)
                            Spacer()
                            if !source.isEmpty {
                                Button { source = ""; focusesSource = true } label: { Image(systemName: "xmark.circle") }
                                    .help(t("Clear Notice", "清空通知"))
                                    .accessibilityLabel(t("Clear Notice", "清空通知"))
                                    .disabled(isBusy)
                            }
                        }
                        if source.utf8.count > 12_000 {
                            IntelligenceFeedback(message: t("This notice is too long. Shorten it before continuing.", "通知太长，请缩短后继续。"))
                        }
                    }
                    if !summary.isEmpty {
                        Section(t("Summary", "摘要")) { Text(summary).textSelection(.enabled) }
                    }
                } else if proposals.isEmpty {
                    Section {
                        ContentUnavailableView(t("No Tasks Found", "未发现任务"), systemImage: "tray")
                            .frame(maxWidth: .infinity, minHeight: 180)
                    }
                } else {
                    Section(t("Review Before Creating", "核对后创建")) {
                        LabeledContent(t("Selected Tasks", "已选任务"), value: "\(includedCount) / \(proposals.count)")
                        let reviewCount = proposals.filter { $0.isIncluded && $0.needsReview && !$0.isReviewed }.count
                        if reviewCount > 0 {
                            IntelligenceFeedback(message: t("Tasks awaiting review: \(reviewCount)", "待核对任务：\(reviewCount)"))
                        }
                    }
                    ForEach($proposals) { $proposal in
                        Section(proposal.title.isEmpty ? t("Task Draft", "任务草稿") : proposal.title) {
                            Toggle(t("Include Task", "包含此任务"), isOn: $proposal.isIncluded)
                            if proposal.isIncluded {
                            TextField(t("Title", "标题"), text: $proposal.title)
                            Picker(t("Subject", "科目"), selection: $proposal.subject) {
                                Text(t("Choose Subject", "选择科目")).tag("")
                                ForEach(subjectOptions, id: \.self) { Text(PlanoraFormat.subjectDisplayName($0)).tag($0) }
                            }
                            Picker(t("Type", "类型"), selection: Binding(get: { proposal.type }, set: {
                                proposal.type = $0
                                if $0 != TaskType.custom.rawValue { proposal.customTypeName = nil }
                                proposal.isReviewed = false
                            })) {
                                ForEach(TaskType.allCases) { type in Text(type.title).tag(type.rawValue) }
                            }
                            if proposal.type == TaskType.custom.rawValue {
                                TextField(t("Custom Type Name", "自定义类型名称"), text: Binding(
                                    get: { proposal.customTypeName ?? "" }, set: {
                                        proposal.customTypeName = String($0.prefix(48))
                                        proposal.needsReview = true
                                        proposal.isReviewed = false
                                    }))
                            }
                            Picker(t("Priority", "优先级"), selection: Binding(get: { proposal.priority }, set: {
                                proposal.priority = $0; proposal.priorityWasSelected = true
                            })) {
                                ForEach(TaskPriority.allCases) { priority in Text(priority.title).tag(priority.rawValue) }
                            }
                            Stepper(t("Estimated Minutes", "预计分钟") + ": \(proposal.estimatedMinutes)",
                                    value: $proposal.estimatedMinutes, in: 0...1_440, step: 5)
                            Toggle(t("Has Deadline", "有截止日期"), isOn: Binding(
                                get: { proposal.deadline != nil },
                                set: { proposal.deadline = $0 ? Date() : nil }))
                            if proposal.deadline != nil {
                                DatePicker(t("Deadline", "截止日期"), selection: Binding(
                                    get: { proposal.deadline ?? Date() }, set: { proposal.deadline = $0 }))
                            }
                            if !proposal.deadlineText.isEmpty {
                                LabeledContent(t("Original Date", "日期原文"), value: proposal.deadlineText)
                            }
                            TextField(t("Requirements", "要求"), text: $proposal.requirements, axis: .vertical).lineLimit(2...6)
                            ForEach(proposal.warnings, id: \.self) { warning in
                                IntelligenceFeedback(message: warning)
                            }
                            if proposal.needsReview {
                                Toggle(t("I Have Reviewed These Fields", "我已核对以上内容"), isOn: $proposal.isReviewed)
                            }
                            }
                        }
                    }
                }
                if let errorMessage { Section { IntelligenceFeedback(message: errorMessage, isError: true) } }
            }
            .formStyle(.grouped)
            IntelligenceSheetActions {
                Button(t("Local Model…", "本地模型…"), systemImage: "cpu") { showsModels = true }
                    .disabled(isBusy)
            } trailing: {
                if let activity {
                    IntelligenceActivityRow(title: activityTitle(activity), cancel: cancel)
                } else if hasPreview {
                    Button(t("Edit Notice", "编辑通知")) { hasPreview = false; errorMessage = nil; focusesSource = true }
                    if !proposals.isEmpty {
                        Button(t("Create Selected Tasks", "创建选中任务")) { apply() }
                            .buttonStyle(.borderedProminent).disabled(!canApply).keyboardShortcut(.defaultAction)
                    }
                } else {
                    Button(t("Summarize", "摘要"), systemImage: "text.alignleft") { summarize() }
                        .disabled(!canReadSource)
                    Button(t("Extract Tasks", "提取任务"), systemImage: "sparkles") { extract() }
                        .buttonStyle(.borderedProminent).disabled(!canReadSource)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .navigationTitle(t("Add with Intelligence", "智能添加"))
        .planoraDetailNavigationBar()
        .fileImporter(isPresented: $importsFile, allowedContentTypes: [.plainText, .pdf, .image]) { result in
            switch result {
            case .success(let url): importFile(url)
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError { errorMessage = error.localizedDescription }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard !isBusy, !hasPreview, let url = urls.first else { return false }
            importFile(url)
            return true
        }
        .sheet(isPresented: $showsModels) { IntelligenceModelSheet() }
        .onChange(of: source) { summary = ""; errorMessage = nil }
        .onDisappear { cancel() }
    }

    private var canApply: Bool {
        let included = proposals.filter(\.isIncluded)
        return !included.isEmpty && included.allSatisfy {
            !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.title.count <= 200
            && $0.subject.count <= 120 && $0.requirements.count <= 2_000 && (!$0.needsReview || $0.isReviewed)
        }
    }

    private var includedCount: Int { proposals.filter(\.isIncluded).count }
    private var subjectOptions: [String] {
        Array(Set(courses.filter { !$0.isArchived }.map(\.displayName) + store.selectedSubjectTitles)).sorted()
    }

    private func activityTitle(_ activity: Activity) -> String {
        switch activity {
        case .importing: t("Reading notice…", "正在读取通知…")
        case .extracting: t("Extracting tasks…", "正在提取任务…")
        case .summarizing: t("Summarizing…", "正在生成摘要…")
        }
    }

    private func cancel() { operation?.cancel() }

    private func importFile(_ url: URL) {
        guard !isBusy, !hasPreview else { return }
        activity = .importing
        errorMessage = nil
        operation = Task {
            defer { activity = nil; operation = nil }
            do { let text = try await AIInputImporter.read(url); try Task.checkCancellation(); source = text }
            catch { if !(error is CancellationError) { errorMessage = error.localizedDescription } }
        }
    }

    private func paste() {
        guard !isBusy, !hasPreview else { return }
        if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty {
            source += source.isEmpty ? text : "\n\n" + text
            focusesSource = true
            return
        }
        guard let image = NSImage(pasteboard: .general), let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff), let data = bitmap.representation(using: .png, properties: [:]) else {
            errorMessage = t("The clipboard contains no text or image.", "剪贴板中没有文本或图片。")
            return
        }
        activity = .importing
        errorMessage = nil
        operation = Task {
            defer { activity = nil; operation = nil }
            do { let text = try await AIInputImporter.readImage(data); try Task.checkCancellation(); source = text }
            catch { if !(error is CancellationError) { errorMessage = error.localizedDescription } }
        }
    }

    private func extract() {
        guard !isBusy, canReadSource else { return }
        errorMessage = nil
        activity = .extracting
        let subjects = subjectOptions
        let existing = Set(tasks.filter { !$0.isDeleted }.map { $0.title.lowercased() })
        operation = Task {
            defer { activity = nil; operation = nil }
            do {
                let value = try await PlanoraIntelligence.shared.extractTasks(source: source, subjects: subjects, existingTitles: existing)
                try Task.checkCancellation()
                proposals = value
                hasPreview = true
            } catch { if !(error is CancellationError) { errorMessage = error.localizedDescription } }
        }
    }

    private func summarize() {
        guard !isBusy, canReadSource else { return }
        activity = .summarizing
        errorMessage = nil
        operation = Task {
            defer { activity = nil; operation = nil }
            do {
                let value = try await PlanoraIntelligence.shared.summarize(source: source)
                try Task.checkCancellation()
                summary = value
            } catch { if !(error is CancellationError) { errorMessage = error.localizedDescription } }
        }
    }

    private func apply() {
        guard canApply else { return }
        do {
            try AIProposalPersistence.create(proposals.filter(\.isIncluded), courses: courses, container: modelContext.container)
            store.selectedTab = .home
            onComplete?()
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}
#endif

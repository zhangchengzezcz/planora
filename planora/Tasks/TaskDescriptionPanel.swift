import SwiftData
import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

struct TaskDescriptionPanel: View {
    let task: PlanoraTask
    @State private var copiedMarkdown = false
    @State private var isExportingMarkdown = false
    @State private var exportDocument = TaskMarkdownDocument()
    @State private var exportError: String?
    private let t = AILocalized.text

    static var title: String { String(localized: "Task Description") }

    var body: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Label(Self.title, systemImage: "text.alignleft")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)

                    Spacer(minLength: 8)

                    Button {
                        copyMarkdown()
                    } label: {
                        Label(
                            copiedMarkdown ? t("Copied MD", "已复制 MD") : t("Copy MD", "复制 MD"),
                            systemImage: copiedMarkdown ? "checkmark" : "doc.on.doc"
                        )
                        .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.borderless)
                    .help(t("Copy task details, DDL, and teacher instructions as Markdown", "复制任务详情、截止时间与老师原文为 Markdown"))

                    Button {
                        exportDocument = TaskMarkdownDocument(text: TaskMarkdownExporter.markdown(for: task))
                        isExportingMarkdown = true
                    } label: {
                        Label(t("Export .md", "导出 .md"), systemImage: "square.and.arrow.up")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.borderless)
                    .help(t("Export task as Markdown (.md)", "导出为 Markdown 文件 (.md)"))
                }

                if !task.detailText.isEmpty {
                    TaskDescriptionText(value: task.detailText)
                } else if task.externalSource != .manageBac {
                    Text("No task description.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if task.externalSource == .manageBac {
                    if !task.detailText.isEmpty { Divider() }
                    TaskTeacherInstructions(task: task).id(task.id)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fileExporter(
            isPresented: $isExportingMarkdown,
            document: exportDocument,
            contentType: TaskMarkdownDocument.markdownType,
            defaultFilename: TaskMarkdownExporter.suggestedFilename(for: task)
        ) { result in
            if case .failure(let error) = result {
                exportError = error.localizedDescription
            }
        }
        .alert(t("Export Failed", "导出失败"), isPresented: Binding(
            get: { exportError != nil },
            set: { if !$0 { exportError = nil } }
        )) {
            Button(String(localized: "OK"), role: .cancel) { exportError = nil }
        } message: {
            Text(exportError ?? "")
        }
    }

    private func copyMarkdown() {
        let md = TaskMarkdownExporter.markdown(for: task)
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(md, forType: .string)
        #elseif os(iOS)
        UIPasteboard.general.string = md
        #endif
        copiedMarkdown = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copiedMarkdown = false
        }
    }
}

struct TaskDescriptionText: View {
    let value: String

    var body: some View {
        Text(verbatim: value)
            .font(.subheadline)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct TaskTeacherInstructions: View {
    let task: PlanoraTask
    @Environment(\.modelContext) private var modelContext
    @State private var connection: ManageBacConnectionSnapshot?
    @State private var request: UUID?
    @State private var preview: String?
    @State private var message: String?

    private var instructions: String? { preview ?? task.remoteInstructions }

    private var destination: URL? {
        guard !task.isDeleted else { return nil }
        return ManageBacTaskInstructions.destination(task.externalURLString, schoolHost: connection?.schoolHost)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label("Teacher Instructions", systemImage: "building.columns")
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)

            if let instructions {
                TaskDescriptionText(value: instructions)
            } else if message == nil && request == nil {
                Group {
                    if connection == nil {
                        Text("Connect ManageBac on this device to read teacher instructions.")
                    } else if destination == nil {
                        Text("No readable ManageBac task link was synced.")
                    } else {
                        Text("Teacher instructions have not been read yet.")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }

            if let message {
                Text(verbatim: message).font(.callout).foregroundStyle(.secondary)
            }

            if request != nil {
                ProgressView("Reading Instructions…").controlSize(.small)
            } else if destination != nil {
                Button(
                    instructions == nil ? String(localized: "Read Teacher Instructions") : String(localized: "Refresh Teacher Instructions"),
                    systemImage: instructions == nil ? "doc.text" : "arrow.clockwise"
                ) {
                    message = nil
                    request = UUID()
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("task.readTeacherInstructions")
            }
        }
        .onAppear { connection = ManageBacConnectionStorage.load() }
        .onReceive(NotificationCenter.default.publisher(for: .manageBacConnectionDidChange)) { _ in
            let updated = ManageBacConnectionStorage.load()
            if connection?.belongsToSameConnection(as: updated) != true {
                preview = nil
                message = nil
                request = nil
            }
            connection = updated
        }
        .task(id: request) {
            guard let id = request else { return }
            defer { if request == id { request = nil } }
            guard let connection, let destination else { return }
            let cached = task.remoteInstructions
            do {
                let reader = ManageBacTaskInstructions()
                let text = try await reader.read(destination, schoolHost: connection.schoolHost)
                guard !Task.isCancelled, request == id, self.destination == destination,
                      connection.belongsToSameConnection(as: ManageBacConnectionStorage.load()) else { return }
                guard let text else {
                    message = String(localized: "No readable instructions were found for this task.")
                    return
                }
                guard task.remoteInstructions == cached else { return }
                preview = text
                guard !modelContext.hasChanges else {
                    message = String(localized: "Instructions are shown but not saved. Finish editing and refresh to save them.")
                    return
                }
                task.remoteInstructions = text
                task.remoteInstructionsCheckedAt = Date()
                if PlanoraTaskPersistence.save(modelContext) { preview = nil }
                else { message = String(localized: "Instructions are shown but could not be saved.") }
            } catch {
                guard !Task.isCancelled, request == id else { return }
                message = String(localized: "Could not read the instructions. Check the ManageBac connection and try again.")
            }
        }
    }
}

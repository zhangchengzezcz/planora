import Foundation
import SwiftUI
import UniformTypeIdentifiers

nonisolated struct TaskMarkdownDocument: FileDocument {
    static let markdownType = UTType(filenameExtension: "md") ?? .plainText
    static var readableContentTypes: [UTType] { [markdownType, .plainText] }
    static var writableContentTypes: [UTType] { [markdownType, .plainText] }

    var text: String

    init(text: String = "") {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.text = text
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

@MainActor
enum TaskMarkdownExporter {
    static func markdown(
        for task: PlanoraTask,
        locale: Locale = PlanoraLocalization.preferredLocale,
        calendar: Calendar = .current
    ) -> String {
        let isChinese = locale.language.languageCode?.identifier == "zh"
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.dateFormat = "yyyy-MM-dd HH:mm (EEE)"

        var lines: [String] = []
        lines.append("# \(task.title)")
        lines.append("")

        var metadata: [(String, String)] = []
        let subjectName = PlanoraFormat.subjectDisplayName(task.subject)
        if !subjectName.isEmpty {
            metadata.append((isChinese ? "科目" : "Subject", subjectName))
        }
        metadata.append((isChinese ? "类型" : "Type", task.typeTitle))
        metadata.append((isChinese ? "优先级" : "Priority", task.priorityDisplayTitle))

        if task.hasDeadline, let deadline = task.deadline {
            metadata.append((isChinese ? "截止时间 (DDL)" : "Deadline (DDL)", formatter.string(from: deadline)))
        }
        if let planned = task.plannedDate {
            metadata.append((isChinese ? "计划日期" : "Planned Date", formatter.string(from: planned)))
        }
        if task.estimatedMinutes > 0 {
            metadata.append((isChinese ? "预计用时" : "Estimated Time", "\(task.estimatedMinutes) min"))
        }
        let statusText: String
        if task.isCompleted {
            statusText = isChinese ? "已完成" : "Completed"
        } else {
            let pct = Int((task.progressFraction * 100).rounded())
            statusText = isChinese ? "进行中 (\(pct)%)" : "Active (\(pct)%)"
        }
        metadata.append((isChinese ? "状态" : "Status", statusText))

        if let grade = task.manageBacAssessmentSummary, !grade.isEmpty {
            metadata.append((isChinese ? "ManageBac 成绩" : "ManageBac Result", grade))
        }

        for (label, value) in metadata {
            lines.append("- **\(label)**: \(value)")
        }

        let detail = task.detailText
        if !detail.isEmpty {
            lines.append("")
            lines.append("## \(isChinese ? "任务详情" : "Task Description")")
            lines.append("")
            lines.append(detail)
        }

        let instructions = (task.remoteInstructions ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !instructions.isEmpty {
            lines.append("")
            lines.append("## \(isChinese ? "老师原文 / 任务要求" : "Teacher Instructions")")
            lines.append("")
            lines.append(instructions)
        }

        let scope = task.examScope.trimmingCharacters(in: .whitespacesAndNewlines)
        if !scope.isEmpty {
            lines.append("")
            lines.append("## \(isChinese ? "考试范围" : "Exam Scope")")
            lines.append("")
            lines.append(scope)
        }

        let notes = task.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notes.isEmpty {
            lines.append("")
            lines.append("## \(isChinese ? "个人笔记" : "Notes")")
            lines.append("")
            lines.append(notes)
        }

        return lines.joined(separator: "\n")
    }

    static func suggestedFilename(for task: PlanoraTask) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|\r\n\t")
        let sanitized = task.title
            .components(separatedBy: invalid)
            .joined(separator: " ")
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let base = sanitized.isEmpty ? "planora-task" : String(sanitized.prefix(64))
        return base
    }
}

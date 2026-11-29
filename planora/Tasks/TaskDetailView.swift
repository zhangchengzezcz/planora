import Foundation
import SwiftData
import SwiftUI

struct TaskDetailView: View {
    @Bindable var store: PlanoraStore
    @Bindable var task: PlanoraTask

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \PlanoraCourse.displayName) private var courses: [PlanoraCourse]
    @Query(sort: \PlanoraUnit.title) private var units: [PlanoraUnit]
    @Query(sort: \PlanoraTopic.title) private var topics: [PlanoraTopic]
    @State private var isShowingDeleteConfirmation = false
    @State private var isShowingEditor = false
    @State private var isShowingIncompleteSubtasksConfirmation = false
    @State private var operationError: String?
    @State private var presentedCourse: PlanoraCourse?
    #if os(macOS)
    @Environment(\.macUnifiedTaskToolbar) private var macUnifiedTaskToolbar
    #endif

    private var ownsTaskToolbar: Bool {
        #if os(macOS)
        !macUnifiedTaskToolbar
        #else
        true
        #endif
    }

    private var pinToolbarPlacement: ToolbarItemPlacement {
        #if os(macOS)
        .principal
        #else
        .secondaryAction
        #endif
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 18) {
                detailHeader
                ManageBacTaskResultPanel(task: task)
                overviewPanel

                if task.tracksProgress {
                    progressPanel
                }

                TaskSubtasksPanel(task: task)
                TaskAcademicPlanningPanel(task: task, topics: topics)
                TaskResourcesPanel(task: task)
                if let instructions = task.remoteInstructions, task.externalSource == .manageBac {
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 10) {
                            Label(CalendarTaskDetails.text("Teacher Instructions", "老师说明"), systemImage: "doc.text")
                                .font(.headline)
                            Text(verbatim: instructions).font(.subheadline)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                notesPanel
                if task.isDeleted {
                    recentlyDeletedActions
                } else {
                    completionButton
                    archiveButton
                    deleteButton
                }
            }
            #if os(macOS)
            .frame(maxWidth: 860)
            .frame(maxWidth: .infinity, alignment: .top)
            #endif
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .contentMargins(.horizontal, PlanoraTheme.pageHorizontalPadding, for: .scrollContent)
        .navigationTitle(String(localized: "Task Details"))
        .planoraDetailNavigationBar()
        .background(PlanoraBackground())
        .onAppear {
            let previousTimeline = task.timelineData
            task.ensureTimeline()
            if task.timelineData != previousTimeline {
                PlanoraTaskPersistence.save(modelContext)
            }
        }
        .toolbar {
            if !task.isDeleted && ownsTaskToolbar {
                ToolbarItem(placement: pinToolbarPlacement) {
                Button {
                    task.isPinned.toggle()
                    PlanoraTaskPersistence.saveAndSynchronize(task, in: modelContext)
                } label: {
                    Label(
                        task.isPinned ? String(localized: "Unpin Task") : String(localized: "Pin Task"),
                        systemImage: task.isPinned ? "pin.slash" : "pin"
                    )
                }
                }
                ToolbarItem(placement: .primaryAction) {
                #if os(macOS)
                Button(String(localized: "Edit")) { isShowingEditor = true }
                #else
                NavigationLink {
                    EditTaskView(store: store, task: task)
                } label: {
                    Label(String(localized: "Edit"), systemImage: "pencil")
                }
                .accessibilityIdentifier("task.edit")
                #endif
                }
            }
        }
        #if os(macOS)
        .preference(key: MacActiveTaskPreference.self, value: task.id)
        .sheet(item: $presentedCourse) { course in
            NavigationStack {
                ManageBacCourseDetailView(store: store, course: course)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(String(localized: "Done")) { presentedCourse = nil }
                        }
                    }
            }
            .frame(minWidth: 480, idealWidth: 720, minHeight: 420, idealHeight: 720)
        }
        .sheet(isPresented: $isShowingEditor) {
            NavigationStack {
                EditTaskView(store: store, task: task)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(String(localized: "Cancel")) { isShowingEditor = false }
                        }
                    }
            }
            .frame(minWidth: 380, idealWidth: 640, minHeight: 420, idealHeight: 720)
        }
        #endif
        .confirmationDialog(
            task.isRecurring ? String(localized: "Delete Repeating Task") : String(localized: "Delete Task?"),
            isPresented: $isShowingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            if task.isRecurring {
                Button(String(localized: "Delete This Occurrence"), role: .destructive) {
                    delete(scope: .occurrence)
                }
                Button(String(localized: "Delete This and Future"), role: .destructive) {
                    delete(scope: .future)
                }
                Button(String(localized: "Delete Entire Series"), role: .destructive) {
                    delete(scope: .entireSeries)
                }
            } else {
                Button(String(localized: "Delete"), role: .destructive) {
                    delete(scope: .occurrence)
                }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(PlanoraLocalization.format(String(localized: "delete_task_confirmation_format"), task.title))
        }
        .alert(String(localized: "Unable to Delete Task"), isPresented: Binding(
            get: { operationError != nil }, set: { if !$0 { operationError = nil } }
        )) {
            Button(String(localized: "OK"), role: .cancel) { operationError = nil }
        } message: {
            Text(operationError ?? "")
        }
    }

    private var detailHeader: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: task.type.symbol)
                .font(.title2.weight(.bold))
                .foregroundStyle(task.type.tint)
                .frame(width: 54, height: 54)
                .background(task.type.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                Text(task.title)
                    #if os(macOS)
                    .font(.system(size: 24, weight: .bold))
                    #else
                    .font(.system(size: 30, weight: .bold))
                    #endif
                    .foregroundStyle(Color.planoraInk)
                    .fixedSize(horizontal: false, vertical: true)

                Text(PlanoraFormat.subjectDisplayName(task.subject))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            PriorityPill(priority: task.displayPriority)
                .accessibilityLabel(task.priorityDisplayTitle)
        }
    }

    private var overviewPanel: some View {
        GlassPanel {
            VStack(spacing: 0) {
                DetailRow(icon: "square.grid.2x2.fill", title: String(localized: "Type"), value: task.typeTitle, tint: task.type.tint)
                if let course = courses.first(where: { $0.id == task.courseID }) {
                    Divider().padding(.leading, 50)
                    #if os(macOS)
                    Button { presentedCourse = course } label: {
                        DetailRow(icon: "book.pages.fill", title: String(localized: "ManageBac Course"), value: course.displayName, tint: .planoraBlue, showsChevron: true)
                    }
                    .buttonStyle(.plain)
                    #else
                    NavigationLink {
                        ManageBacCourseDetailView(store: store, course: course)
                    } label: {
                        DetailRow(icon: "book.pages.fill", title: String(localized: "ManageBac Course"), value: course.displayName, tint: .planoraBlue, showsChevron: true)
                    }
                    .buttonStyle(.plain)
                    #endif
                }
                if let unit = units.first(where: { $0.id == task.unitID }) {
                    Divider().padding(.leading, 50)
                    DetailRow(icon: "square.stack.3d.up.fill", title: String(localized: "Unit"), value: unit.title, tint: .planoraGreen)
                }
                Divider().padding(.leading, 50)
                DetailRow(icon: "calendar", title: String(localized: "Deadline"), value: deadlineText, tint: task.type.tint)
                Divider().padding(.leading, 50)
                DetailRow(icon: "calendar.badge.clock", title: String(localized: "Planned Date"), value: plannedDateText, tint: .planoraDeepGreen)
                Divider().padding(.leading, 50)
                DetailRow(icon: "repeat", title: String(localized: "Repeat"), value: task.recurrenceSummary, tint: .planoraBlue)
                Divider().padding(.leading, 50)
                #if os(macOS)
                if task.isDeleted {
                    DetailRow(icon: "flag.fill", title: String(localized: "Priority"), value: task.priorityDisplayTitle, tint: task.displayPriority.tint)
                } else {
                    IntelligencePriorityControl(task: task)
                }
                #else
                DetailRow(icon: "flag.fill", title: String(localized: "Priority"), value: task.priorityDisplayTitle, tint: task.displayPriority.tint)
                #endif
                Divider().padding(.leading, 50)
                DetailRow(
                    icon: "hourglass",
                    title: String(localized: "Estimated Time"),
                    value: PlanoraDurationFormatter.text(minutes: task.estimatedMinutes),
                    tint: .planoraAmber
                )
                if task.isManageBacTask {
                    if task.isManageBacCompleted {
                        Divider().padding(.leading, 50)
                        DetailRow(icon: "checkmark.seal", title: "ManageBac",
                                  value: String(localized: "Completed"), tint: .planoraGreen)
                    }
                    if let assessment = task.manageBacAssessmentSummary {
                        Divider().padding(.leading, 50)
                        DetailRow(
                            icon: "chart.bar.doc.horizontal.fill",
                            title: String(localized: "ManageBac Result"),
                            value: assessment,
                            tint: .planoraGreen
                        )
                    }
                    Divider().padding(.leading, 50)
                    manageBacSourceRow
                }
                Divider().padding(.leading, 50)
                NavigationLink {
                    TaskReminderEditorView(task: task)
                } label: {
                    DetailRow(
                        icon: "bell.badge.fill",
                        title: String(localized: "Reminders"),
                        value: task.reminderSummary,
                        tint: .planoraAmber,
                        showsChevron: true
                    )
                }
                .buttonStyle(.plain)
                Divider().padding(.leading, 50)
                DetailRow(icon: "clock.fill", title: String(localized: "Created"), value: PlanoraFormat.monthDay(task.createdDate), tint: .planoraDeepGreen)
                if let completedDate = task.completedDate {
                    Divider().padding(.leading, 50)
                    DetailRow(icon: "checkmark.circle.fill", title: String(localized: "Completed"), value: completedDate.formatted(date: .long, time: .shortened), tint: .planoraGreen)
                }
                if let deletedDate = task.deletedDate {
                    Divider().padding(.leading, 50)
                    DetailRow(icon: "trash.fill", title: String(localized: "Deleted"), value: deletedDate.formatted(date: .long, time: .shortened), tint: .red)
                }
            }
        }
    }

    @ViewBuilder
    private var manageBacSourceRow: some View {
        if let urlString = task.externalURLString, let url = URL(string: urlString) {
            Link(destination: url) {
                DetailRow(
                    icon: "building.columns.fill",
                    title: String(localized: "Source"),
                    value: String(localized: "Open in ManageBac"),
                    tint: .planoraBlue,
                    showsChevron: true
                )
            }
            .buttonStyle(.plain)
        } else {
            DetailRow(
                icon: "building.columns.fill",
                title: String(localized: "Source"),
                value: "ManageBac",
                tint: .planoraBlue
            )
        }
    }

    private var progressPanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(localized: "Learning Progress"))
                            .font(.headline.weight(.bold))
                            .foregroundStyle(Color.planoraInk)

                        Text(task.progressState.label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Text(task.progressState.valueText)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(task.type.tint)

                    if task.progressState.kind == .stage {
                        NavigationLink {
                            TimelineEditorView(task: task)
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(task.type.tint)
                                .frame(width: 34, height: 34)
                                .background(task.type.tint.opacity(0.12), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(String(localized: "Edit Timeline"))
                        .help(String(localized: "Edit Timeline"))
                    }
                }

                if let progress = task.progressState.percentageValue {
                    ProgressView(value: progress)
                        .tint(task.type.tint)
                } else {
                    ProgressView(value: task.progressFraction)
                        .tint(task.type.tint)

                    stageTrack
                }
            }
        }
    }

    private var stageTrack: some View {
        let milestones = task.timeline

        return VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(milestones.enumerated()), id: \.element.id) { index, milestone in
                Button {
                    task.toggleMilestone(id: milestone.id)
                    PlanoraTaskPersistence.saveAndSynchronize(task, in: modelContext)
                } label: {
                    TimelineMilestoneRow(
                        milestone: milestone,
                        isCurrent: !milestone.isCompleted && milestones.firstIndex(where: { !$0.isCompleted }) == index,
                        isLast: index == milestones.count - 1,
                        tint: task.type.tint
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var notesPanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 10) {
                Label(String(localized: "Notes"), systemImage: "note.text")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Color.planoraInk)

                Text(task.notes.isEmpty ? String(localized: "No Notes") : task.notes)
                    .font(.subheadline)
                    .foregroundStyle(task.notes.isEmpty ? .secondary : Color.planoraInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var completionButton: some View {
        PlanoraPrimaryButton(
            title: task.isCompleted ? String(localized: "Mark Incomplete") : String(localized: "Mark Complete"),
            systemImage: task.isCompleted ? "arrow.uturn.backward" : "checkmark.circle.fill"
        ) {
            isShowingIncompleteSubtasksConfirmation = true
        }
        .alert(
            task.isCompleted ? String(localized: "Mark Incomplete") : String(localized: "Mark Complete"),
            isPresented: $isShowingIncompleteSubtasksConfirmation,
            presenting: task
        ) { _ in
            Button(task.isCompleted ? String(localized: "Mark Incomplete") : String(localized: "Mark Complete")) { toggleCompletion() }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: { _ in
            Text(task.title)
            if !task.isCompleted && task.subtasks.contains(where: { !$0.isCompleted }) {
                Text(String(localized: "Completing this task will also mark every subtask as complete."))
            }
        }
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            isShowingDeleteConfirmation = true
        } label: {
            Label(String(localized: "Delete Task"), systemImage: "trash")
                .font(.headline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 50)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.red)
    }

    private var archiveButton: some View {
        Button {
            task.archivedDate = task.isArchived ? nil : Date()
            PlanoraTaskPersistence.saveAndSynchronize(task, in: modelContext)
        } label: {
            Label(
                task.isArchived ? String(localized: "Restore from Archive") : String(localized: "Archive"),
                systemImage: task.isArchived ? "tray.and.arrow.up" : "archivebox"
            )
            .font(.headline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(Color.planoraInk)
            .glassEffect(.regular.tint(Color.planoraAmber.opacity(0.22)).interactive(), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var recentlyDeletedActions: some View {
        VStack(spacing: 12) {
            PlanoraPrimaryButton(title: String(localized: "Restore Task"), systemImage: "arrow.uturn.backward") {
                PlanoraTaskOperations.restoreFromRecentlyDeleted([task], modelContext: modelContext)
                dismiss()
            }
            Button(role: .destructive) {
                withRelatedTasks { tasks in
                    PlanoraTaskOperations.permanentlyDelete([task], allTasks: tasks, modelContext: modelContext)
                    dismiss()
                }
            } label: {
                Label(String(localized: "Delete Permanently"), systemImage: "trash.fill")
                    .font(.headline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.plain)
        }
    }

    private var deadlineText: String {
        guard task.hasDeadline, let deadline = task.deadline else {
            return String(localized: "No deadline")
        }

        return deadline.formatted(date: .long, time: .omitted)
    }

    private var plannedDateText: String {
        task.plannedDate?.formatted(date: .long, time: .omitted) ?? String(localized: "Not Planned")
    }

    private func delete(scope: RecurrenceEditScope) {
        withRelatedTasks { allTasks in
        PlanoraTaskOperations.delete(
            task,
            scope: scope,
            allTasks: allTasks,
            modelContext: modelContext,
            store: store
        )
        dismiss()
        }
    }

    // Related tasks are needed only for explicit deletion, not every detail presentation.
    private func withRelatedTasks(_ action: ([PlanoraTask]) -> Void) {
        do {
            action(try modelContext.fetch(FetchDescriptor<PlanoraTask>()))
        } catch {
            operationError = error.localizedDescription
        }
    }

    private func toggleCompletion() {
        task.setCompleted(!task.isCompleted)
        PlanoraTaskPersistence.saveAndSynchronize(task, in: modelContext)
    }
}

struct TaskCompletionButton: View {
    @Bindable var task: PlanoraTask
    var expandsHitArea = false
    @Environment(\.modelContext) private var modelContext
    @State private var taskPendingCompletion: PlanoraTask?

    var body: some View {
        Button {
            taskPendingCompletion = task
        } label: {
            if expandsHitArea {
                completionIndicator
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            } else {
                completionIndicator
                    .frame(width: 36, height: 36)
                    .contentShape(Circle())
            }
        }
        .buttonStyle(.plain)
        .disabled(task.isDeleted)
        .taskCompletionConfirmation(task: $taskPendingCompletion)
        .accessibilityLabel(task.isCompleted ? String(localized: "Mark Incomplete") : String(localized: "Mark Complete"))
    }

    private var completionIndicator: some View {
        Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
            .font(.title3.weight(.semibold))
            .foregroundStyle(task.isCompleted ? Color.planoraGreen : Color.gray)
    }
}

extension View {
    func taskCompletionConfirmation(task: Binding<PlanoraTask?>) -> some View {
        modifier(TaskCompletionConfirmation(task: task))
    }
}

private struct TaskCompletionConfirmation: ViewModifier {
    @Binding var task: PlanoraTask?
    @Environment(\.modelContext) private var modelContext

    func body(content: Content) -> some View {
        content.alert(
            task?.isCompleted == true ? String(localized: "Mark Incomplete") : String(localized: "Mark Complete"),
            isPresented: Binding(get: { task != nil }, set: { if !$0 { task = nil } }),
            presenting: task
        ) { target in
            Button(String(localized: "Cancel"), role: .cancel) { task = nil }
            Button(target.isCompleted ? String(localized: "Mark Incomplete") : String(localized: "Mark Complete")) {
                guard !target.isDeleted else { return }
                target.setCompleted(!target.isCompleted)
                PlanoraTaskPersistence.saveAndSynchronize(target, in: modelContext)
                task = nil
            }
        } message: { target in
            Text(target.title)
            if !target.isCompleted && target.subtasks.contains(where: { !$0.isCompleted }) {
                Text(String(localized: "Completing this task will also mark every subtask as complete."))
            }
        }
    }
}

private struct TimelineMilestoneRow: View {
    let milestone: AcademicMilestone
    let isCurrent: Bool
    let isLast: Bool
    let tint: Color

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Image(systemName: milestone.isCompleted ? "checkmark.circle.fill" : isCurrent ? "circle.inset.filled" : "circle")
                    .font(.headline)
                    .foregroundStyle(milestone.isCompleted || isCurrent ? tint : Color.gray)

                if !isLast {
                    Rectangle()
                        .fill(milestone.isCompleted ? tint.opacity(0.55) : Color.gray.opacity(0.22))
                        .frame(width: 2, height: 28)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(milestone.localizedTitle)
                    .font(.subheadline.weight(isCurrent ? .bold : .semibold))
                    .foregroundStyle(milestone.isCompleted || isCurrent ? Color.planoraInk : .secondary)

                if let targetDate = milestone.targetDate {
                    Text(PlanoraFormat.monthDay(targetDate))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isCurrent ? tint : .secondary)
                }
            }
            .padding(.bottom, isLast ? 0 : 8)

            Spacer()
        }
        .contentShape(Rectangle())
    }
}

private struct TimelineEditorView: View {
    @Bindable var task: PlanoraTask

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var milestones: [AcademicMilestone]

    init(task: PlanoraTask) {
        self.task = task
        _milestones = State(initialValue: task.timeline)
    }

    private var canSave: Bool {
        !milestones.isEmpty
            && milestones.allSatisfy { !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            && datesFollowTimelineOrder
    }

    private var datesFollowTimelineOrder: Bool {
        let dates = milestones.compactMap(\.targetDate)
        return zip(dates, dates.dropFirst()).allSatisfy { $0 <= $1 }
    }

    private var allowedDateRange: ClosedRange<Date> {
        let proposedEnd = task.deadline
            ?? Calendar.current.date(byAdding: .year, value: 10, to: Date())
            ?? Date.distantFuture
        return min(task.createdDate, proposedEnd)...max(task.createdDate, proposedEnd)
    }

    var body: some View {
        Form {
            Section {
                ForEach($milestones) { $milestone in
                    MilestoneEditorRow(
                        milestone: $milestone,
                        allowedDateRange: allowedDateRange,
                        fallbackDate: task.deadline ?? Date()
                    )
                }
                .onDelete(perform: deleteMilestones)
                .onMove(perform: moveMilestones)
            } header: {
                Text(String(localized: "Milestones"))
            } footer: {
                if !datesFollowTimelineOrder {
                    Text(String(localized: "Milestone dates must follow the timeline order."))
                        .foregroundStyle(.red)
                } else {
                    Text(String(localized: "Reorder milestones as needed. Completion stays synchronized with task progress."))
                }
            }

            Section {
                Button(action: addMilestone) {
                    Label(String(localized: "Add Milestone"), systemImage: "plus.circle.fill")
                        .foregroundStyle(task.type.tint)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PlanoraBackground())
        .navigationTitle(String(localized: "Edit Timeline"))
        .planoraDetailNavigationBar()
        .toolbar {
#if os(iOS)
            ToolbarItem(placement: .topBarLeading) {
                EditButton()
            }
#endif

            ToolbarItem(placement: .confirmationAction) {
                Button(String(localized: "Save"), action: saveTimeline)
                    .fontWeight(.semibold)
                    .disabled(!canSave)
            }
        }
    }

    private func addMilestone() {
        let fallbackDate = milestones.last?.targetDate
            ?? task.deadline
            ?? Date()
        let clampedDate = min(max(fallbackDate, allowedDateRange.lowerBound), allowedDateRange.upperBound)

        milestones.append(
            AcademicMilestone(
                title: String(localized: "New Milestone"),
                targetDate: task.hasDeadline ? clampedDate : nil
            )
        )
    }

    private func deleteMilestones(at offsets: IndexSet) {
        guard milestones.count - offsets.count > 0 else { return }
        milestones.remove(atOffsets: offsets)
    }

    private func moveMilestones(from source: IndexSet, to destination: Int) {
        milestones.move(fromOffsets: source, toOffset: destination)
    }

    private func saveTimeline() {
        guard canSave else { return }

        let completedCount = milestones.filter(\.isCompleted).count
        let cleanedMilestones = milestones.enumerated().map { index, milestone in
            var cleaned = milestone
            cleaned.title = milestone.title.trimmingCharacters(in: .whitespacesAndNewlines)
            cleaned.isCompleted = index < completedCount
            return cleaned
        }

        task.replaceTimeline(with: cleanedMilestones)
        PlanoraTaskPersistence.saveAndSynchronize(task, in: modelContext)
        dismiss()
    }
}

private struct MilestoneEditorRow: View {
    @Binding var milestone: AcademicMilestone
    let allowedDateRange: ClosedRange<Date>
    let fallbackDate: Date

    private var hasTargetDate: Binding<Bool> {
        Binding(
            get: { milestone.targetDate != nil },
            set: { hasDate in
                milestone.targetDate = hasDate ? clampedFallbackDate : nil
            }
        )
    }

    private var targetDate: Binding<Date> {
        Binding(
            get: { milestone.targetDate ?? clampedFallbackDate },
            set: { milestone.targetDate = $0 }
        )
    }

    private var clampedFallbackDate: Date {
        min(max(fallbackDate, allowedDateRange.lowerBound), allowedDateRange.upperBound)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: milestone.isCompleted ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(milestone.isCompleted ? Color.planoraGreen : .secondary)

                TextField(String(localized: "Milestone Name"), text: $milestone.title)
                    .font(.headline)
            }

            Toggle(String(localized: "Target Date"), isOn: hasTargetDate)
                .tint(Color.planoraDeepGreen)

            if milestone.targetDate != nil {
                DatePicker(
                    String(localized: "Date"),
                    selection: targetDate,
                    in: allowedDateRange,
                    displayedComponents: .date
                )
            }
        }
        .padding(.vertical, 6)
    }
}

struct PriorityPill: View {
    let priority: TaskPriority

    var body: some View {
        Label(priority.title, systemImage: priority.symbol)
            .font(.caption.weight(.bold))
            .foregroundStyle(priority.tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(priority.tint.opacity(0.12), in: Capsule())
    }
}

private struct DetailRow: View {
    let icon: String
    let title: String
    let value: String
    let tint: Color
    var showsChevron = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.headline)
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.planoraInk)

            Spacer(minLength: 12)

            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)

            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 12)
    }
}

struct EditTaskView: View {
    @Bindable var store: PlanoraStore
    @Bindable var task: PlanoraTask

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \PlanoraTask.createdDate) private var allTasks: [PlanoraTask]
    @Query(sort: \PlanoraCourse.displayName) private var courses: [PlanoraCourse]
    @Query(sort: \PlanoraUnit.title) private var units: [PlanoraUnit]
    @Query(sort: \PlanoraTopic.title) private var topics: [PlanoraTopic]
    @State private var title: String
    @State private var selectedSubject: String
    @State private var selectedCourseID: UUID?
    @State private var selectedUnitID: UUID?
    @State private var selectedType: TaskType
    @State private var customTypeName: String
    @State private var hasDeadline: Bool
    @State private var deadline: Date
    @State private var hasPlannedDate: Bool
    @State private var plannedDate: Date
    @State private var priority: TaskPriority
    @State private var priorityWasSelected = false
    @State private var estimatedMinutes: Int
    @State private var selectedTopicIDs: Set<UUID>
    @State private var examScope: String
    @State private var targetScore: Double?
    @State private var pastPaperTarget: Int
    @State private var pastPapersCompleted: Int
    @State private var tracksProgress: Bool
    @State private var progressKind: ProgressKind
    @State private var percentageProgress: Double
    @State private var stageName: String
    @State private var notes: String
    @State private var reminders: [TaskReminder]
    @State private var recurrenceRule: TaskRecurrenceRule?
    @State private var isShowingSeriesScope = false

    init(store: PlanoraStore, task: PlanoraTask) {
        self.store = store
        self.task = task
        _title = State(initialValue: task.title)
        _selectedSubject = State(initialValue: task.subject)
        _selectedCourseID = State(initialValue: task.courseID)
        _selectedUnitID = State(initialValue: task.unitID)
        _selectedType = State(initialValue: task.type)
        _customTypeName = State(initialValue: task.customTypeName ?? "")
        _hasDeadline = State(initialValue: task.hasDeadline)
        _deadline = State(initialValue: task.deadline ?? Date())
        _hasPlannedDate = State(initialValue: task.plannedDate != nil)
        _plannedDate = State(initialValue: task.plannedDate ?? Date())
        _priority = State(initialValue: task.priority)
        _estimatedMinutes = State(initialValue: task.estimatedMinutes)
        _selectedTopicIDs = State(initialValue: Set(task.topicIDs))
        _examScope = State(initialValue: task.examScope)
        _targetScore = State(initialValue: task.targetScore)
        _pastPaperTarget = State(initialValue: task.pastPaperTarget)
        _pastPapersCompleted = State(initialValue: task.pastPapersCompleted)
        _tracksProgress = State(initialValue: task.tracksProgress)
        _progressKind = State(initialValue: task.progressState.kind)
        _percentageProgress = State(initialValue: task.progressState.percentageValue ?? 0)
        _stageName = State(initialValue: task.progressState.stageValue ?? task.type.defaultStage)
        _notes = State(initialValue: task.notes)
        _reminders = State(initialValue: task.reminders)
        _recurrenceRule = State(initialValue: task.recurrenceRule)
    }

    private var typeOptions: [TaskType] {
        let available = TaskType.availableTypes(for: store.curriculum, selectedSubjects: store.selectedSubjectTitles)
        return available.contains(selectedType) ? available : [selectedType] + available
    }

    private var subjectOptions: [String] {
        let available = selectedType.subjectOptions(
            for: store.curriculum,
            selectedSubjects: store.selectedSubjectTitles,
            selectedExtraLearning: store.selectedExtraLearningTitles
        )
        return available.contains(selectedSubject) ? available : [selectedSubject] + available
    }

    private var stageOptions: [String] {
        if selectedType == task.type,
           task.progressState.kind == .stage,
           !task.timeline.isEmpty {
            return task.timeline.map(\.title)
        }

        return selectedType.stageOptions
    }

    private var selectedCourse: PlanoraCourse? {
        courses.first { $0.id == selectedCourseID && !$0.isArchived }
    }

    private var availableUnits: [PlanoraUnit] {
        guard let selectedCourseID else { return [] }
        return units.filter { $0.courseID == selectedCourseID && !$0.isArchived }
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !selectedSubject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Form {
            Section(String(localized: "Details")) {
                TextField(String(localized: "Title"), text: $title)

                Picker(String(localized: "Type"), selection: $selectedType) {
                    ForEach(typeOptions) { type in
                        Label(type.title, systemImage: type.symbol).tag(type)
                    }
                }
                if selectedType == .custom {
                    TextField(PlanoraLocalization.preferredLocale.language.languageCode?.identifier == "zh"
                        ? "自定义类型名称" : "Custom Type Name", text: $customTypeName)
                }

                Picker(String(localized: "Subject"), selection: $selectedSubject) {
                    ForEach(subjectOptions, id: \.self) { subject in
                        Text(PlanoraFormat.subjectDisplayName(subject)).tag(subject)
                    }
                }

                if let selectedCourse {
                    LabeledContent(String(localized: "ManageBac Course"), value: selectedCourse.displayName)
                    if !availableUnits.isEmpty {
                        Picker(String(localized: "Unit"), selection: $selectedUnitID) {
                            Text(String(localized: "No Unit")).tag(nil as UUID?)
                            ForEach(availableUnits) { unit in
                                Text(unit.title).tag(Optional(unit.id))
                            }
                        }
                    }
                }
            }

            Section(String(localized: "Schedule")) {
                Toggle(String(localized: "Deadline"), isOn: $hasDeadline)
                    .tint(selectedType.tint)
                    .disabled(task.isRecurring || recurrenceRule != nil)

                if hasDeadline {
                    DatePicker(String(localized: "Date"), selection: $deadline, displayedComponents: .date)
                }

                Toggle(String(localized: "Planned Date"), isOn: $hasPlannedDate)
                    .tint(selectedType.tint)

                if hasPlannedDate {
                    DatePicker(String(localized: "Plan For"), selection: $plannedDate, displayedComponents: .date)
                }

                Picker(String(localized: "Priority"), selection: Binding(get: { priority }, set: {
                    priority = $0
                    priorityWasSelected = true
                })) {
                    ForEach(TaskPriority.allCases) { priority in
                        Label(priority.title, systemImage: priority.symbol).tag(priority)
                    }
                }

                Picker(String(localized: "Estimated Time"), selection: $estimatedMinutes) {
                    ForEach(PlanoraDurationFormatter.options, id: \.self) { minutes in
                        Text(PlanoraDurationFormatter.text(minutes: minutes)).tag(minutes)
                    }
                }

                NavigationLink {
                    ReminderDraftEditorView(
                        reminders: $reminders,
                        deadline: hasDeadline ? deadline : nil,
                        tint: selectedType.tint
                    )
                } label: {
                    HStack {
                        Label(String(localized: "Reminders"), systemImage: "bell.badge")
                        Spacer()
                        Text(reminders.isEmpty ? String(localized: "Not Set") : PlanoraLocalization.format(String(localized: "reminder_count_format"), reminders.count))
                            .foregroundStyle(.secondary)
                    }
                }

                if task.isRecurring {
                    LabeledContent(String(localized: "Repeat"), value: task.recurrenceSummary)
                } else {
                    NavigationLink {
                        RecurrenceDraftEditorView(
                            rule: $recurrenceRule,
                            startDate: deadline,
                            tint: selectedType.tint
                        )
                    } label: {
                        HStack {
                            Label(String(localized: "Repeat"), systemImage: "repeat")
                            Spacer()
                            Text(recurrenceRule?.summary ?? String(localized: "Does Not Repeat"))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section(String(localized: "Learning Progress")) {
                Toggle(String(localized: "Track Progress"), isOn: $tracksProgress)
                    .tint(selectedType.tint)

                if tracksProgress {
                    PlanoraSegmentedPicker(selection: $progressKind, values: ProgressKind.allCases,
                        title: String(localized: "Progress Type"), label: { $0.title })

                    if progressKind == .percentage {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(PlanoraFormat.percent(percentageProgress))
                                .font(.headline.weight(.bold))
                                .foregroundStyle(selectedType.tint)
                            Slider(value: $percentageProgress, in: 0...1, step: 0.05)
                                .tint(selectedType.tint)
                        }
                    } else {
                        Picker(String(localized: "Stage"), selection: $stageName) {
                            ForEach(stageOptions, id: \.self) { stage in
                                Text(stage).tag(stage)
                            }
                        }
                    }
                }
            }

            Section(String(localized: "Academic Planning")) {
                TaskAcademicPlanningEditor(
                    taskType: selectedType,
                    subject: selectedSubject,
                    courseID: selectedCourseID,
                    topics: topics,
                    selectedTopicIDs: $selectedTopicIDs,
                    examScope: $examScope,
                    targetScore: $targetScore,
                    pastPaperTarget: $pastPaperTarget,
                    pastPapersCompleted: $pastPapersCompleted
                )
            }

            Section(String(localized: "Notes")) {
                TextField(String(localized: "Notes"), text: $notes, axis: .vertical)
                    .lineLimit(3...7)
            }
        }
        .scrollContentBackground(.hidden)
        .background(PlanoraBackground())
        .navigationTitle(String(localized: "Edit Task"))
        #if os(macOS)
        .formStyle(.grouped)
        #endif
        .planoraDetailNavigationBar()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(String(localized: "Save Changes")) {
                    requestSave()
                }
                .fontWeight(.semibold)
                .disabled(!canSave)
                .accessibilityIdentifier("task.save")
            }
        }
        .onChange(of: selectedType) { _, newType in
            let newSubjects = newType.subjectOptions(
                for: store.curriculum,
                selectedSubjects: store.selectedSubjectTitles,
                selectedExtraLearning: store.selectedExtraLearningTitles
            )

            if !newSubjects.contains(selectedSubject), let firstSubject = newSubjects.first {
                selectedSubject = firstSubject
            }

            if progressKind == .stage, !stageOptions.contains(stageName) {
                stageName = newType.defaultStage
            }
        }
        .onChange(of: selectedSubject) { _, _ in
            updateCourseSelection()
        }
        .onChange(of: recurrenceRule) { _, newRule in
            if newRule != nil { hasDeadline = true }
        }
        .confirmationDialog(
            String(localized: "Apply to Repeating Task"),
            isPresented: $isShowingSeriesScope,
            titleVisibility: .visible
        ) {
            Button(String(localized: "This Occurrence Only")) { saveChanges(scope: .occurrence) }
            Button(String(localized: "This and Future Occurrences")) { saveChanges(scope: .future) }
            Button(String(localized: "Entire Series")) { saveChanges(scope: .entireSeries) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        }
    }

    private func requestSave() {
        guard canSave else { return }
        if task.isRecurring {
            isShowingSeriesScope = true
        } else {
            saveChanges(scope: .occurrence)
        }
    }

    private func saveChanges(scope: RecurrenceEditScope) {
        guard canSave else { return }

        let originalDeadline = task.deadline
        let targets = seriesTargets(for: scope)
        let deadlineShift = deadline.timeIntervalSince(originalDeadline ?? deadline)

        if scope == .future {
            RecurringTaskEngine.splitFutureSeries(tasks: targets, from: task)
        }

        applyChanges(to: task, deadline: hasDeadline ? deadline : nil, preservesProgress: false)

        for target in targets where target.id != task.id {
            let shiftedDeadline = target.deadline.map { $0.addingTimeInterval(deadlineShift) }
            applyChanges(to: target, deadline: hasDeadline ? shiftedDeadline : nil, preservesProgress: true)
        }

        var createdTasks: [PlanoraTask] = []
        if !task.isRecurring, let recurrenceRule {
            task.recurrenceRule = recurrenceRule
            task.recurrenceSeriesID = UUID()
            task.recurrenceOccurrenceDate = task.deadline
            createdTasks = RecurringTaskEngine.materializeSeries(from: task, in: modelContext)
        }

        if PlanoraTaskPersistence.save(modelContext) {
            #if os(macOS)
            if priorityWasSelected {
                for target in [task] + targets + createdTasks { AISmartPriorityState.shared.markManual(target.id) }
            }
            #endif
            PlanoraTaskPersistence.reconcile(fallbackTasks: allTasks + createdTasks, in: modelContext)
        }
        dismiss()
    }

    private func seriesTargets(for scope: RecurrenceEditScope) -> [PlanoraTask] {
        guard let seriesID = task.recurrenceSeriesID else { return [task] }
        let series = allTasks.filter { $0.recurrenceSeriesID == seriesID }
        switch scope {
        case .occurrence:
            return [task]
        case .future:
            return series.filter { $0.recurrenceSequence >= task.recurrenceSequence }
        case .entireSeries:
            return series
        }
    }

    private func applyChanges(to target: PlanoraTask, deadline targetDeadline: Date?, preservesProgress: Bool) {

        let originalType = target.type
        let originalProgressKind = target.progressState.kind
        let originalStageName = target.stageName
        let wasCompleted = target.isCompleted

        target.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        target.subject = selectedSubject
        target.courseID = selectedCourseID
        target.unitID = selectedUnitID
        target.type = selectedType
        target.customTypeName = selectedType == .custom ? TaskType.normalizedCustomName(customTypeName) : nil
        target.setDeadline(targetDeadline, enabled: hasDeadline)
        if target.id == task.id {
            target.setPlannedDate(hasPlannedDate ? plannedDate : nil)
        } else if hasPlannedDate {
            target.setPlannedDate(targetDeadline.map {
                $0.addingTimeInterval(plannedDate.timeIntervalSince(deadline))
            })
        } else {
            target.setPlannedDate(nil)
        }
        if target.isRecurring {
            target.recurrenceOccurrenceDate = targetDeadline
        }
        if priorityWasSelected { target.priority = priority }
        target.estimatedMinutes = estimatedMinutes
        target.topicIDs = Array(selectedTopicIDs)
        target.examScope = examScope.trimmingCharacters(in: .whitespacesAndNewlines)
        target.targetScore = targetScore
        target.pastPaperTarget = pastPaperTarget
        target.pastPapersCompleted = min(pastPapersCompleted, pastPaperTarget)
        target.tracksProgress = tracksProgress
        if !preservesProgress {
            target.progressState = progressKind == .percentage
                ? .percentage(percentageProgress)
                : .stage(stageName.isEmpty ? selectedType.defaultStage : stageName)
        }
        target.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetReminders = preservesProgress
            ? reminders.filter(\.isRelativeToDeadline)
            : reminders
        target.replaceReminders(
            with: hasDeadline ? targetReminders : targetReminders.filter { !$0.isRelativeToDeadline }
        )

        if !preservesProgress, tracksProgress, progressKind == .stage {
            let shouldPreserveCompletion = originalType == selectedType && originalProgressKind == .stage
            let selectedStage = stageName.isEmpty ? selectedType.defaultStage : stageName

            if !shouldPreserveCompletion {
                target.rebuildTimeline(preservingCompletion: false)
            } else {
                target.ensureTimeline()
            }

            if wasCompleted,
               shouldPreserveCompletion,
               selectedStage == originalStageName {
                target.setCompleted(true)
            } else {
                target.setCurrentStage(selectedStage)
            }
            target.clampTimelineDatesToDeadline()
        } else if !preservesProgress {
            target.timelineData = nil
        }
    }

    private func updateCourseSelection() {
        let matchingCourse = courses.first {
            !$0.isArchived && ($0.displayName == selectedSubject || $0.originalName == selectedSubject)
        }
        selectedCourseID = matchingCourse?.id
        if let selectedUnitID, !availableUnits.contains(where: { $0.id == selectedUnitID }) {
            self.selectedUnitID = nil
        }
    }
}

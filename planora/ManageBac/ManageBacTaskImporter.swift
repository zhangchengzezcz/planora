import Foundation
import SwiftData

@MainActor
enum ManageBacTaskImporter {
    static func importSnapshot(
        _ snapshot: ManageBacSyncSnapshot,
        currentCurriculum: Curriculum,
        existingTasks: [PlanoraTask],
        into modelContext: ModelContext
    ) throws -> ManageBacImportSummary {
        let previousUndo = try ImportRecovery.begin(modelContext)
        var succeeded = false
        defer { if !succeeded { ImportRecovery.failed(previousUndo) } }
        let detection = ManageBacProgrammeDetector.detect(programmeText: snapshot.programmeText, courses: snapshot.courses)
        let curriculum = detection.curriculum ?? currentCurriculum
        // Read the store, not a potentially stale UI query. A failed fetch must not look like an empty database.
        let existingTasks = try modelContext.fetch(FetchDescriptor<PlanoraTask>()).sorted { $0.id.uuidString < $1.id.uuidString }
        let existingCourses = try modelContext.fetch(FetchDescriptor<PlanoraCourse>()).sorted { $0.id.uuidString < $1.id.uuidString }
        let existingUnits = try modelContext.fetch(FetchDescriptor<PlanoraUnit>()).sorted { $0.id.uuidString < $1.id.uuidString }
        let existingTeachers = try modelContext.fetch(FetchDescriptor<PlanoraTeacher>()).sorted { $0.id.uuidString < $1.id.uuidString }
        let existingMessages = try modelContext.fetch(FetchDescriptor<PlanoraMessage>()).sorted { $0.id.uuidString < $1.id.uuidString }
        let existingSchedule = try modelContext.fetch(FetchDescriptor<PlanoraScheduleEvent>()).sorted { $0.id.uuidString < $1.id.uuidString }
        // Older stores can contain repeated remote IDs. Keep a stable representative without deleting user data.
        var coursesByRemoteID = Dictionary(existingCourses.compactMap { course -> (String, PlanoraCourse)? in
            guard course.externalSource == .manageBac, let identifier = course.externalIdentifier else { return nil }
            return (identifier, course)
        }, uniquingKeysWith: { first, _ in first })
        var unitsByRemoteID = Dictionary(existingUnits.compactMap { unit -> (String, PlanoraUnit)? in
            guard unit.externalSource == .manageBac, let identifier = unit.externalIdentifier else { return nil }
            return (identifier, unit)
        }, uniquingKeysWith: { first, _ in first })
        var courseIDsByOriginalName: [String: UUID] = [:]
        var teachersByIdentifier = Dictionary(existingTeachers.map { ($0.externalIdentifier ?? normalizedKey($0.name), $0) }, uniquingKeysWith: { first, _ in first })
        var messagesByIdentifier = Dictionary(existingMessages.map { ($0.externalIdentifier, $0) }, uniquingKeysWith: { first, _ in first })
        var scheduleByIdentifier = Dictionary(existingSchedule.map { ($0.externalIdentifier, $0) }, uniquingKeysWith: { first, _ in first })
        var reviewCount = 0

        do {
            for record in deduplicatedCourses(snapshot.courses) {
                let normalized = ManageBacCourseNormalizer.normalize(record, curriculum: curriculum)
                let course = coursesByRemoteID[record.remoteIdentifier] ?? PlanoraCourse(
                    displayName: normalized.displayName,
                    originalName: record.name,
                    canonicalSubject: normalized.canonicalSubject,
                    level: normalized.level,
                    curriculum: normalized.curriculum,
                    externalSource: .manageBac,
                    externalIdentifier: record.remoteIdentifier
                )
                if coursesByRemoteID[record.remoteIdentifier] == nil {
                    modelContext.insert(course)
                    coursesByRemoteID[record.remoteIdentifier] = course
                }
                course.displayName = normalized.displayName
                course.originalName = record.name
                course.canonicalSubject = normalized.canonicalSubject
                course.level = normalized.level
                course.curriculum = normalized.curriculum
                if !record.teacherNames.isEmpty {
                    course.teacherNames = normalizedTeacherNames(record.teacherNames)
                }
                course.externalURLString = record.detailURL
                course.isArchived = false
                course.needsRemoteReview = normalized.requiresReview
                course.lastSyncDate = Date()
                courseIDsByOriginalName[normalizedKey(record.name)] = course.id
                if normalized.requiresReview { reviewCount += 1 }
            }

            for record in deduplicatedUnits(snapshot.units) {
                guard let course = coursesByRemoteID[record.courseIdentifier] else {
                    reviewCount += 1
                    continue
                }
                let unit = unitsByRemoteID[record.remoteIdentifier] ?? PlanoraUnit(
                    courseID: course.id,
                    title: record.title,
                    externalSource: .manageBac,
                    externalIdentifier: record.remoteIdentifier
                )
                if unitsByRemoteID[record.remoteIdentifier] == nil {
                    modelContext.insert(unit)
                    unitsByRemoteID[record.remoteIdentifier] = unit
                }
                unit.courseID = course.id
                unit.title = record.title
                unit.externalURLString = record.detailURL
                unit.startDate = record.startDateText.flatMap { ManageBacDateParser.date(from: $0) }
                unit.endDate = record.endDateText.flatMap { ManageBacDateParser.date(from: $0) }
                unit.officialProgress = record.officialProgress.map { min(max($0, 0), 1) }
                unit.isArchived = false
                unit.lastSyncDate = Date()
            }

            for record in deduplicatedCourses(snapshot.courses) {
                guard let course = coursesByRemoteID[record.remoteIdentifier] else { continue }
                for rawValue in normalizedTeacherNames(record.teacherNames) {
                    let parsed = ParsedTeacher(rawValue: rawValue)
                    let identifier = normalizedKey(parsed.id)
                    let teacher = teachersByIdentifier[identifier] ?? PlanoraTeacher(
                        externalIdentifier: identifier,
                        name: parsed.name,
                        email: parsed.email
                    )
                    if teachersByIdentifier[identifier] == nil {
                        modelContext.insert(teacher)
                        teachersByIdentifier[identifier] = teacher
                    }
                    teacher.name = parsed.name
                    teacher.email = parsed.email
                    teacher.courseIDs = teacher.courseIDs + [course.id]
                    let matchingUnitIDs = snapshot.units
                        .filter { $0.courseIdentifier == record.remoteIdentifier && $0.teacherNames.contains(rawValue) }
                        .compactMap { unitsByRemoteID[$0.remoteIdentifier]?.id }
                    teacher.unitIDs = teacher.unitIDs + matchingUnitIDs
                    teacher.lastSyncDate = Date()
                }
            }

            var tasksByIdentifier: [String: PlanoraTask] = [:]
            for task in existingTasks where task.externalSource == .manageBac {
                guard let identifier = task.externalIdentifier else { continue }
                if tasksByIdentifier[identifier] == nil { tasksByIdentifier[identifier] = task }
            }


            for record in deduplicatedMessages(snapshot.messages) {
                let message = messagesByIdentifier[record.remoteIdentifier] ?? PlanoraMessage(
                    externalIdentifier: record.remoteIdentifier,
                    title: record.title
                )
                if messagesByIdentifier[record.remoteIdentifier] == nil {
                    modelContext.insert(message)
                    messagesByIdentifier[record.remoteIdentifier] = message
                }
                message.title = record.title
                message.bodyPreview = record.bodyPreview
                message.senderName = record.senderName
                message.publishedDate = record.publishedDateText.flatMap { ManageBacDateParser.date(from: $0) }
                message.isUnread = message.locallyReadAt == nil && record.isUnread
                message.courseExternalIdentifier = record.courseIdentifier
                message.externalURLString = record.detailURL
                message.lastSyncDate = Date()
            }

            if let interval = snapshot.scheduleCoverage?.interval,
               snapshot.schedule.allSatisfy({ record in
                   guard let start = ManageBacDateParser.date(from: record.startDateText),
                         let end = ManageBacDateParser.date(from: record.endDateText) else { return false }
                   return start >= interval.start && start < interval.end && end >= start
               }) {
                let received = Set(snapshot.schedule.map(\.remoteIdentifier))
                for event in scheduleByIdentifier.values where event.startDate >= interval.start &&
                    event.startDate < interval.end && !received.contains(event.externalIdentifier) {
                    modelContext.delete(event)
                }
            }
            for record in deduplicatedSchedule(snapshot.schedule) {
                guard let startDate = ManageBacDateParser.date(from: record.startDateText),
                      let endDate = ManageBacDateParser.date(from: record.endDateText) else {
                    reviewCount += 1
                    continue
                }
                let event = scheduleByIdentifier[record.remoteIdentifier] ?? PlanoraScheduleEvent(
                    externalIdentifier: record.remoteIdentifier,
                    title: record.title,
                    startDate: startDate,
                    endDate: endDate
                )
                if scheduleByIdentifier[record.remoteIdentifier] == nil {
                    modelContext.insert(event)
                    scheduleByIdentifier[record.remoteIdentifier] = event
                }
                event.title = record.title
                event.courseExternalIdentifier = record.courseIdentifier
                event.startDate = startDate
                event.endDate = max(endDate, startDate)
                event.location = record.location
                event.teacherNames = normalizedTeacherNames(record.teacherNames)
                event.attendanceStatus = record.attendanceStatus
                event.externalURLString = record.detailURL
                event.lastSyncDate = Date()
            }
            var importedCount = 0
            var updatedCount = 0
            var completedCount = 0
            let remoteTasks = deduplicatedTasks(snapshot.tasks)
            let seenIdentifiers = Set(remoteTasks.map(\.stableIdentifier))

            for record in remoteTasks {
                let identifier = record.stableIdentifier
                let task: PlanoraTask
                if let existing = tasksByIdentifier[identifier] {
                    task = existing
                    updatedCount += 1
                } else {
                    let deadline = record.deadline
                    task = PlanoraTask(
                        title: record.title,
                        subject: record.subject.isEmpty ? "ManageBac" : record.subject,
                        type: record.inferredType,
                        deadline: deadline,
                        hasDeadline: deadline != nil,
                        progressState: .percentage(0),
                        notes: "",
                        importance: TaskPriority.medium.rawValue
                    )
                    task.externalSource = .manageBac
                    task.externalIdentifier = identifier
                    modelContext.insert(task)
                    tasksByIdentifier[identifier] = task
                    importedCount += 1
                }

                applyRemoteValues(record, to: task)
                if task.needsRemoteReview { reviewCount += 1 }
                if let courseIdentifier = record.courseIdentifier, let course = coursesByRemoteID[courseIdentifier] {
                    task.courseID = course.id
                    task.subject = course.displayName
                } else if let courseID = courseIDsByOriginalName[normalizedKey(record.subject)] {
                    task.courseID = courseID
                }
                if let unitIdentifier = record.unitIdentifier {
                    task.unitID = unitsByRemoteID[unitIdentifier]?.id
                }
                if task.isManageBacCompleted, !task.isCompleted {
                    task.setCompleted(true, fromSync: true)
                    completedCount += 1
                } else if record.statusIsAuthoritative == true,
                          record.remoteStatus != .completed,
                          !task.isManageBacCompleted, task.completionAppliedBySync == true {
                    task.setCompleted(false, fromSync: true)
                }
            }

            for task in existingTasks where task.externalSource == .manageBac {
                guard let identifier = task.externalIdentifier, !seenIdentifiers.contains(identifier), !task.isArchived else { continue }
                task.needsRemoteReview = true
                reviewCount += 1
            }

            try modelContext.save()
            succeeded = true
            let samples = snapshot.tasks.map { record in
                PlanoraLowGradeDetector.GradeSample(
                    id: record.remoteIdentifier,
                    subject: record.subject.isEmpty ? record.title : record.subject,
                    gradeText: record.remoteGradeText,
                    scoreEarned: record.remoteScoreEarned,
                    scorePossible: record.remoteScorePossible
                )
            }
            if let lowGradeDetection = PlanoraLowGradeDetector.evaluateUpdate(records: samples) {
                PlanoraRainyGlassController.applyLowGradeTrigger(lowGradeDetection)
            }
            return ManageBacImportSummary(
                courseCount: coursesByRemoteID.count,
                unitCount: unitsByRemoteID.count,
                importedCount: importedCount,
                updatedCount: updatedCount,
                completedCount: completedCount,
                reviewCount: reviewCount,
                teacherCount: teachersByIdentifier.count,
                messageCount: snapshot.messages.count,
                scheduleCount: snapshot.schedule.count,
                attendanceOverview: snapshot.attendanceOverview ?? {
                    guard !snapshot.schedule.isEmpty else { return nil }
                    let records = deduplicatedSchedule(snapshot.schedule)
                    return ManageBacAttendanceOverview(
                        present: records.filter { $0.attendanceStatus == "present" }.count,
                        late: records.filter { $0.attendanceStatus == "late" }.count,
                        absent: records.filter { $0.attendanceStatus == "absent" }.count,
                        unrecorded: records.filter { $0.attendanceStatus == "unrecorded" }.count
                    )
                }()
            )
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    static func importRecords(
        _ records: [ManageBacTaskRecord],
        courses: [String],
        existingTasks: [PlanoraTask],
        into modelContext: ModelContext
    ) throws -> ManageBacImportSummary {
        let courseRecords = courses.enumerated().map { index, name in
            ManageBacCourseRecord(
                remoteIdentifier: "legacy-course-\(index)-\(normalizedKey(name))",
                name: name,
                teacherNames: [],
                detailURL: nil,
                programmeText: nil
            )
        }
        return try importSnapshot(
            ManageBacSyncSnapshot(schoolHost: "", programmeText: nil, courses: courseRecords, units: [], tasks: records),
            currentCurriculum: .ib,
            existingTasks: existingTasks,
            into: modelContext
        )
    }

    static func reconcileStoredAssessmentCompletion(in modelContext: ModelContext) throws {
        let tasks = try modelContext.fetch(FetchDescriptor<PlanoraTask>())
        let changed = tasks.filter { !$0.isDeleted && !$0.isCompleted && $0.isManageBacCompleted }
        guard !changed.isEmpty else { return }
        do {
            for task in changed { task.setCompleted(true, fromSync: true) }
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
        PlanoraTaskPersistence.reconcile(tasks: tasks)
    }

    @discardableResult
    static func refreshStoredCourseMetadata(in modelContext: ModelContext) throws -> Int {
        let courses = try modelContext.fetch(FetchDescriptor<PlanoraCourse>())
        let tasks = try modelContext.fetch(FetchDescriptor<PlanoraTask>())
        let manageBacTasksByCourseID = Dictionary(grouping: tasks.filter { $0.externalSource == .manageBac }) { $0.courseID }
        var changedCount = 0

        for course in courses where course.externalSource == .manageBac {
            let record = ManageBacCourseRecord(
                remoteIdentifier: course.externalIdentifier ?? course.id.uuidString,
                name: course.originalName,
                teacherNames: course.teacherNames,
                detailURL: course.externalURLString,
                programmeText: course.curriculum == .igcse ? "IGCSE" : "IB Diploma"
            )
            let normalized = ManageBacCourseNormalizer.normalize(record, curriculum: course.curriculum)
            let teachers = normalizedTeacherNames(course.teacherNames)
            let courseChanged = course.displayName != normalized.displayName
                || course.canonicalSubject != normalized.canonicalSubject
                || course.level != normalized.level
                || course.needsRemoteReview != normalized.requiresReview
                || course.teacherNames != teachers

            guard courseChanged else { continue }
            course.displayName = normalized.displayName
            course.canonicalSubject = normalized.canonicalSubject
            course.level = normalized.level
            course.needsRemoteReview = normalized.requiresReview
            course.teacherNames = teachers
            for task in manageBacTasksByCourseID[course.id] ?? [] {
                task.subject = normalized.displayName
            }
            changedCount += 1
        }

        if changedCount > 0 {
            try modelContext.save()
        }
        return changedCount
    }

    static func normalizedTeacherNames(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.compactMap { rawName in
            let withoutLabel = rawName.replacingOccurrences(
                of: #"^teachers?\s*[:\-]?\s*"#,
                with: "",
                options: [.regularExpression, .caseInsensitive]
            )
            let name = withoutLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            let key = normalizedKey(name)
            return seen.insert(key).inserted ? name : nil
        }
        .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private static func applyRemoteValues(_ record: ManageBacTaskRecord, to task: PlanoraTask) {
        task.title = record.title
        if !record.subject.isEmpty { task.subject = record.subject }
        task.type = record.inferredType
        // Missing/unreadable remote text is not proof that a teacher removed a deadline.
        if let deadline = record.deadline {
            task.setDeadline(deadline, enabled: true)
        }
        if let detailURL = record.detailURL { task.externalURLString = detailURL }
        if let instructions = ManageBacTaskInstructions.normalized(record.instructions),
           record.instructionsFromDetail == true || task.remoteInstructions == nil {
            task.remoteInstructions = instructions
        }
        if let checkedAt = record.instructionsCheckedAt,
           checkedAt > (task.remoteInstructionsCheckedAt ?? .distantPast) {
            task.remoteInstructionsCheckedAt = checkedAt
        }
        task.externalUpdatedAt = Date()
        if record.statusIsAuthoritative == true || record.remoteStatus == .completed ||
            (record.remoteStatus != .unknown && task.remoteStatusRawValue != ManageBacRemoteTaskStatus.completed.rawValue &&
             task.remoteStatusRawValue != ManageBacRemoteTaskStatus.incomplete.rawValue) {
            task.remoteStatusRawValue = record.remoteStatus.rawValue
        }
        if record.assessmentIsAuthoritative == true {
            task.remoteGradeText = nil
            task.remoteScoreEarned = nil
            task.remoteScorePossible = nil
        }
        if let grade = ManageBacAssessment.grade(record.remoteGradeText) { task.remoteGradeText = grade }
        if let earned = record.remoteScoreEarned, let possible = record.remoteScorePossible,
           earned.isFinite, possible.isFinite, earned >= 0, possible > 0 {
            task.remoteScoreEarned = earned
            task.remoteScorePossible = possible
        }
        task.needsRemoteReview = record.deadline == nil
    }

    private static func deduplicatedTasks(_ records: [ManageBacTaskRecord]) -> [ManageBacTaskRecord] {
        var result: [ManageBacTaskRecord] = []
        var indices: [String: Int] = [:]
        for record in records {
            if let index = indices[record.stableIdentifier] {
                if record.statusIsAuthoritative == true {
                    result[index].remoteStatus = record.remoteStatus
                    result[index].statusIsAuthoritative = true
                }
                if record.assessmentIsAuthoritative == true {
                    result[index].remoteGradeText = record.remoteGradeText
                    result[index].remoteScoreEarned = record.remoteScoreEarned
                    result[index].remoteScorePossible = record.remoteScorePossible
                    result[index].assessmentIsAuthoritative = true
                }
                if record.remoteStatus == .completed, result[index].statusIsAuthoritative != true {
                    result[index].remoteStatus = .completed
                }
                if result[index].deadline == nil, record.deadline != nil {
                    result[index].deadlineText = record.deadlineText
                }
                if result[index].unitIdentifier == nil {
                    result[index].unitIdentifier = record.unitIdentifier
                }
                if result[index].detailURL == nil { result[index].detailURL = record.detailURL }
                if let instructions = ManageBacTaskInstructions.normalized(record.instructions),
                   record.instructionsFromDetail == true ||
                    (result[index].instructionsFromDetail != true &&
                        (result[index].instructions == nil || record.sourceView == "course")) {
                    result[index].instructions = instructions
                    result[index].instructionsFromDetail = record.instructionsFromDetail
                }
                if let checkedAt = record.instructionsCheckedAt,
                   checkedAt > (result[index].instructionsCheckedAt ?? .distantPast) {
                    result[index].instructionsCheckedAt = checkedAt
                }
                if result[index].assessmentIsAuthoritative != true,
                   let grade = ManageBacAssessment.grade(record.remoteGradeText),
                   record.sourceView == "course" || ManageBacAssessment.grade(result[index].remoteGradeText) == nil {
                    result[index].remoteGradeText = grade
                }
                if result[index].assessmentIsAuthoritative != true,
                   let earned = record.remoteScoreEarned, let possible = record.remoteScorePossible,
                   earned.isFinite, possible.isFinite, earned >= 0, possible > 0,
                   record.sourceView == "course" || result[index].remoteScoreEarned == nil {
                    result[index].remoteScoreEarned = earned
                    result[index].remoteScorePossible = possible
                }
            } else {
                indices[record.stableIdentifier] = result.count
                result.append(record)
            }
        }
        return result
    }

    private static func deduplicatedCourses(_ records: [ManageBacCourseRecord]) -> [ManageBacCourseRecord] {
        var seen = Set<String>()
        return records.filter { seen.insert($0.remoteIdentifier).inserted }
    }

    private static func deduplicatedUnits(_ records: [ManageBacUnitRecord]) -> [ManageBacUnitRecord] {
        var seen = Set<String>()
        return records.filter { seen.insert($0.remoteIdentifier).inserted }
    }

    private static func deduplicatedMessages(_ records: [ManageBacMessageRecord]) -> [ManageBacMessageRecord] {
        var seen = Set<String>()
        return records.filter { seen.insert($0.remoteIdentifier).inserted }
    }

    private static func deduplicatedSchedule(_ records: [ManageBacScheduleRecord]) -> [ManageBacScheduleRecord] {
        var seen = Set<String>()
        return records.filter { seen.insert($0.remoteIdentifier).inserted }
    }

    private static func normalizedKey(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .lowercased()
    }
}

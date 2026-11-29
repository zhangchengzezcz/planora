import Foundation
import UserNotifications
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct TaskReminder: Codable, Identifiable, Hashable {
    var id = UUID()
    var timing: TaskReminderTiming
    var hour: Int = 9
    var minute: Int = 0

    var isRelativeToDeadline: Bool {
        switch timing {
        case .custom:
            false
        case .daysBefore, .atDeadline, .daysAfter:
            true
        }
    }

    func fireDate(deadline: Date?, calendar: Calendar = .current) -> Date? {
        switch timing {
        case .custom(let date):
            return Self.isSupportedDate(date) ? date : nil
        case .daysBefore(let days):
            guard let deadline, Self.isSupportedDayOffset(days) else { return nil }
            return relativeDate(from: deadline, dayOffset: -days, calendar: calendar)
        case .atDeadline:
            guard let deadline else { return nil }
            return relativeDate(from: deadline, dayOffset: 0, calendar: calendar)
        case .daysAfter(let days):
            guard let deadline, Self.isSupportedDayOffset(days) else { return nil }
            return relativeDate(from: deadline, dayOffset: days, calendar: calendar)
        }
    }

    private func relativeDate(from deadline: Date, dayOffset: Int, calendar: Calendar) -> Date? {
        guard Self.isSupportedDate(deadline), (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        guard let shiftedDate = calendar.date(byAdding: .day, value: dayOffset, to: calendar.startOfDay(for: deadline)) else {
            return nil
        }

        guard Self.isSupportedDate(shiftedDate) else { return nil }
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: shiftedDate)
    }

    private static func isSupportedDate(_ date: Date) -> Bool {
        date.timeIntervalSince1970.isFinite && date >= .distantPast && date <= .distantFuture
    }

    private static func isSupportedDayOffset(_ days: Int) -> Bool {
        days >= 0 && days <= Int(Date.distantFuture.timeIntervalSince(.distantPast) / 86_400)
    }

    var configurationKey: String {
        switch timing {
        case .daysBefore(let days):
            "before:\(days):\(hour):\(minute)"
        case .atDeadline:
            "deadline:\(hour):\(minute)"
        case .daysAfter(let days):
            "after:\(days):\(hour):\(minute)"
        case .custom(let date):
            "custom:\(Int(exactly: (date.timeIntervalSince1970 / 60).rounded(.towardZero)).map(String.init) ?? "invalid")"
        }
    }

    static func deduplicated(_ reminders: [TaskReminder]) -> [TaskReminder] {
        var seen: Set<String> = []
        return reminders.filter { seen.insert($0.configurationKey).inserted }
    }
}

struct TaskReminderCandidate {
    let task: PlanoraTask
    let reminder: TaskReminder
    let fireDate: Date
}

struct TaskReminderTaskSnapshot {
    let id: UUID
    let title: String
    let subject: String
    let deadline: Date?
    let hasDeadline: Bool
    let isCompleted: Bool
    let reminders: [TaskReminder]

    init(task: PlanoraTask) {
        id = task.id
        title = task.title
        subject = task.subject
        deadline = task.deadline
        hasDeadline = task.hasDeadline
        isCompleted = task.isCompleted || task.isArchived || task.isDeleted
        reminders = task.reminders
    }
}

private struct TaskReminderSnapshotCandidate {
    let task: TaskReminderTaskSnapshot
    let reminder: TaskReminder
    let fireDate: Date
}

enum TaskReminderTiming: Codable, Hashable {
    case daysBefore(Int)
    case atDeadline
    case custom(Date)
    case daysAfter(Int)

    var title: String {
        switch self {
        case .daysBefore(let days):
            PlanoraLocalization.format(String(localized: "days_before_deadline_format"), days)
        case .atDeadline:
            String(localized: "On Due Date")
        case .custom:
            String(localized: "Custom Time")
        case .daysAfter(let days):
            PlanoraLocalization.format(String(localized: "days_after_deadline_format"), days)
        }
    }
}

@MainActor
enum TaskReminderScheduler {
    static let categoryIdentifier = "PLANORA_TASK_REMINDER"
    static let snoozeHourAction = "PLANORA_SNOOZE_ONE_HOUR"
    static let snoozeTomorrowAction = "PLANORA_SNOOZE_TOMORROW"
    private static let identifierPrefix = "planora.task."
    private static let operationQueue = ReminderOperationQueue()

    static func configureCategories() {
        let hourAction = UNNotificationAction(
            identifier: snoozeHourAction,
            title: String(localized: "Remind in 1 Hour"),
            options: []
        )
        let tomorrowAction = UNNotificationAction(
            identifier: snoozeTomorrowAction,
            title: String(localized: "Remind Tomorrow"),
            options: []
        )
        let category = UNNotificationCategory(
            identifier: categoryIdentifier,
            actions: [hourAction, tomorrowAction],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func requestAuthorization() async -> UNAuthorizationStatus {
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
        } catch {
            return await authorizationStatus()
        }
        return await authorizationStatus()
    }

    static func synchronize(snapshot: TaskReminderTaskSnapshot) async {
        await operationQueue.run { await performSynchronization(snapshot: snapshot) }
    }

    private static func performSynchronization(snapshot: TaskReminderTaskSnapshot) async {
        await performRemoval(forTaskIDs: [snapshot.id])
        guard !snapshot.isCompleted else { return }

        let status = await authorizationStatus()
        guard notificationsAllowed(for: status) else { return }

        for reminder in snapshot.reminders {
            guard let fireDate = reminder.fireDate(deadline: snapshot.deadline), fireDate > Date() else { continue }
            await schedule(reminder: reminder, for: snapshot, fireDate: fireDate)
        }
    }

    static func reconcile(tasks: [PlanoraTask], requestLimit: Int = 48) async {
        await reconcile(
            snapshots: tasks.map(TaskReminderTaskSnapshot.init),
            requestLimit: requestLimit
        )
    }

    static func reconcile(snapshots: [TaskReminderTaskSnapshot], requestLimit: Int = 48) async {
        await operationQueue.run { await performReconciliation(snapshots: snapshots, requestLimit: requestLimit) }
    }

    private static func performReconciliation(snapshots: [TaskReminderTaskSnapshot], requestLimit: Int) async {
        let center = UNUserNotificationCenter.current()
        let status = await authorizationStatus()
        let isAllowed = notificationsAllowed(for: status)
        let activeTaskIDs = Set(snapshots.filter { !$0.isCompleted }.map(\.id))
        let taskRequestIDs = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { identifier in
                guard identifier.hasPrefix(identifierPrefix) else { return false }
                if isAllowed,
                   isSnoozeRequest(identifier),
                   let taskID = taskID(fromRequestIdentifier: identifier),
                   activeTaskIDs.contains(taskID) {
                    return false
                }
                return true
            }
        center.removePendingNotificationRequests(withIdentifiers: taskRequestIDs)

        // Clear stale requests when access was revoked. If access is granted again,
        // the next reconciliation builds a fresh queue while valid snoozes survive
        // ordinary foreground refreshes.
        guard notificationsAllowed(for: status) else { return }

        let candidates = candidates(snapshots: snapshots, limit: requestLimit)

        for candidate in candidates {
            await schedule(reminder: candidate.reminder, for: candidate.task, fireDate: candidate.fireDate)
        }
    }

    private static func candidates(
        snapshots: [TaskReminderTaskSnapshot],
        now: Date = Date(),
        limit: Int = 48
    ) -> [TaskReminderSnapshotCandidate] {
        var seenFireTimes: Set<String> = []
        return snapshots
            .filter { !$0.isCompleted }
            .flatMap { task in
                task.reminders.compactMap { reminder -> TaskReminderSnapshotCandidate? in
                    guard let date = reminder.fireDate(deadline: task.deadline), date > now else { return nil }
                    return TaskReminderSnapshotCandidate(task: task, reminder: reminder, fireDate: date)
                }
            }
            .sorted { $0.fireDate < $1.fireDate }
            .filter { candidate in
                let key = "\(candidate.task.id.uuidString):\(Int(candidate.fireDate.timeIntervalSince1970 / 60))"
                return seenFireTimes.insert(key).inserted
            }
            .prefix(max(limit, 0))
            .map { $0 }
    }

    static func candidates(tasks: [PlanoraTask], now: Date = Date(), limit: Int = 48) -> [TaskReminderCandidate] {
        var seenFireTimes: Set<String> = []
        return tasks
            .filter { !$0.isCompleted && !$0.isArchived && !$0.isDeleted }
            .flatMap { task in
                task.reminders.compactMap { reminder -> TaskReminderCandidate? in
                    guard let date = reminder.fireDate(deadline: task.deadline), date > now else { return nil }
                    return TaskReminderCandidate(task: task, reminder: reminder, fireDate: date)
                }
            }
            .sorted { $0.fireDate < $1.fireDate }
            .filter { candidate in
                let key = "\(candidate.task.id.uuidString):\(Int(candidate.fireDate.timeIntervalSince1970 / 60))"
                return seenFireTimes.insert(key).inserted
            }
            .prefix(max(limit, 0))
            .map { $0 }
    }

    private static func notificationsAllowed(for status: UNAuthorizationStatus) -> Bool {
#if os(iOS)
        status == .authorized || status == .provisional || status == .ephemeral
#else
        status == .authorized || status == .provisional
#endif
    }

    static func removeRequests(forTaskID taskID: UUID) async {
        await removeRequests(forTaskIDs: [taskID])
    }

    static func removeRequests(forTaskIDs taskIDs: [UUID]) async {
        await operationQueue.run { await performRemoval(forTaskIDs: taskIDs) }
    }

    private static func performRemoval(forTaskIDs taskIDs: [UUID]) async {
        let ids = Set(taskIDs)
        guard !ids.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        let belongsToTask: (String) -> Bool = { identifier in
            guard let id = taskID(fromRequestIdentifier: identifier) else { return false }
            return ids.contains(id)
        }
        let pendingIDs = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter(belongsToTask)
        let deliveredIDs = await center.deliveredNotifications()
            .map { $0.request.identifier }
            .filter(belongsToTask)

        center.removePendingNotificationRequests(withIdentifiers: pendingIDs)
        center.removeDeliveredNotifications(withIdentifiers: deliveredIDs)
    }

    static func snooze(content: UNNotificationContent, after interval: TimeInterval) async {
        await operationQueue.run { await performSnooze(content: content, after: interval) }
    }

    private static func performSnooze(content: UNNotificationContent, after interval: TimeInterval) async {
        let mutableContent = content.mutableCopy() as? UNMutableNotificationContent
            ?? UNMutableNotificationContent()
        mutableContent.sound = .default
        mutableContent.categoryIdentifier = categoryIdentifier

        let request = UNNotificationRequest(
            identifier: snoozeRequestIdentifier(content: content),
            content: mutableContent,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(interval, 60), repeats: false)
        )
        try? await UNUserNotificationCenter.current().add(request)
    }

    static func snoozeRequestIdentifier(content: UNNotificationContent) -> String {
        if let taskIDString = content.userInfo["taskID"] as? String,
           let taskID = UUID(uuidString: taskIDString) {
            return "\(taskIdentifierPrefix(taskID))snooze.\(UUID().uuidString)"
        }
        return "planora.snooze.\(UUID().uuidString)"
    }

    static func isSnoozeRequest(_ identifier: String) -> Bool {
        identifier.hasPrefix(identifierPrefix) && identifier.contains(".snooze.")
    }

    static func taskID(fromRequestIdentifier identifier: String) -> UUID? {
        guard identifier.hasPrefix(identifierPrefix) else { return nil }
        let remainder = identifier.dropFirst(identifierPrefix.count)
        guard let separator = remainder.firstIndex(of: ".") else { return nil }
        return UUID(uuidString: String(remainder[..<separator]))
    }

    private static func requestIdentifier(taskID: UUID, reminderID: UUID) -> String {
        "\(taskIdentifierPrefix(taskID))\(reminderID.uuidString)"
    }

    private static func schedule(
        reminder: TaskReminder,
        for task: TaskReminderTaskSnapshot,
        fireDate: Date
    ) async {
        let content = UNMutableNotificationContent()
        content.title = task.title
        content.body = notificationBody(for: task)
        content.sound = .default
        content.categoryIdentifier = categoryIdentifier
        content.userInfo = [
            "taskID": task.id.uuidString,
            "reminderID": reminder.id.uuidString
        ]

        let components = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: fireDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(
            identifier: requestIdentifier(taskID: task.id, reminderID: reminder.id),
            content: content,
            trigger: trigger
        )
        try? await UNUserNotificationCenter.current().add(request)
    }

    private static func taskIdentifierPrefix(_ taskID: UUID) -> String {
        "\(identifierPrefix)\(taskID.uuidString)."
    }

    private static func notificationBody(for task: TaskReminderTaskSnapshot) -> String {
        guard task.hasDeadline, let deadline = task.deadline else {
            return PlanoraLocalization.format(String(localized: "task_reminder_no_deadline_format"), PlanoraFormat.subjectDisplayName(task.subject))
        }
        return PlanoraLocalization.format(
            String(localized: "task_reminder_deadline_format"),
            PlanoraFormat.subjectDisplayName(task.subject),
            PlanoraFormat.monthDay(deadline)
        )
    }
}

#if os(iOS)
final class PlanoraAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        TaskReminderScheduler.configureCategories()
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let interval: TimeInterval?
        switch response.actionIdentifier {
        case TaskReminderScheduler.snoozeHourAction:
            interval = 60 * 60
        case TaskReminderScheduler.snoozeTomorrowAction:
            interval = 24 * 60 * 60
        default:
            interval = nil
        }

        guard let interval else {
            completionHandler()
            return
        }

        Task {
            await TaskReminderScheduler.snooze(content: response.notification.request.content, after: interval)
            completionHandler()
        }
    }
}
#elseif os(macOS)
final class PlanoraAppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MacMainWindowLifecycle.isTerminating = true
        return .terminateNow
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            MacMenuBarController.shared.reopenMainWindow()
        }
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        TaskReminderScheduler.configureCategories()
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let interval: TimeInterval?
        switch response.actionIdentifier {
        case TaskReminderScheduler.snoozeHourAction:
            interval = 60 * 60
        case TaskReminderScheduler.snoozeTomorrowAction:
            interval = 24 * 60 * 60
        default:
            interval = nil
        }

        guard let interval else {
            completionHandler()
            return
        }

        Task {
            await TaskReminderScheduler.snooze(content: response.notification.request.content, after: interval)
            completionHandler()
        }
    }
}
#endif

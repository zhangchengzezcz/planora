import Foundation
import Observation
import WebKit

@MainActor
@Observable
final class ManageBacWebSession: NSObject, WKNavigationDelegate, WKUIDelegate {
    enum Mode {
        case interactive
        case silent
    }

    enum Phase: Equatable {
        case idle
        case authenticating
        case verifying
        case loadingCourses
        case identifyingCurriculum
        case loadingUnits
        case loadingTasks
        case loadingTaskInstructions
        case loadingWorkspace
        case comparing
        case importing
        case completed(ManageBacImportSummary)
        case needsLogin
        case failed(ManageBacConnectionError)

        var showsOfficialLogin: Bool { self == .authenticating }
    }

    var phase: Phase = .idle {
        didSet {
            #if os(macOS)
            // Hidden WebKit views may suspend JavaScript on macOS 26. Keep
            // scheduling active only for the bounded, in-progress scan.
            switch phase {
            case .authenticating, .verifying, .loadingCourses, .identifyingCurriculum,
                 .loadingUnits, .loadingTasks, .loadingTaskInstructions, .loadingWorkspace:
                webView.configuration.preferences.inactiveSchedulingPolicy = .none
            default:
                webView.configuration.preferences.inactiveSchedulingPolicy = .suspend
            }
            #endif
        }
    }
    var courses: [ManageBacCourseRecord] = []
    var units: [ManageBacUnitRecord] = []
    var records: [ManageBacTaskRecord] = []
    var messages: [ManageBacMessageRecord] = []
    var schedule: [ManageBacScheduleRecord] = []
    var attendanceOverview: ManageBacAttendanceOverview?
    private var scheduleCoverage: ManageBacScheduleCoverage?
    var programmeText: String?
    var completedStepCount = 0
    private(set) var recoveryPhase: Phase?
    private(set) var skippedItems: [String] = []
    private var currentCourseIndex = 0

    var failedItemTitle: String? {
        switch recoveryPhase {
        case .loadingUnits:
            return courses.indices.contains(currentCourseIndex) ? courses[currentCourseIndex].name : nil
        case .loadingTasks:
            let index = currentTaskViewIndex - taskViews.count
            return courses.indices.contains(index) ? courses[index].name : taskViews[currentTaskViewIndex]
        case .loadingWorkspace:
            return currentWorkspacePathIndex == 0 ? String(localized: "Messages") : String(localized: "Timetable")
        default: return nil
        }
    }

    func retryFailedStep() {
        guard let resume = recoveryPhase else { return }
        recoveryPhase = nil
        phase = resume
        switch resume {
        case .loadingUnits:
            pageCheckTask = Task { await continueCourseDetails() }
        case .loadingTasks: loadStudentPath(taskPaths[currentTaskViewIndex])
        case .loadingWorkspace: loadStudentPath(workspacePaths[currentWorkspacePathIndex])
        case .importing: finishImport()
        default: break
        }
    }

    func skipFailedStep() {
        guard let resume = recoveryPhase else { return }
        if let title = failedItemTitle { skippedItems.append(title) }
        recoveryPhase = nil
        phase = resume
        switch resume {
        case .loadingUnits:
            currentCourseIndex += 1
            pageCheckTask = Task { await continueCourseDetails() }
        case .loadingTasks: advanceTaskPage()
        case .loadingWorkspace: advancePastWorkspacePage()
        default: break
        }
    }

    private func pause(_ error: ManageBacConnectionError) {
        let interruptedPhase = phase
        pageLoadGeneration += 1
        cancelPageCheck()
        pageLoadWatchdogTask?.cancel()
        webView.stopLoading()
        switch interruptedPhase {
        case .loadingUnits, .loadingTasks, .loadingWorkspace: recoveryPhase = interruptedPhase
        default: recoveryPhase = nil
        }
        phase = .failed(error)
    }

    @ObservationIgnored var onSnapshotReady: ((ManageBacSyncSnapshot) throws -> ManageBacImportSummary)?
    @ObservationIgnored var taskInstructionChecks: [URL: Date] = [:]
    @ObservationIgnored private var taskInstructionTask: Task<Void, Never>?
    @ObservationIgnored private(set) lazy var webView: WKWebView = makeWebView()
    @ObservationIgnored private var mode: Mode = .interactive
    private(set) var syncMode: ManageBacSyncMode = .full
    @ObservationIgnored private var expectedConnection: ManageBacConnectionSnapshot?
    @ObservationIgnored private var schoolHost: String?
    @ObservationIgnored private let taskViews = ["upcoming", "past", "overdue"]
    @ObservationIgnored private var currentTaskViewIndex = 0
    @ObservationIgnored private var pendingTaskIndices: [Int] = []
    @ObservationIgnored private var usedBatchTaskNavigation = false
    private var taskPaths: [String] {
        ManageBacSyncPolicy.taskPaths(mode: syncMode, courseIDs: courses.map(\.remoteIdentifier))
    }
    @ObservationIgnored private var workspacePaths = ["/student/notifications", "/student/timetables"]
    @ObservationIgnored private var currentWorkspacePathIndex = 0
    @ObservationIgnored private var isHandlingPage = false
    @ObservationIgnored private var needsAnotherPageCheck = false
    @ObservationIgnored private var pageCheckTask: Task<Void, Never>?
    @ObservationIgnored private var pageCheckIdentifier: UUID?
    @ObservationIgnored private var authenticationProbeTask: Task<Void, Never>?
    @ObservationIgnored private var pageLoadWatchdogTask: Task<Void, Never>?
    @ObservationIgnored private var pageLoadGeneration = 0

    func startInteractiveConnection() {
        resetForScan(mode: .interactive)
        syncMode = .full
        workspacePaths = ManageBacSyncPolicy.workspacePaths(mode: .full)
        phase = .authenticating
        guard let signInURL = URL(string: "https://signin.managebac.com/") else {
            phase = .failed(.unsupportedAddress)
            return
        }
        load(signInURL)
    }

    func startSilentSync(snapshot: ManageBacConnectionSnapshot, syncMode: ManageBacSyncMode = .full) {
        resetForScan(mode: .silent)
        self.syncMode = syncMode
        workspacePaths = ManageBacSyncPolicy.workspacePaths(mode: syncMode, defaults: .standard)
        if !workspacePaths.contains("/student/notifications") { skippedItems.append(String(localized: "Messages")) }
        if !workspacePaths.contains("/student/timetables") { skippedItems.append(String(localized: "Timetable")) }
        expectedConnection = snapshot
        guard let url = Self.schoolHomeURL(for: snapshot.schoolHost) else {
            phase = .failed(.unsupportedAddress)
            return
        }
        schoolHost = snapshot.schoolHost
        phase = .verifying
        load(url)
    }

    static func schoolHomeURL(for host: String) -> URL? {
        let host = host.lowercased()
        guard host == "managebac.com" || host.hasSuffix(".managebac.com") || host.hasSuffix(".managebac.cn"),
              host.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46 }),
              !host.split(separator: ".", omittingEmptySubsequences: false).contains(where: { $0.isEmpty }) else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/student/home"
        return components.url
    }

    func cancel() {
        recoveryPhase = nil
        pageLoadGeneration += 1
        cancelPageCheck()
        authenticationProbeTask?.cancel()
        pageLoadWatchdogTask?.cancel()
        webView.stopLoading()
        phase = .failed(.cancelled)
    }

    func teardown() {
        #if os(macOS)
        webView.configuration.preferences.inactiveSchedulingPolicy = .suspend
        #endif
        pageLoadGeneration += 1
        cancelPageCheck()
        authenticationProbeTask?.cancel()
        authenticationProbeTask = nil
        pageLoadWatchdogTask?.cancel()
        pageLoadWatchdogTask = nil
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.loadHTMLString("", baseURL: nil)
        onSnapshotReady = nil
    }

    func clearWebsiteData() async {
        teardown()
        ManageBacConnectionStorage.clear()
        let dataStore = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let storedRecords = await dataStore.dataRecords(ofTypes: types)
        let manageBacRecords = storedRecords.filter {
            $0.displayName.localizedCaseInsensitiveContains("managebac") ||
            $0.displayName.localizedCaseInsensitiveContains("faria")
        }
        await dataStore.removeData(ofTypes: types, for: manageBacRecords)
        phase = .idle
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageLoadWatchdogTask?.cancel()
        pageLoadWatchdogTask = nil
        enqueuePageCheck()
        scheduleAuthenticationProbesIfNeeded()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        scheduleAuthenticationProbesIfNeeded()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleNavigationFailure(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleNavigationFailure(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        switch phase {
        case .loadingTaskInstructions:
            handlePageLoadTimeout()
        case .loadingCourses, .loadingUnits, .loadingTasks, .loadingWorkspace, .verifying:
            pause(.invalidResponse)
        default: break
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        preferences: WKWebpagePreferences
    ) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        guard let url = navigationAction.request.url,
              url.scheme?.lowercased() == "https" else {
            return (.cancel, preferences)
        }

        // A user-tapped universal link can otherwise hand off to the installed
        // ManageBac app. Re-issuing it as a programmatic WebKit load keeps the
        // official sign-in inside Planora.
        if phase == .authenticating, navigationAction.navigationType == .linkActivated {
            webView.load(navigationAction.request)
            return (.cancel, preferences)
        }

        if phase == .authenticating {
            return (.allow, preferences)
        }

        guard navigationAction.request.httpMethod?.uppercased() == "GET",
              let host = url.host?.lowercased(),
              isManageBacHost(host) else {
            return (.cancel, preferences)
        }
        return (.allow, preferences)
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard navigationAction.targetFrame == nil,
              navigationAction.request.url?.scheme?.lowercased() == "https" else { return nil }
        webView.load(navigationAction.request)
        return nil
    }

    private func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = false
        view.allowsLinkPreview = false
        view.isInspectable = false
        return view
    }

    private func resetForScan(mode: Mode) {
        cancelPageCheck()
        webView.stopLoading()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        self.mode = mode
        courses = []
        units = []
        records = []
        messages = []
        schedule = []
        attendanceOverview = nil
        scheduleCoverage = nil
        programmeText = nil
        schoolHost = nil
        currentTaskViewIndex = 0
        pendingTaskIndices = []
        usedBatchTaskNavigation = false
        currentWorkspacePathIndex = 0
        completedStepCount = 0
        recoveryPhase = nil
        skippedItems = []
        currentCourseIndex = 0
        isHandlingPage = false
        needsAnotherPageCheck = false
        authenticationProbeTask?.cancel()
        authenticationProbeTask = nil
        pageLoadWatchdogTask?.cancel()
        pageLoadWatchdogTask = nil
        pageLoadGeneration += 1
    }

    private func enqueuePageCheck() {
        needsAnotherPageCheck = true
        guard !isHandlingPage else { return }
        isHandlingPage = true
        let identifier = UUID()
        pageCheckIdentifier = identifier
        pageCheckTask = Task {
            repeat {
                needsAnotherPageCheck = false
                await handleLoadedPage()
                guard !Task.isCancelled, pageCheckIdentifier == identifier else { return }
            } while needsAnotherPageCheck
            isHandlingPage = false
            pageCheckTask = nil
            pageCheckIdentifier = nil
        }
    }

    private func cancelPageCheck() {
        pageCheckTask?.cancel()
        pageCheckTask = nil
        pageCheckIdentifier = nil
        needsAnotherPageCheck = false
        isHandlingPage = false
        taskInstructionTask?.cancel()
        taskInstructionTask = nil
    }

    private func scheduleAuthenticationProbesIfNeeded() {
        guard phase == .authenticating || phase == .verifying else { return }
        authenticationProbeTask?.cancel()
        authenticationProbeTask = Task { [weak self] in
            for delay in [150, 350, 700, 1_200] {
                do {
                    try await Task.sleep(for: .milliseconds(delay))
                } catch {
                    return
                }
                guard let self, !Task.isCancelled,
                      self.phase == .authenticating || self.phase == .verifying else { return }
                if await self.isAuthenticatedStudentPage() {
                    guard !Task.isCancelled else { return }
                    self.enqueuePageCheck()
                    return
                }
            }
        }
    }

    private func handleLoadedPage() async {
        let generation = pageLoadGeneration
        guard let url = webView.url, let host = url.host?.lowercased() else { return }
        if isSignInPage(url) {
            phase = mode == .silent ? .needsLogin : .authenticating
            return
        }
        guard isManageBacHost(host) else {
            if phase != .authenticating { phase = .failed(.unsupportedAddress) }
            return
        }

        switch phase {
        case .authenticating, .verifying:
            let authenticated = await isAuthenticatedStudentPage()
            guard generation == pageLoadGeneration else { return }
            guard authenticated else {
                phase = mode == .silent ? .needsLogin : .authenticating
                scheduleAuthenticationProbesIfNeeded()
                return
            }
            authenticationProbeTask?.cancel()
            authenticationProbeTask = nil
            schoolHost = host
            completedStepCount = 1
            phase = .loadingCourses
            loadStudentPath("/student/classes/my")

        case .loadingCourses:
            do {
                let payload: CourseScanPayload = try await decodeJavaScript(Self.courseScript)
                guard generation == pageLoadGeneration else { return }
                courses = payload.courses
                programmeText = payload.programmeText
                completedStepCount = 2
                phase = .identifyingCurriculum
                completedStepCount = 3
                phase = .loadingUnits
                if syncMode == .quick {
                    await startLoadingTasks()
                } else {
                    await continueCourseDetails()
                }
            } catch {
                guard generation == pageLoadGeneration else { return }
                phase = .failed(.pageStructureChanged)
            }

        case .loadingUnits:
            break

        case .loadingTasks:
            do {
                let view = currentTaskViewIndex < taskViews.count ? taskViews[currentTaskViewIndex] : "course"
                let payload: ManageBacScanPayload = try await decodeJavaScript(
                    Self.taskScript,
                    arguments: ["sourceView": view]
                )
                guard generation == pageLoadGeneration else { return }
                guard payload.pageRecognized else {
                    pause(.pageStructureChanged)
                    return
                }
                records.append(contentsOf: payload.records)
                advanceTaskPage()
            } catch {
                guard generation == pageLoadGeneration else { return }
                pause(.pageStructureChanged)
            }
        case .loadingWorkspace:
            do {
                if syncMode == .full && workspacePaths[currentWorkspacePathIndex] == "/student/notifications" {
                    let _: Bool = try await decodeJavaScript(Self.notificationHistoryScript)
                    guard generation == pageLoadGeneration else { return }
                }
                let payload: WorkspaceScanPayload = try await decodeJavaScript(
                    Self.workspaceScript,
                    arguments: ["courseRecords": encodedCourseArguments]
                )
                guard generation == pageLoadGeneration else { return }
                messages.append(contentsOf: payload.messages)
                schedule.append(contentsOf: payload.schedule)
                if let overview = payload.attendanceOverview { attendanceOverview = overview }
                if let coverage = payload.scheduleCoverage { scheduleCoverage = coverage }
                currentWorkspacePathIndex += 1
                if currentWorkspacePathIndex < workspacePaths.count {
                    loadStudentPath(workspacePaths[currentWorkspacePathIndex])
                } else {
                    completedStepCount = 6
                    finishImport()
                }
            } catch {
                guard generation == pageLoadGeneration else { return }
                pause(.pageStructureChanged)
            }
        default:
            break
        }
    }

    private func startLoadingTasks() async {
        let generation = pageLoadGeneration
        completedStepCount = 4
        phase = .loadingTasks
        let paths = taskPaths
        guard !paths.isEmpty else {
            readTaskInstructions()
            return
        }
        usedBatchTaskNavigation = true
        let taskRequests: [[String: Any]] = paths.enumerated().map { offset, path in
            [
                "index": offset,
                "path": path,
                "sourceView": offset < taskViews.count ? taskViews[offset] : "course"
            ]
        }
        if let batchResults: [BatchTaskScanResult] = try? await decodeJavaScript(
            Self.batchTaskScript,
            arguments: ["taskRequests": taskRequests],
            watchdogSeconds: 18
        ) {
            guard generation == pageLoadGeneration, !Task.isCancelled else { return }
            var recognized = Set<Int>()
            for item in batchResults.sorted(by: { $0.index < $1.index }) where item.pageRecognized {
                recognized.insert(item.index)
                records.append(contentsOf: item.records)
            }
            pendingTaskIndices = (0..<paths.count).filter { !recognized.contains($0) }
        } else {
            guard generation == pageLoadGeneration, !Task.isCancelled else { return }
            pendingTaskIndices = Array(0..<paths.count)
        }
        if pendingTaskIndices.isEmpty {
            readTaskInstructions()
        } else {
            let next = pendingTaskIndices.removeFirst()
            currentTaskViewIndex = next
            loadStudentPath(paths[next])
        }
    }

    private func advanceTaskPage() {
        if usedBatchTaskNavigation {
            if !pendingTaskIndices.isEmpty {
                let next = pendingTaskIndices.removeFirst()
                currentTaskViewIndex = next
                loadStudentPath(taskPaths[next])
            } else {
                readTaskInstructions()
            }
            return
        }
        currentTaskViewIndex += 1
        if currentTaskViewIndex < taskPaths.count {
            loadStudentPath(taskPaths[currentTaskViewIndex])
        } else {
            readTaskInstructions()
        }
    }

    private func readTaskInstructions() {
        guard let schoolHost else { advanceToWorkspace(); return }
        let urls = ManageBacTaskInstructions.syncURLs(for: records, schoolHost: schoolHost, mode: syncMode,
                                                       checked: taskInstructionChecks)
        guard !urls.isEmpty else { advanceToWorkspace(); return }
        phase = .loadingTaskInstructions
        let generation = pageLoadGeneration
        let budget = syncMode == .quick ? 5_000 : 10_000
        taskInstructionTask = Task { [weak self] in
            guard let self else { return }
            let results: [ManageBacTaskInstructions.BatchResult]? = try? await self.decodeJavaScript(
                ManageBacTaskInstructions.batchScript,
                arguments: ["taskURLs": urls.map(\.absoluteString), "budgetMilliseconds": budget],
                contentWorld: .defaultClient, watchdogSeconds: budget / 1_000 + 2
            )
            guard !Task.isCancelled, self.pageLoadGeneration == generation,
                  self.phase == .loadingTaskInstructions else { return }
            let received = Dictionary((results ?? []).map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
            let now = Date()
            for index in self.records.indices {
                guard let url = ManageBacTaskInstructions.destination(self.records[index].detailURL, schoolHost: schoolHost),
                      let result = received[url.absoluteString] else { continue }
                self.records[index].instructionsCheckedAt = now
                if let text = ManageBacTaskInstructions.normalized(result.instructions) {
                    self.records[index].instructions = text
                    self.records[index].instructionsFromDetail = true
                }
            }
            self.taskInstructionTask = nil
            self.advanceToWorkspace()
        }
    }

    private func advanceToWorkspace() {
        completedStepCount = 5
        currentWorkspacePathIndex = 0
        guard let firstPath = workspacePaths.first else {
            completedStepCount = 6
            finishImport()
            return
        }
        phase = .loadingWorkspace
        loadStudentPath(firstPath)
    }

    private func applyCourseDetail(_ detail: CourseDetailPayload, at index: Int) {
        let course = courses[index]
        courses[index].teacherNames = Array(Set(course.teacherNames + detail.teacherNames)).sorted()
        if course.programmeText == nil {
            courses[index].programmeText = detail.programmeText
        }
        units.append(contentsOf: detail.units)
    }

    private func continueCourseDetails() async {
        let generation = pageLoadGeneration
        while currentCourseIndex < courses.count {
            let batchStart = currentCourseIndex
            let batchEnd = min(courses.count, batchStart + 6)
            let batchRequests: [[String: String]] = (batchStart..<batchEnd).compactMap { idx in
                let course = courses[idx]
                guard let detailURL = course.detailURL, !detailURL.isEmpty else { return nil }
                return ["courseIdentifier": course.remoteIdentifier, "detailURL": detailURL]
            }
            if batchRequests.isEmpty {
                currentCourseIndex = batchEnd
                continue
            }
            if let payloads: [CourseDetailPayload] = try? await decodeJavaScript(
                Self.courseDetailsScript,
                arguments: ["courseRequests": batchRequests]
            ), payloads.count == batchRequests.count {
                guard generation == pageLoadGeneration, !Task.isCancelled else { return }
                let byID = Dictionary(payloads.map { ($0.courseIdentifier, $0) }, uniquingKeysWith: { first, _ in first })
                if (batchRequests.allSatisfy { byID[$0["courseIdentifier"] ?? ""] != nil }) {
                    for idx in batchStart..<batchEnd {
                        let id = courses[idx].remoteIdentifier
                        if let detail = byID[id] { applyCourseDetail(detail, at: idx) }
                    }
                    currentCourseIndex = batchEnd
                    continue
                }
            }
            guard generation == pageLoadGeneration, !Task.isCancelled else { return }
            while currentCourseIndex < batchEnd {
                let course = courses[currentCourseIndex]
                guard let detailURL = course.detailURL, !detailURL.isEmpty else {
                    currentCourseIndex += 1
                    continue
                }
                do {
                    let payloads: [CourseDetailPayload] = try await decodeJavaScript(
                        Self.courseDetailsScript,
                        arguments: ["courseRequests": [["courseIdentifier": course.remoteIdentifier, "detailURL": detailURL]]]
                    )
                    guard generation == pageLoadGeneration, !Task.isCancelled else { return }
                    guard let detail = payloads.first(where: { $0.courseIdentifier == course.remoteIdentifier }) else {
                        pause(.invalidResponse)
                        return
                    }
                    applyCourseDetail(detail, at: currentCourseIndex)
                } catch {
                    guard generation == pageLoadGeneration else { return }
                    pause(.pageStructureChanged)
                    return
                }
                currentCourseIndex += 1
            }
        }
        guard generation == pageLoadGeneration, !Task.isCancelled else { return }
        await startLoadingTasks()
    }

    private var encodedCourseArguments: [[String: Any]] {
        courses.map { course in
            [
                "remoteIdentifier": course.remoteIdentifier,
                "name": course.name,
                "teacherNames": course.teacherNames
            ]
        }
    }

    private func advancePastWorkspacePage() {
        // Notifications and timetables are optional school modules. A layout
        // change in one module must not discard the core course/task snapshot.
        currentWorkspacePathIndex += 1
        if currentWorkspacePathIndex < workspacePaths.count {
            loadStudentPath(workspacePaths[currentWorkspacePathIndex])
        } else {
            completedStepCount = 6
            finishImport()
        }
    }

    private func finishImport() {
        guard let schoolHost, let onSnapshotReady else {
            phase = .failed(.invalidResponse)
            return
        }
        do {
            if mode == .silent, expectedConnection?.belongsToSameConnection(as: ManageBacConnectionStorage.load()) != true {
                phase = .needsLogin
                return
            }
            phase = .comparing
            completedStepCount = 7
            phase = .importing
            let snapshot = ManageBacSyncSnapshot(
                schoolHost: schoolHost,
                programmeText: programmeText,
                courses: courses,
                units: units,
                tasks: records,
                messages: messages,
                schedule: schedule,
                attendanceOverview: attendanceOverview,
                scheduleCoverage: scheduleCoverage
            )
            let summary = try onSnapshotReady(snapshot)
            let detection = ManageBacProgrammeDetector.detect(
                programmeText: programmeText,
                courses: courses
            )
            completedStepCount = 9
            ManageBacConnectionStorage.save(
                ManageBacConnectionSnapshot(
                    schoolHost: schoolHost,
                    lastSyncDate: Date(),
                    courseCount: summary.courseCount,
                    taskCount: records.count,
                    detectedCurriculumRawValue: detection.curriculum?.rawValue,
                    detectionConfidenceRawValue: detection.confidence.rawValue,
                    skippedItems: skippedItems,
                    attendanceOverview: summary.attendanceOverview,
                    connectionID: mode == .silent ? expectedConnection?.connectionID : UUID(),
                    lastFullSyncDate: syncMode == .full ? Date() : expectedConnection?.lastFullSyncDate,
                    lastSyncMode: syncMode
                )
            )
            phase = .completed(summary)
        } catch {
            recoveryPhase = .importing
            phase = .failed(.importFailed(error.localizedDescription))
        }
    }

    private func loadStudentPath(_ path: String) {
        guard let schoolHost, let url = URL(string: "https://\(schoolHost)\(path)") else {
            phase = .failed(.unsupportedAddress)
            return
        }
        load(url)
    }

    private func load(_ url: URL) {
        pageLoadWatchdogTask?.cancel()
        pageLoadGeneration += 1
        let generation = pageLoadGeneration
        webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
        pageLoadWatchdogTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(20))
            } catch {
                return
            }
            guard let self, self.pageLoadGeneration == generation else { return }
            self.handlePageLoadTimeout()
        }
    }

    private func handlePageLoadTimeout() {
        pageLoadWatchdogTask = nil
        if phase == .loadingTaskInstructions {
            pageLoadGeneration += 1
            cancelPageCheck()
            advanceToWorkspace()
            return
        }
        pause(.invalidResponse)
    }

    private func isAuthenticatedStudentPage() async -> Bool {
        guard let url = webView.url,
              let host = url.host?.lowercased(),
              isManageBacHost(host),
              url.path.hasPrefix("/student"),
              !url.path.localizedCaseInsensitiveContains("login"),
              !url.path.localizedCaseInsensitiveContains("sign_in") else { return false }

        let result = try? await webView.callAsyncJavaScript(
            "return Boolean(document.readyState !== 'loading' && location.pathname.startsWith('/student') && !document.querySelector('input[type=\"password\"]') && (document.querySelector('main') || document.querySelector('a[href*=\"/student/tasks_and_deadlines\"]') || document.querySelector('a[href*=\"/student/classes\"]')));",
            arguments: [:],
            in: nil,
            contentWorld: .page
        )
        return result as? Bool == true
    }

    private func decodeJavaScript<T: Decodable>(
        _ script: String,
        arguments: [String: Any] = [:],
        contentWorld: WKContentWorld? = nil,
        watchdogSeconds: Int? = nil
    ) async throws -> T {
        let generation = pageLoadGeneration
        pageLoadWatchdogTask?.cancel()
        pageLoadWatchdogTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(watchdogSeconds ?? (script == Self.notificationHistoryScript ? 55 : 30))) }
            catch { return }
            guard let self, self.pageLoadGeneration == generation else { return }
            self.handlePageLoadTimeout()
        }
        defer {
            if generation == pageLoadGeneration { pageLoadWatchdogTask?.cancel() }
        }
        let result = try await webView.callAsyncJavaScript(
            script,
            arguments: arguments,
            in: nil,
            contentWorld: contentWorld ?? .page
        )
        guard let json = result as? String, let data = json.data(using: .utf8) else {
            throw ManageBacConnectionError.invalidResponse
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func isSignInPage(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        return host == "signin.managebac.com" || (!url.path.hasPrefix("/student/") && host.contains("signin"))
    }

    private func isManageBacHost(_ host: String) -> Bool {
        host == "managebac.com" || host.hasSuffix(".managebac.com") || host.hasSuffix(".managebac.cn")
    }

    private func handleNavigationFailure(_ error: Error) {
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        pause(.invalidResponse)
    }

    private struct CourseScanPayload: Codable {
        var programmeText: String?
        var courses: [ManageBacCourseRecord]
    }

    private struct CourseDetailPayload: Codable {
        var courseIdentifier: String
        var programmeText: String?
        var teacherNames: [String]
        var units: [ManageBacUnitRecord]
    }

    private struct WorkspaceScanPayload: Codable {
        var messages: [ManageBacMessageRecord]
        var schedule: [ManageBacScheduleRecord]
        var attendanceOverview: ManageBacAttendanceOverview?
        var scheduleCoverage: ManageBacScheduleCoverage?
    }

    private struct BatchTaskScanResult: Codable {
        var index: Int
        var pageRecognized: Bool
        var records: [ManageBacTaskRecord]
    }

    static let courseScript = #"""
    const normalize = value => (value || '').replace(/\s+/g, ' ').trim();
    const absolute = value => { try { return new URL(value, location.origin).href; } catch (_) { return ''; } };
    const coursePath = /^\/student\/classes\/([^/?#]+)\/?$/;
    const courseMap = new Map();

    const courseContainer = link => {
      let node = link.parentElement;
      for (let depth = 0; node && depth < 8; depth += 1, node = node.parentElement) {
        const text = normalize(node.textContent);
        const links = Array.from(node.querySelectorAll('a[href]')).filter(item => {
          try { return coursePath.test(new URL(item.getAttribute('href'), location.origin).pathname); } catch (_) { return false; }
        });
        const courseIDs = new Set(links.map(item => new URL(item.getAttribute('href'), location.origin).pathname));
        if (courseIDs.size === 1 && /\bUnits?\b/i.test(text) && /\bTasks?\b/i.test(text) && text.length < 2500) return node;
      }
      return link.closest('article,li,tr,[class*=card]') || link.parentElement;
    };

    const readDocument = (doc, pageURL) => {
      if (doc.querySelector('input[type="password"]')) throw new Error('Course session expired');
      const content = doc.querySelector('main') || doc.body;
      for (const link of content.querySelectorAll('a[href]')) {
        if (link.closest('nav,aside,header')) continue;
        const href = link.getAttribute('href') || '';
        const url = (() => { try { return new URL(href, pageURL); } catch (_) { return null; } })();
        const match = url?.pathname.match(coursePath);
        if (!match || url.origin !== location.origin || ['all', 'my'].includes(match[1].toLowerCase())) continue;
        const name = normalize(link.textContent);
        if (!name || /^(classes|browse all classes|my classes)$/i.test(name)) continue;
        const container = courseContainer(link);
        const teacherNames = Array.from(container?.querySelectorAll('a[href^="javascript:void"],[class*=teacher],[data-role=teacher]') || [])
          .map(node => normalize(node.textContent))
          .filter(value => value && !/^(more information|classes?|units?|tasks?|updates?)$/i.test(value));
        const existing = courseMap.get(match[1]);
        courseMap.set(match[1], {
          remoteIdentifier: match[1],
          name: existing?.name?.startsWith('HS ') ? existing.name : name,
          teacherNames: [...new Set([...(existing?.teacherNames || []), ...teacherNames])],
          detailURL: url.href,
          programmeText: null
        });
      }
    };

    readDocument(document, location.href);
    const paginationURLs = [...new Set(Array.from(document.querySelectorAll('a[href*="/student/classes/my?page="]'))
      .map(link => absolute(link.getAttribute('href')))
      .filter(url => url && new URL(url).origin === location.origin))];
    if (paginationURLs.length > 10) throw new Error('Course pagination limit exceeded');
    const pages = await Promise.allSettled(paginationURLs.map(async url => {
      const controller = new AbortController();
      const timeout = setTimeout(() => controller.abort(), 6000);
      try {
        const response = await fetch(url, { method: 'GET', credentials: 'same-origin', signal: controller.signal, headers: { 'Accept': 'text/html' } });
        if (!response.ok) throw new Error(`HTTP ${response.status}`);
        return { html: await response.text(), url: response.url || url };
      } finally {
        clearTimeout(timeout);
      }
    }));
    for (const page of pages) {
      if (page.status !== 'fulfilled') throw new Error('Course pagination failed');
      const doc = new DOMParser().parseFromString(page.value.html, 'text/html');
      if (doc.querySelector('input[type="password"]') || !new URL(page.value.url).pathname.startsWith('/student/classes')) throw new Error('Course session expired');
      readDocument(doc, page.value.url);
    }
    const main = document.querySelector('main') || document.body;
    if (!courseMap.size && !/my classes|no classes|我的课程|我的班级|暂无课程/i.test(normalize(main?.textContent))) {
      throw new Error('Unrecognized course page');
    }
    const programmeText = normalize(main?.querySelector('[class*=programme],[class*=program],[class*=year-group],[data-testid*=programme],nav[aria-label*=breadcrumb]')?.textContent)
      || normalize(Array.from(courseMap.values()).map(course => course.name).join(' '))
      || null;
    return JSON.stringify({ programmeText, courses: Array.from(courseMap.values()) });
    """#

    static let courseDetailsScript = #"""
    const requests = Array.isArray(courseRequests) ? courseRequests : [];
    const fixtures = typeof courseHTMLFixtures !== 'undefined' && Array.isArray(courseHTMLFixtures)
      ? courseHTMLFixtures
      : [];
    const normalize = value => (value || '').replace(/\s+/g, ' ').trim();
    const absolute = (value, base) => { try { return new URL(value, base || location.origin).href; } catch (_) { return ''; } };
    const unitPath = /\/(?:units?|unit[-_]?plans?|unit-planners?)\/([^/?#]+)/i;
    const collectionPath = /\/(?:units?|tasks[-_]?and[-_]?units|unit[-_]?plans?|unit-planners?)\/?$/i;
    const ignoredIDs = new Set(['all', 'active', 'archived', 'current', 'grid', 'index', 'my']);

    const readPage = (html, pageURL, courseID) => {
      const doc = new DOMParser().parseFromString(html, 'text/html');
      if (doc.querySelector('input[type="password"]') || !new URL(pageURL).pathname.startsWith('/student/')) {
        throw new Error('Course session expired');
      }
      const teacherSelectors = [
        '[class*=teacher]', '[data-role=teacher]', '[data-testid*=teacher]',
        '[aria-label*=teacher]', 'a[href*="/users/"]', 'a[href*="/teachers/"]'
      ].join(',');
      const teacherNames = Array.from(doc.querySelectorAll(teacherSelectors))
        .map(node => normalize(node.textContent))
        .filter(value => value && value.length < 100);
      const units = [];
      const seen = new Set();
      const addUnit = (container, link, explicitID) => {
        const href = link?.getAttribute('href') || '';
        const detailURL = absolute(href, pageURL);
        const path = (() => { try { return new URL(detailURL).pathname; } catch (_) { return ''; } })();
        const match = path.match(unitPath);
        const remoteIdentifier = normalize(explicitID || match?.[1]);
        if (!remoteIdentifier || ignoredIDs.has(remoteIdentifier.toLowerCase()) || seen.has(remoteIdentifier)) return;
        const title = normalize(
          container?.querySelector('[data-testid*=title],h1,h2,h3,h4,h5,[class*=title],[class*=name]')?.textContent ||
          link?.textContent
        );
        if (!title || /^(units?|tasks\s*&\s*units|view all)$/i.test(title)) return;
        seen.add(remoteIdentifier);
        const times = Array.from(container?.querySelectorAll('time') || []);
        const progressText = normalize(container?.querySelector('[class*=progress],[data-testid*=progress],[aria-label*=progress]')?.textContent);
        const progressMatch = progressText.match(/(\d+(?:\.\d+)?)\s*%/);
        const unitTeachers = Array.from(container?.querySelectorAll(teacherSelectors) || [])
          .map(node => normalize(node.textContent)).filter(Boolean);
        units.push({
          remoteIdentifier,
          courseIdentifier: courseID,
          title,
          detailURL: detailURL || null,
          startDateText: times[0]?.getAttribute('datetime') || null,
          endDateText: times[1]?.getAttribute('datetime') || null,
          officialProgress: progressMatch ? Number(progressMatch[1]) / 100 : null,
          teacherNames: [...new Set(unitTeachers)]
        });
      };

      for (const link of doc.querySelectorAll('a[href]')) {
        const detailURL = absolute(link.getAttribute('href'), pageURL);
        const path = (() => { try { return new URL(detailURL).pathname; } catch (_) { return ''; } })();
        if (!unitPath.test(path)) continue;
        const container = link.closest('[data-unit-id],[data-testid*=unit],article,li,tr,[class*=unit],[class*=card]') || link.parentElement;
        addUnit(container, link, container?.dataset?.unitId);
      }
      for (const container of doc.querySelectorAll('[data-unit-id],[data-testid*=unit-card],[data-testid*=unit-grid-item]')) {
        addUnit(container, container.querySelector('a[href]'), container.dataset.unitId);
      }

      const collectionURLs = Array.from(doc.querySelectorAll('a[href]'))
        .map(link => absolute(link.getAttribute('href'), pageURL))
        .filter(value => {
          try { return collectionPath.test(new URL(value).pathname); } catch (_) { return false; }
        });
      const programmeText = normalize(doc.querySelector('[class*=programme],[class*=program],[class*=year-group],[data-testid*=programme],nav[aria-label*=breadcrumb]')?.textContent) || null;
      return {
        programmeText,
        teacherNames: [...new Set(teacherNames)],
        units,
        collectionURLs: [...new Set(collectionURLs)]
      };
    };

    const fetchHTML = async url => {
      const controller = new AbortController();
      const timeout = setTimeout(() => controller.abort(), 5000);
      try {
        const response = await fetch(url, {
          method: 'GET',
          credentials: 'same-origin',
          redirect: 'follow',
          signal: controller.signal,
          headers: { 'Accept': 'text/html,application/xhtml+xml' }
        });
        if (!response.ok) throw new Error(`HTTP ${response.status}`);
        return { html: await response.text(), url: response.url || url };
      } finally {
        clearTimeout(timeout);
      }
    };

    const scanCourse = async request => {
      const courseIdentifier = normalize(request.courseIdentifier);
      const empty = { courseIdentifier, programmeText: null, teacherNames: [], units: [] };
      try {
        const fixture = fixtures.find(item => item.courseIdentifier === courseIdentifier);
        const overview = fixture
          ? { html: fixture.html, url: request.detailURL }
          : await fetchHTML(request.detailURL);
        const first = readPage(overview.html, overview.url, courseIdentifier);
        const extraURLs = fixture ? [] : first.collectionURLs.filter(url => url !== overview.url).slice(0, 2);
        const extraResults = await Promise.allSettled(extraURLs.map(fetchHTML));
        const pages = [first];
        for (const result of extraResults) {
          if (result.status === 'fulfilled') {
            pages.push(readPage(result.value.html, result.value.url, courseIdentifier));
          } else {
            throw new Error('Course unit page could not be read');
          }
        }
        const teacherNames = [...new Set(pages.flatMap(page => page.teacherNames))];
        const unitMap = new Map();
        for (const unit of pages.flatMap(page => page.units)) {
          unitMap.set(`${unit.courseIdentifier}|${unit.remoteIdentifier}`, unit);
        }
        return {
          courseIdentifier,
          programmeText: pages.map(page => page.programmeText).find(Boolean) || null,
          teacherNames,
          units: [...unitMap.values()]
        };
      } catch (error) {
        throw error;
      }
    };

    const results = new Array(requests.length);
    let nextIndex = 0;
    const worker = async () => {
      while (nextIndex < requests.length) {
        const current = nextIndex++;
        results[current] = await scanCourse(requests[current]);
      }
    };
    await Promise.all(Array.from({ length: Math.max(1, Math.min(6, requests.length)) }, worker));
    return JSON.stringify(results);
    """#

    private static let taskParserCore = #"""
    const normalize = value => (value || '').replace(/\s+/g, ' ').trim();
    const absolute = value => { try { return new URL(value, location.origin).href; } catch (_) { return ''; } };
    const parseTasksDocument = (doc, pagePathname, currentSourceView) => {
      const main = doc.querySelector('main, #main-content');
      if (!main || doc.querySelector('input[type="password"]')) {
        return { records: [], pageRecognized: false };
      }
      const taskPath = /\/student\/classes\/([^/?#]+)\/core_tasks\/([^/?#]+)/i;
      const candidates = [];
      const seen = new Set();
      const isCourseTaskList = currentSourceView === 'course'
        && /\/student\/classes\/[^/]+\/core_tasks\/?$/.test(pagePathname);
      const sectionHeadings = isCourseTaskList
        ? Array.from(main.querySelectorAll('h2,h3,[role="heading"]')).filter(node =>
            !node.closest('.short-assignment,.f-task-tile,[data-task-id],article,tr,li,nav,aside'))
        : [];
      const isInCompletedSection = container => {
        if (!container) return false;
        let heading = null;
        for (const candidate of sectionHeadings) {
          if (container.contains(candidate)) continue;
          if (candidate.compareDocumentPosition(container) & Node.DOCUMENT_POSITION_FOLLOWING) heading = candidate;
        }
        return !!heading && /^completed(?:\s*\(\d+\))?$/i.test(normalize(heading.textContent));
      };

      const readableContainer = link => {
        const preferred = link.closest('.short-assignment,.f-task-tile,[data-task-id],[data-deadline-id],article,tr,li,[class*=task-card],[class*=deadline-card]');
        if (preferred) return preferred;
        let node = link.parentElement;
        for (let depth = 0; node && depth < 7; depth += 1, node = node.parentElement) {
          const links = Array.from(node.querySelectorAll('a[href]')).filter(item => taskPath.test(absolute(item.getAttribute('href'))));
          const text = normalize(node.textContent);
          if (links.length === 1 && text.length >= normalize(link.textContent).length + 6 && text.length < 1800) return node;
        }
        return link.parentElement;
      };

      const displayDate = container => {
        const time = container?.querySelector('time');
        const explicit = time?.getAttribute('datetime')
          || container?.querySelector('[data-deadline]')?.getAttribute('data-deadline')
          || container?.querySelector('[data-date]')?.getAttribute('data-date');
        if (explicit) return explicit;

        const parseCandidate = raw => {
          const text = normalize(raw).replace(/^(?:due|deadline)\s*[:\-]?\s*/i, '');
          if (!text) return null;
          const match = text.match(/\b(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+(\d{1,2}),?\s+(?:(\d{4})\s*,?\s*)?(\d{1,2}:\d{2})\s*(AM|PM)/i);
          const twentyFourHour = text.match(/\b(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+(\d{1,2}),?\s+(?:(\d{4})\s*,?\s*)?(\d{1,2}:\d{2})(?!\s*(?:AM|PM))/i);
          const parts = match || twentyFourHour;
          if (!parts) return null;

          const now = new Date();
          let year = Number(parts[3] || now.getFullYear());
          let parsed = new Date(`${parts[1]} ${parts[2]}, ${year} ${parts[4]}${match ? ` ${parts[5]}` : ''}`);
          if (!parts[3] && !Number.isNaN(parsed.valueOf())) {
            const halfYear = 183 * 24 * 60 * 60 * 1000;
            if (currentSourceView === 'upcoming' && parsed.valueOf() < now.valueOf() - halfYear) year += 1;
            if ((currentSourceView === 'past' || currentSourceView === 'overdue') && parsed.valueOf() > now.valueOf() + halfYear) year -= 1;
            parsed = new Date(`${parts[1]} ${parts[2]}, ${year} ${parts[4]}${match ? ` ${parts[5]}` : ''}`);
          }
          return Number.isNaN(parsed.valueOf()) ? null : parsed.toISOString();
        };

        const dateNodes = container?.querySelectorAll(
          '.f-tile__description span, [class*=deadline] time, [class*=deadline] span, [class*=due] time, [class*=due] span, [class*=date] time, [class*=date] span'
        ) || [];
        for (const node of dateNodes) {
          const parsed = parseCandidate(node.textContent);
          if (parsed) return parsed;
        }
        const badge = container?.querySelector('.date-badge');
        const clock = normalize(container?.querySelector('.due-date')?.textContent).match(/\d{1,2}:\d{2}\s*(?:AM|PM)/i);
        if (badge && clock) {
          const parsed = parseCandidate(`${normalize(badge.querySelector('.month')?.textContent)} ${normalize(badge.querySelector('.day')?.textContent)}, ${clock[0]}`);
          if (parsed) return parsed;
        }
        return parseCandidate(container?.textContent);
      };

      for (const link of main.querySelectorAll('a[href]')) {
        const href = link.getAttribute('href') || '';
        const detailURL = absolute(href);
        if (!detailURL || new URL(detailURL).origin !== location.origin || link.closest('nav,aside,header')) continue;
        const match = (() => { try { return new URL(detailURL).pathname.match(taskPath); } catch (_) { return null; } })();
        if (!match) continue;
        const title = normalize(link.textContent);
        if (!title || /^(tasks?|all tasks)$/i.test(title)) continue;
        const courseIdentifier = match[1];
        const taskIdentifier = match[2];
        const remoteIdentifier = `${courseIdentifier}:${taskIdentifier}`;
        if (seen.has(remoteIdentifier)) continue;
        seen.add(remoteIdentifier);
        const container = readableContainer(link);
        const classLink = Array.from(container?.querySelectorAll('a[href]') || []).find(item => {
          try { return new URL(item.getAttribute('href'), location.origin).pathname === `/student/classes/${courseIdentifier}`; } catch (_) { return false; }
        });
        const unitLink = container?.querySelector('a[href*="/units/"]');
        const unitMatch = (() => { try { return new URL(unitLink?.getAttribute('href'), location.origin).pathname.match(/\/units\/([^/?#]+)/); } catch (_) { return null; } })();
        const results = Array.from(container?.querySelectorAll('.task-score,.f-task-score') || []);
        const gradeText = results.flatMap(result => Array.from(result.querySelectorAll('.grade,h1,h2,h3,h4,h5,h6,[class*=grade]')))
          .map(node => normalize(node.textContent)).find(text => text && !/^(N\/A|not assessed yet)$/i.test(text)) || null;
        const pointsMatch = results.flatMap(result => Array.from(result.querySelectorAll('.points,p,[class*=points],[class*=score-value]')))
          .map(node => normalize(node.textContent).match(/(-?\d+(?:\.\d+)?)\s*\/\s*(-?\d+(?:\.\d+)?)/)).find(Boolean);
        const binaryComplete = results.some(result => Array.from([result, ...result.querySelectorAll('span,div,p,strong')]).some(node =>
          !node.closest('a,button,h1,h2,h3,h4,h5,h6') &&
          /^(complete|completed)$/i.test(normalize(node.textContent))
        )) || (results.length === 0 && Array.from(container?.querySelectorAll('span,div,p,strong') || []).some(node =>
          !node.children.length && !node.closest('a,button,h1,h2,h3,h4,h5,h6,[class*=comment]') &&
          /^(complete|completed)$/i.test(normalize(node.textContent))
        ));
        const explicitIncomplete = currentSourceView === 'course' && results.some(result =>
          /^(incomplete|not submitted|missing)$/i.test(normalize(result.textContent)));
        const explicitUngraded = currentSourceView === 'course' && results.some(result =>
          /^(not assessed yet|not assessed|ungraded|N\/A)$/i.test(normalize(result.textContent)));
        const completed = binaryComplete || isInCompletedSection(container);
        const instructionsNode = container?.querySelector('[data-task-description], [data-task-instructions], .task-description, .assignment-description');
        const instructions = ((instructionsNode?.innerText ?? instructionsNode?.textContent) ?? '').trim();
        candidates.push({
          remoteIdentifier,
          title,
          subject: normalize(classLink?.textContent) || (currentSourceView === 'course' ? normalize(main.querySelector('h1')?.textContent) : ''),
          deadlineText: displayDate(container),
          detailURL,
          sourceView: currentSourceView,
          courseIdentifier,
          unitIdentifier: unitMatch?.[1] || null,
          remoteStatus: completed ? 'completed' : (explicitIncomplete ? 'incomplete' : (['upcoming','past','overdue'].includes(currentSourceView) ? currentSourceView : 'unknown')),
          statusIsAuthoritative: currentSourceView === 'course' && (completed || explicitIncomplete),
          assessmentIsAuthoritative: currentSourceView === 'course' && (explicitUngraded || Boolean(gradeText || pointsMatch)),
          instructions: instructions && instructions.length <= 12000 ? instructions : null,
          remoteGradeText: gradeText,
          remoteScoreEarned: pointsMatch ? Number(pointsMatch[1]) : null,
          remoteScorePossible: pointsMatch ? Number(pointsMatch[2]) : null
        });
      }
      const text = normalize(main?.innerText || main?.textContent).toLowerCase();
      const emptyState = /no\s+(upcoming|past|overdue|tasks?)/.test(text);
      const coursePage = currentSourceView === 'course' && /\/student\/classes\/[^/]+\/core_tasks\/?$/.test(pagePathname)
        && Array.from(main.querySelectorAll('h2')).some(node => /^all tasks$/i.test(normalize(node.textContent)));
      const pageRecognized = emptyState || candidates.length > 0 || coursePage;
      return { records: candidates, pageRecognized };
    };
    """#

    static let batchTaskScript = taskParserCore + #"""
    const requests = Array.isArray(taskRequests) ? taskRequests : [];
    const results = new Array(requests.length);
    let nextIndex = 0;
    const worker = async () => {
      while (nextIndex < requests.length) {
        const current = nextIndex++;
        const item = requests[current];
        const fallback = { index: item.index, pageRecognized: false, records: [] };
        const controller = new AbortController();
        const timeout = setTimeout(() => controller.abort(), 5000);
        try {
          const target = new URL(item.path, location.origin);
          if (target.origin !== location.origin) {
            results[current] = fallback;
            continue;
          }
          const response = await fetch(target.href, {
            method: 'GET',
            credentials: 'same-origin',
            redirect: 'follow',
            signal: controller.signal,
            headers: { 'Accept': 'text/html,application/xhtml+xml' }
          });
          if (!response.ok) {
            results[current] = fallback;
            continue;
          }
          const finalURL = new URL(response.url || target.href, location.origin);
          if (finalURL.origin !== location.origin || !finalURL.pathname.startsWith('/student/')) {
            results[current] = fallback;
            continue;
          }
          const html = await response.text();
          const doc = new DOMParser().parseFromString(html, 'text/html');
          const parsed = parseTasksDocument(doc, finalURL.pathname, String(item.sourceView || '').toLowerCase());
          results[current] = { index: item.index, pageRecognized: parsed.pageRecognized, records: parsed.records };
        } catch (_) {
          results[current] = fallback;
        } finally {
          clearTimeout(timeout);
        }
      }
    };
    await Promise.all(Array.from({ length: Math.max(1, Math.min(6, requests.length)) }, worker));
    return JSON.stringify(results);
    """#

    static let taskScript = taskParserCore + #"""
    const currentSourceView = String(sourceView || '').toLowerCase();
    const main = document.querySelector('main, #main-content');
    if (!main || document.querySelector('input[type="password"]')) {
      return JSON.stringify({ records: [], pageRecognized: false });
    }
    // didFinish can precede responsive result rendering on older WebKit.
    let previousResults = '';
    let stableResults = 0;
    for (let attempt = 0; attempt < 10; attempt++) {
      await new Promise(resolve => setTimeout(resolve, 250));
      const currentResults = Array.from(main.querySelectorAll('.task-score,.f-task-score'))
        .map(node => normalize(node.textContent)).join('|');
      stableResults = currentResults === previousResults ? stableResults + 1 : 0;
      previousResults = currentResults;
      if (stableResults >= 3) break;
    }
    return JSON.stringify(parseTasksDocument(document, location.pathname, currentSourceView));
    """#

    // The current website lazily appends Previous Notifications as this pane scrolls.
    // Never open notification links: opening one can mark the school record as read.
    static let notificationHistoryScript = #"""
    const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
    const started = Date.now();
    let pane;
    while (Date.now() - started < 8000) {
      if (document.querySelector('input[type="password"]')) throw new Error('Login expired');
      pane = document.querySelector('.mn-timeline-wrapper');
      if (pane?.querySelector('a[href*="/student/notifications/"]')) break;
      const main = document.querySelector('main, #main-content');
      if (/no notifications|no messages/i.test(main?.textContent || '')) return JSON.stringify(true);
      await pause(120);
    }
    if (!pane?.querySelector('a[href*="/student/notifications/"]')) throw new Error('Notification list not recognized');
    const initialTop = pane.scrollTop;
    const count = () => pane.querySelectorAll('a[href*="/student/notifications/"]').length;
    try {
      for (let batch = 0; batch < 500; batch++) {
        if (Date.now() - started > 45000) throw new Error('Notification history timed out');
        const before = count();
        // Scroll only the list, never click its mark-read or star controls.
        pane.scrollTop = Math.max(0, pane.scrollHeight - pane.clientHeight);
        pane.dispatchEvent(new Event('scroll', { bubbles: true }));
        let changed = false;
        for (let attempt = 0; attempt < 25; attempt++) {
          await pause(120);
          if (!pane.isConnected || document.querySelector('input[type="password"]')) throw new Error('Notification session changed');
          if (count() > before) { changed = true; break; }
        }
        if (changed) continue;
        if (pane.querySelector('[aria-busy="true"], .loading, .spinner, [role="alert"]')) {
          throw new Error('Notification history did not finish loading');
        }
        return JSON.stringify(true);
      }
      throw new Error('Notification history limit exceeded');
    } finally {
      if (pane.isConnected) pane.scrollTop = initialTop;
    }
    """#

    static let workspaceScript = #"""
    const normalize = value => (value || '').replace(/\s+/g, ' ').trim();
    const absolute = value => { try { return new URL(value, location.origin).href; } catch (_) { return ''; } };
    const courses = Array.isArray(courseRecords) ? courseRecords : [];
    const messages = [];
    const schedule = [];
    let attendancePeriod = null;
    let scheduleCoverage = null;
    const path = location.pathname;

    const nearestRow = (link, pattern, maxLength = 3000) => {
      const preferred = link.closest('.mn-item,article,li,tr,[data-testid*=notification],[class*=notification-item],[class*=notification-row]');
      if (preferred) return preferred;
      let node = link.parentElement;
      for (let depth = 0; node && depth < 8; depth += 1, node = node.parentElement) {
        const matchingLinks = Array.from(node.querySelectorAll('a[href]')).filter(item => pattern.test(absolute(item.getAttribute('href'))));
        const text = normalize(node.textContent);
        if (matchingLinks.length === 1 && text.length > 12 && text.length < maxLength) return node;
      }
      return link.parentElement;
    };

    const dateToISO = raw => {
      if (!raw) return null;
      const clean = normalize(raw);
      const withYear = /\b\d{4}\b/.test(clean) ? clean : `${clean}, ${new Date().getFullYear()}`;
      const parsed = new Date(withYear);
      return Number.isNaN(parsed.valueOf()) ? clean : parsed.toISOString();
    };

    if (path.startsWith('/student/notifications')) {
      const notificationPath = /\/student\/notifications\/(\d+)/;
      const links = Array.from(document.querySelectorAll('a[href]')).filter(link => notificationPath.test(absolute(link.getAttribute('href'))));
      if (!links.length && /loading/i.test(document.body.innerText || '')) {
        await new Promise(resolve => {
          const started = Date.now();
          const timer = setInterval(() => {
            const ready = Array.from(document.querySelectorAll('a[href]')).some(link => notificationPath.test(absolute(link.getAttribute('href'))));
            if (ready || Date.now() - started > 8000) {
              clearInterval(timer);
              resolve();
            }
          }, 200);
        });
      }
      const seen = new Set();
      for (const link of document.querySelectorAll('a[href]')) {
        const detailURL = absolute(link.getAttribute('href'));
        const match = (() => { try { return new URL(detailURL).pathname.match(notificationPath); } catch (_) { return null; } })();
        if (!match || new URL(detailURL).origin !== location.origin || seen.has(match[1])) continue;
        seen.add(match[1]);
        const row = nearestRow(link, notificationPath);
        const rowText = normalize(row?.textContent);
        if (!rowText) continue;
        const metadataNode = normalize(row?.querySelector('.author-name-secondary')?.textContent) || Array.from(row?.querySelectorAll('p,small,span,div') || [])
          .map(node => normalize(node.textContent))
          .find(value => value.split('·').length >= 3 && value.length < 300);
        const metadata = (metadataNode || '').split('·').map(normalize).filter(Boolean);
        const courseName = metadata[0] || '';
        const senderName = metadata[1] || '';
        const dateText = metadata[2] || normalize(row?.querySelector('time')?.textContent);
        const course = courses.find(item => courseName && normalize(item.name).toLowerCase() === courseName.toLowerCase());
        let title = normalize(row?.querySelector('.author-name strong,h1,h2,h3,h4,[class*=title]')?.textContent);
        if (!title || title === courseName) {
          const taskTitle = rowText.match(/^((?:New|Updated) Task:\s*.*?):\s+.+?\s+has just/i);
          const discussionTitle = rowText.match(/^(.*?):\s+.+?\s+has posted/i);
          title = normalize(taskTitle?.[1] || discussionTitle?.[1] || rowText.split(/(?<=[.!?])\s/)[0]);
        }
        messages.push({
          remoteIdentifier: match[1],
          title,
          bodyPreview: rowText,
          senderName,
          publishedDateText: dateToISO(dateText),
          isUnread: Boolean(row?.matches('.unread,[data-unread="true"]') || row?.querySelector('.unread,[data-unread="true"]')),
          courseIdentifier: course?.remoteIdentifier || null,
          detailURL
        });
      }
    }

    if (path.startsWith('/student/timetables')) {
      const findTable = () => Array.from(document.querySelectorAll('table')).find(item => /\bPeriod\b/i.test(item.innerText) && /\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)\b/i.test(item.innerText));
      if (!findTable()) {
        await new Promise(resolve => {
          const started = Date.now();
          const timer = setInterval(() => {
            if (findTable() || Date.now() - started > 8000) { clearInterval(timer); resolve(); }
          }, 200);
        });
      }
      const table = findTable();
      if (!table) throw new Error('Timetable has not loaded');
      const rows = Array.from(table?.querySelectorAll('tr') || []);
      const headerCells = Array.from(rows[0]?.querySelectorAll('th,td') || []);
      const rangeText = normalize(document.querySelector('input[aria-label*=date i],input[value*=" - "]')?.value || document.querySelector('input[value*=" - "]')?.value);
      const fallbackYear = Number(rangeText.match(/\b(20\d{2})\b/)?.[1] || new Date().getFullYear());
      const headers = headerCells.slice(1).map((cell, index) => {
        const raw = normalize(cell.textContent);
        const match = raw.match(/(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+(\d{1,2})/i);
        if (match) return `${match[1]} ${match[2]}, ${fallbackYear}`;
        const start = rangeText.match(/(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+(\d{1,2}),?\s+(20\d{2})/i);
        if (!start) return null;
        const date = new Date(`${start[1]} ${start[2]}, ${start[3]}`);
        date.setDate(date.getDate() + index);
        return date.toISOString().slice(0, 10);
      });
      const timePattern = /(\d{1,2}:\d{2}\s*(?:AM|PM))\s*-\s*(\d{1,2}:\d{2}\s*(?:AM|PM))/i;
      if (headers.length >= 5 && headers.every(Boolean)) {
        const start = new Date(`${headers[0]} 00:00:00`);
        if (!Number.isNaN(start.valueOf()) && start.getDay() === 1) {
          const end = new Date(start);
          end.setDate(end.getDate() + 7);
          attendancePeriod = { periodStart: start.toISOString(), periodEnd: end.toISOString() };
        }
      }
      const attendanceForCell = cell => {
        // Inspect lesson containers, never coloured assignment-count badges.
        const containers = [cell, ...cell.querySelectorAll('div,a,section')].filter(node =>
          timePattern.test(normalize(node.textContent)) && node.getBoundingClientRect().height > 30);
        const statusPattern = /\b(present|late|absent|unrecorded|not[-_ ]recorded|tbd)\b/i;
        for (const node of containers) {
          const semantic = [node.getAttribute('data-attendance-status'), node.getAttribute('data-status'),
            node.getAttribute('aria-label'), node.getAttribute('title'), node.className].join(' ');
          const match = semantic.match(statusPattern);
          if (match) return /recorded|tbd/i.test(match[1]) ? 'unrecorded' : match[1].toLowerCase();
        }
        const colorStatus = value => {
          const colorSpace = /^color\((?:srgb|display-p3)\s/i;
          const normalized = colorSpace.test(value) ? value.replace(colorSpace, '') : value;
          const components = normalized?.match(/[\d.]+/g)?.map(Number);
          if (!components || components.length < 3 || (components.length > 3 && components[3] < 0.1)) return null;
          const scale = colorSpace.test(value) ? 255 : 1;
          const [r, g, b] = components.map(component => component * scale);
          const spread = Math.max(r, g, b) - Math.min(r, g, b);
          if (spread < 4) return null;
          if (g > r + 3 && g > b + 3) return 'present';
          if (r > b + 10 && g > b + 5 && Math.abs(r - g) < spread * 0.85) return 'late';
          if (r > g + 4 && r > b + 4 && Math.abs(g - b) < spread * 0.65) return 'absent';
          return null;
        };
        // ManageBac's timetable legend defines the lesson background, not task badges.
        for (const node of containers.reverse()) {
          const style = getComputedStyle(node);
          const status = colorStatus(style.backgroundColor) || colorStatus(style.borderTopColor);
          if (status) return status;
        }
        return 'unrecorded';
      };
      const normalizedCourseName = value => normalize(value)
        .replace(/^HS\s+/i, '')
        .replace(/\s*\(Grade\s+\d+\)\s*$/i, '')
        .trim();
      const toISO = (day, time) => {
        if (!day || !time) return null;
        const parsed = new Date(`${day} ${time}`);
        return Number.isNaN(parsed.valueOf()) ? null : parsed.toISOString();
      };
      const seen = new Set();
      let fullyRead = rows.some(row => /^\d+$/.test(normalize(row.querySelector('th,td')?.textContent)))
        && /\b20\d{2}\b/.test(rangeText) && headers.length >= 1 && headers.every(Boolean);
      const contiguousDates = headers.every((day, index) => {
        if (index === 0) return true;
        const expected = new Date(`${headers[index - 1]} 00:00:00`);
        expected.setDate(expected.getDate() + 1);
        return expected.valueOf() === new Date(`${day} 00:00:00`).valueOf();
      });
      for (const row of rows.slice(1)) {
        const cells = Array.from(row.querySelectorAll('th,td'));
        const period = normalize(cells[0]?.textContent);
        if (!/^\d+$/.test(period)) continue;
        if (cells.length !== headers.length + 1) fullyRead = false;
        for (let index = 1; index < cells.length && index <= headers.length; index += 1) {
          const cell = cells[index];
          const cellText = normalize(cell?.textContent);
          const timeMatch = cellText.match(timePattern);
          if (!timeMatch) {
            if (cellText && !/^(—|-|free|no class)$/i.test(cellText)) fullyRead = false;
            continue;
          }
          let details = normalize(cellText.replace(timePattern, ''));
          const course = courses
            .map(item => ({ ...item, shortName: normalizedCourseName(item.name) }))
            .filter(item => item.shortName && details.toLowerCase().includes(item.shortName.toLowerCase()))
            .sort((a, b) => b.shortName.length - a.shortName.length)[0];
          const title = course?.shortName || normalize(details.replace(/\bGrade\s+\d+\b/i, '').replace(/^\d+\s+/, ''));
          const teachers = Array.from(new Set((course?.teacherNames || []).filter(name => details.toLowerCase().includes(normalize(name).toLowerCase()))));
          if (course) details = normalize(details.replace(new RegExp(course.shortName.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'i'), ''));
          for (const teacher of teachers) details = normalize(details.replace(new RegExp(teacher.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'i'), ''));
          details = normalize(details.replace(/\bGrade\s+\d+\b/i, '').replace(/^\d+\s+/, ''));
          const startDateText = toISO(headers[index - 1], timeMatch[1]);
          const endDateText = toISO(headers[index - 1], timeMatch[2]);
          if (!startDateText || !endDateText || !title) { fullyRead = false; continue; }
          const remoteIdentifier = [headers[index - 1], period, course?.remoteIdentifier || title, timeMatch[1]].join('|');
          if (seen.has(remoteIdentifier)) continue;
          seen.add(remoteIdentifier);
          schedule.push({
            remoteIdentifier,
            title,
            courseIdentifier: course?.remoteIdentifier || null,
            startDateText,
            endDateText,
            location: details || null,
            teacherNames: teachers,
            attendanceStatus: attendanceForCell(cell),
            detailURL: null
          });
        }
      }
      if (fullyRead && contiguousDates && !table.querySelector('[aria-busy="true"],.loading')) {
        const start = new Date(`${headers[0]} 00:00:00`);
        const end = new Date(`${headers[headers.length - 1]} 00:00:00`);
        end.setDate(end.getDate() + 1);
        if (!Number.isNaN(end.valueOf())) {
          scheduleCoverage = { start: start.toISOString(), end: end.toISOString(), isComplete: true };
        }
      }
    }
    let attendanceOverview = null;
    if (path.startsWith('/student/timetables')) {
      const title = 'Weekly Class Attendance';
      const findHeading = () => Array.from(document.querySelectorAll('h1,h2,h3,h4,h5,h6,strong,p,span,div'))
        .find(node => normalize(node.textContent) === title && node.getBoundingClientRect().height > 0);
      if (!findHeading()) {
        const toggle = Array.from(document.querySelectorAll('button,[role="button"]')).find(node =>
          /^(details)(\s+details)?$/i.test(normalize(node.getAttribute('aria-label') || node.textContent)));
        if (toggle) {
          toggle.click();
          await new Promise(resolve => {
            const started = Date.now();
            const timer = setInterval(() => {
              if (findHeading() || Date.now() - started > 3000) { clearInterval(timer); resolve(); }
            }, 100);
          });
        }
      }
      const heading = findHeading();
      if (heading) {
        let node = heading;
        for (let depth = 0; depth < 5 && node; depth += 1, node = node.parentElement) {
          const text = normalize(node.innerText || node.textContent);
          const tail = text.slice(text.indexOf(title) + title.length, text.indexOf(title) + title.length + 220);
          const matches = Array.from(tail.matchAll(/(\d+)\s*(Present|Late|Absent|Unrecorded|Not Recorded|TBD)\b/gi));
          if (!matches.length) continue;
          attendanceOverview = { present: 0, late: 0, absent: 0, unrecorded: 0, ...(attendancePeriod || {}) };
          for (const match of matches) {
            const status = /tbd|recorded/i.test(match[2]) ? 'unrecorded' : match[2].toLowerCase();
            attendanceOverview[status] += Number(match[1]);
          }
          break;
        }
      }
    }
    return JSON.stringify({ messages, schedule, attendanceOverview, scheduleCoverage });
    """#
}

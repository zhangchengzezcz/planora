#if os(macOS)
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import Observation
import ScreenCaptureKit
import UniformTypeIdentifiers

struct WritingDisplayOption: Identifiable, Hashable {
    let id: CGDirectDisplayID
    let name: String
    let width: Int
    let height: Int
    let scaleFactor: CGFloat
    let isPrimary: Bool

    var pixelWidth: Int {
        Int((Double(width) * Double(max(1.0, scaleFactor))).rounded())
    }

    var pixelHeight: Int {
        Int((Double(height) * Double(max(1.0, scaleFactor))).rounded())
    }
}

enum WritingRecordingState: Equatable {
    case idle
    case recording(projectID: UUID)
    case paused(projectID: UUID)

    var projectID: UUID? {
        switch self {
        case .idle: nil
        case .recording(let id), .paused(let id): id
        }
    }

    var isRecording: Bool {
        if case .recording = self { return true }
        return false
    }

    var isPaused: Bool {
        if case .paused = self { return true }
        return false
    }

    var isActive: Bool {
        self != .idle
    }
}

@MainActor
@Observable
final class WritingProcessController {
    static let shared = WritingProcessController()

    let storage: WritingProcessStorage
    var projects: [WritingProject] = []
    var activeProjectID: UUID?
    var recordingState: WritingRecordingState = .idle
    var availableDisplays: [WritingDisplayOption] = []
    var selectedDisplayID: CGDirectDisplayID?
    var hasScreenPermission: Bool = CGPreflightScreenCaptureAccess()
    var hasInputPermission: Bool = CGPreflightListenEventAccess()
    var lastCaptureDate: Date?
    var sessionElapsedSeconds: Int = 0
    var sessionKeyPresses: Int = 0
    var sessionMouseClicks: Int = 0
    var sessionMouseScrolls: Int = 0
    var sessionMouseDistancePx: Int = 0
    var sessionAppUsageSeconds: [String: Int] = [:]
    var currentForegroundAppName: String?
    var secondsUntilNextCapture: Int = 0
    var isCapturingFrame: Bool = false
    var isScreenLockedOrAsleep: Bool = false
    var lastError: String?

    @ObservationIgnored private var tickTimer: Timer?
    @ObservationIgnored private var workspaceObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var distributedObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var appObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var pendingSaveWork: Task<Void, Never>?
    @ObservationIgnored private var globalInputMonitor: Any?
    @ObservationIgnored private var localInputMonitor: Any?
    @ObservationIgnored private var lastMousePoint: NSPoint?
    @ObservationIgnored private var distanceRemainder: Double = 0
    @ObservationIgnored private var scrollRemainderPt: Double = 0

    init(storage: WritingProcessStorage = WritingProcessStorage()) {
        self.storage = storage
        self.projects = storage.loadProjects()
        self.activeProjectID = projects.first?.id
        installSystemObservers()
    }

    deinit {
        tickTimer?.invalidate()
        if let globalInputMonitor { NSEvent.removeMonitor(globalInputMonitor) }
        if let localInputMonitor { NSEvent.removeMonitor(localInputMonitor) }
        let wsCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers { wsCenter.removeObserver(observer) }
        let distCenter = DistributedNotificationCenter.default()
        for observer in distributedObservers { distCenter.removeObserver(observer) }
        let appCenter = NotificationCenter.default
        for observer in appObservers { appCenter.removeObserver(observer) }
    }

    var activeProject: WritingProject? {
        guard let activeProjectID else { return projects.first }
        return projects.first { $0.id == activeProjectID } ?? projects.first
    }

    var recordingProject: WritingProject? {
        guard let id = recordingState.projectID else { return nil }
        return projects.first { $0.id == id }
    }

    func refreshPermission() {
        hasScreenPermission = CGPreflightScreenCaptureAccess()
        hasInputPermission = CGPreflightListenEventAccess()
    }

    func refreshPermissionLive() async {
        refreshPermission()
        guard !hasScreenPermission else { return }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            if !content.displays.isEmpty {
                hasScreenPermission = true
            }
        } catch {
            // Keep existing status quietly without surfacing spurious permission probe errors.
        }
    }

    @discardableResult
    func requestPermission() -> Bool {
        let granted = CGRequestScreenCaptureAccess()
        hasScreenPermission = granted || CGPreflightScreenCaptureAccess()
        return hasScreenPermission
    }

    @discardableResult
    func requestInputPermission() -> Bool {
        let granted = CGRequestListenEventAccess()
        hasInputPermission = granted || CGPreflightListenEventAccess()
        if recordingState.isRecording {
            startInputMonitoring()
        }
        return hasInputPermission
    }

    func resetStaleScreenPermissionAndRequest() {
        Self.resetTCCEntry(service: "ScreenCapture")
        _ = requestPermission()
        openScreenRecordingSettings()
    }

    func resetStaleInputPermissionAndRequest() {
        Self.resetTCCEntry(service: "ListenEvent")
        _ = requestInputPermission()
        openInputMonitoringSettings()
    }

    private nonisolated static func resetTCCEntry(service: String) {
        guard let bundleID = Bundle.main.bundleIdentifier, !bundleID.isEmpty else { return }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        proc.arguments = ["reset", service, bundleID]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()
    }

    func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func openInputMonitoringSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    func refreshDisplays() async {
        await refreshPermissionLive()
        let screensByID: [CGDirectDisplayID: NSScreen] = Dictionary(
            NSScreen.screens.compactMap { screen in
                guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                    return nil
                }
                return (CGDirectDisplayID(number.uint32Value), screen)
            },
            uniquingKeysWith: { first, _ in first }
        )
        let mainDisplayID = CGMainDisplayID()

        if hasScreenPermission {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let options = content.displays.map { display in
                    let screen = screensByID[display.displayID]
                    let isMain = display.displayID == mainDisplayID
                    let fallbackName = isMain
                        ? Self.localized("Main Display", "主显示器")
                        : Self.localized("Display \(display.displayID)", "显示器 \(display.displayID)")
                    return WritingDisplayOption(
                        id: display.displayID,
                        name: screen?.localizedName ?? fallbackName,
                        width: max(64, display.width),
                        height: max(64, display.height),
                        scaleFactor: screen?.backingScaleFactor ?? 2.0,
                        isPrimary: isMain
                    )
                }.sorted { lhs, rhs in
                    if lhs.isPrimary != rhs.isPrimary { return lhs.isPrimary }
                    return lhs.id < rhs.id
                }
                if !options.isEmpty {
                    availableDisplays = options
                    if selectedDisplayID == nil || !options.contains(where: { $0.id == selectedDisplayID }) {
                        selectedDisplayID = options.first?.id
                    }
                    return
                }
            } catch {
                lastError = error.localizedDescription
            }
        }

        let fallback = NSScreen.screens.compactMap { screen -> WritingDisplayOption? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            let displayID = CGDirectDisplayID(number.uint32Value)
            return WritingDisplayOption(
                id: displayID,
                name: screen.localizedName,
                width: max(64, Int(screen.frame.width)),
                height: max(64, Int(screen.frame.height)),
                scaleFactor: screen.backingScaleFactor,
                isPrimary: displayID == mainDisplayID
            )
        }.sorted { lhs, rhs in
            if lhs.isPrimary != rhs.isPrimary { return lhs.isPrimary }
            return lhs.id < rhs.id
        }
        availableDisplays = fallback
        if selectedDisplayID == nil || !fallback.contains(where: { $0.id == selectedDisplayID }) {
            selectedDisplayID = fallback.first?.id
        }
    }

    // MARK: - Project & Frame Management

    @discardableResult
    func createProject(
        title: String,
        linkedTaskID: UUID? = nil,
        linkedTaskTitle: String? = nil,
        intervalSeconds: Int = 60
    ) -> WritingProject {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let project = WritingProject(
            title: trimmed.isEmpty ? Self.localized("Untitled Essay", "未命名写作项目") : trimmed,
            linkedTaskID: linkedTaskID,
            linkedTaskTitle: linkedTaskTitle,
            intervalSeconds: intervalSeconds
        )
        projects.insert(project, at: 0)
        activeProjectID = project.id
        persist(project)
        return project
    }

    func renameProject(id: UUID, newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = projects.firstIndex(where: { $0.id == id }) else { return }
        projects[index].title = trimmed
        projects[index].updatedAt = .now
        persist(projects[index])
    }

    func updateInterval(projectID: UUID, intervalSeconds: Int) {
        guard let index = projects.firstIndex(where: { $0.id == projectID }) else { return }
        let clamped = WritingProject.clampedInterval(intervalSeconds)
        projects[index].intervalSeconds = clamped
        projects[index].updatedAt = .now
        if recordingState.projectID == projectID {
            secondsUntilNextCapture = min(max(1, secondsUntilNextCapture), clamped)
        }
        persist(projects[index])
    }

    func deleteProject(id: UUID) {
        if recordingState.projectID == id {
            stopRecording()
        }
        projects.removeAll { $0.id == id }
        try? storage.deleteProject(id: id)
        if activeProjectID == id {
            activeProjectID = projects.first?.id
        }
    }

    func toggleFrameIncluded(projectID: UUID, frameID: UUID) {
        guard let pIndex = projects.firstIndex(where: { $0.id == projectID }),
              let fIndex = projects[pIndex].frames.firstIndex(where: { $0.id == frameID }) else { return }
        projects[pIndex].frames[fIndex].isIncluded.toggle()
        projects[pIndex].updatedAt = .now
        persist(projects[pIndex])
    }

    func setFrameIncluded(projectID: UUID, frameID: UUID, included: Bool) {
        guard let pIndex = projects.firstIndex(where: { $0.id == projectID }),
              let fIndex = projects[pIndex].frames.firstIndex(where: { $0.id == frameID }) else { return }
        projects[pIndex].frames[fIndex].isIncluded = included
        projects[pIndex].updatedAt = .now
        persist(projects[pIndex])
    }

    func updateFrameNote(projectID: UUID, frameID: UUID, note: String) {
        guard let pIndex = projects.firstIndex(where: { $0.id == projectID }),
              let fIndex = projects[pIndex].frames.firstIndex(where: { $0.id == frameID }) else { return }
        projects[pIndex].frames[fIndex].note = note
        projects[pIndex].updatedAt = .now
        persist(projects[pIndex])
    }

    func selectAllFrames(projectID: UUID) {
        guard let index = projects.firstIndex(where: { $0.id == projectID }) else { return }
        if WritingProcessStorage.selectAllFrames(in: &projects[index]) > 0 {
            persist(projects[index])
        }
    }

    func deselectAllFrames(projectID: UUID) {
        guard let index = projects.firstIndex(where: { $0.id == projectID }) else { return }
        if WritingProcessStorage.deselectAllFrames(in: &projects[index]) > 0 {
            persist(projects[index])
        }
    }

    func invertFrameSelection(projectID: UUID) {
        guard let index = projects.firstIndex(where: { $0.id == projectID }) else { return }
        if WritingProcessStorage.invertSelection(in: &projects[index]) > 0 {
            persist(projects[index])
        }
    }

    func deleteFrame(projectID: UUID, frameID: UUID) {
        guard let pIndex = projects.firstIndex(where: { $0.id == projectID }),
              let fIndex = projects[pIndex].frames.firstIndex(where: { $0.id == frameID }) else { return }
        let removed = projects[pIndex].frames.remove(at: fIndex)
        projects[pIndex].deletedTimestamps.append(removed.capturedAt)
        projects[pIndex].deletedTimestamps.sort()
        projects[pIndex].updatedAt = .now
        storage.deleteFrameFile(projectID: projectID, fileName: removed.fileName)
        persist(projects[pIndex])
    }

    @discardableResult
    func deleteExcludedFrames(projectID: UUID) -> Int {
        guard let index = projects.firstIndex(where: { $0.id == projectID }) else { return 0 }
        let removed = storage.removeExcludedFrames(from: &projects[index])
        if removed > 0 {
            persist(projects[index])
        }
        return removed
    }

    func setAppUsageConsent(projectID: UUID, authorized: Bool) {
        guard let index = projects.firstIndex(where: { $0.id == projectID }) else { return }
        if projects[index].appUsageTrackingAuthorized != authorized {
            projects[index].appUsageTrackingAuthorized = authorized
            projects[index].updatedAt = .now
            persist(projects[index])
        }
    }

    // MARK: - Recording Controls

    func startRecording(projectID: UUID) async {
        await refreshPermissionLive()
        if !hasScreenPermission {
            _ = requestPermission()
            await refreshPermissionLive()
            if !hasScreenPermission {
                lastError = Self.localized(
                    "Screen Recording permission is required to capture full-screen writing frames.",
                    "需要授予「屏幕录制」权限才能采集完整桌面写作画面。"
                )
                return
            }
        }

        if availableDisplays.isEmpty {
            await refreshDisplays()
        }

        if recordingState.isActive && recordingState.projectID != projectID {
            stopRecording()
        }

        guard let project = projects.first(where: { $0.id == projectID }) else { return }
        activeProjectID = projectID
        lastError = nil
        sessionElapsedSeconds = 0
        resetSessionInputCounters()
        secondsUntilNextCapture = project.intervalSeconds
        recordingState = .recording(projectID: projectID)
        startInputMonitoring()
        startTickTimer()

        await captureFrame(for: projectID)
    }

    func pauseRecording() {
        guard case .recording(let projectID) = recordingState else { return }
        stopInputMonitoring()
        flushSessionElapsed(for: projectID)
        recordingState = .paused(projectID: projectID)
    }

    func resumeRecording() {
        guard case .paused(let projectID) = recordingState else { return }
        refreshPermission()
        recordingState = .recording(projectID: projectID)
        if secondsUntilNextCapture <= 0 {
            let interval = projects.first(where: { $0.id == projectID })?.intervalSeconds ?? 60
            secondsUntilNextCapture = interval
        }
        startInputMonitoring()
        startTickTimer()
    }

    func stopRecording() {
        stopInputMonitoring()
        if let projectID = recordingState.projectID {
            flushSessionElapsed(for: projectID)
        }
        tickTimer?.invalidate()
        tickTimer = nil
        recordingState = .idle
        sessionElapsedSeconds = 0
        resetSessionInputCounters()
        secondsUntilNextCapture = 0
    }

    func captureNow(projectID: UUID) async {
        refreshPermission()
        if !hasScreenPermission {
            _ = requestPermission()
            if !hasScreenPermission {
                lastError = Self.localized(
                    "Screen Recording permission is required to capture screenshots.",
                    "需要「屏幕录制」权限才能进行补拍截屏。"
                )
                return
            }
        }
        if availableDisplays.isEmpty {
            await refreshDisplays()
        }
        await captureFrame(for: projectID)
        if case .recording(let activeID) = recordingState, activeID == projectID {
            let interval = projects.first(where: { $0.id == projectID })?.intervalSeconds ?? 60
            secondsUntilNextCapture = interval
        }
    }

    private func startTickTimer() {
        tickTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleTick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }

    private func handleTick() {
        guard case .recording(let projectID) = recordingState else { return }
        guard !isScreenLockedOrAsleep else { return }

        sessionElapsedSeconds += 1
        secondsUntilNextCapture -= 1

        if let project = projects.first(where: { $0.id == projectID }), project.appUsageTrackingAuthorized {
            if let appName = Self.activeForegroundAppName() {
                currentForegroundAppName = appName
                sessionAppUsageSeconds[appName, default: 0] += 1
            }
        } else {
            currentForegroundAppName = nil
        }

        if secondsUntilNextCapture <= 0 {
            let interval = projects.first(where: { $0.id == projectID })?.intervalSeconds ?? 60
            secondsUntilNextCapture = interval
            if !isCapturingFrame {
                Task { @MainActor [weak self] in
                    await self?.captureFrame(for: projectID)
                }
            }
        }
    }

    private func resetSessionInputCounters() {
        sessionKeyPresses = 0
        sessionMouseClicks = 0
        sessionMouseScrolls = 0
        sessionMouseDistancePx = 0
        sessionAppUsageSeconds = [:]
        currentForegroundAppName = nil
        lastMousePoint = nil
        distanceRemainder = 0
        scrollRemainderPt = 0
    }

    private static func activeForegroundAppName() -> String? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let raw = app.localizedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let raw, !raw.isEmpty { return raw }
        let bundle = app.bundleURL?.deletingPathExtension().lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        if let bundle, !bundle.isEmpty { return bundle }
        return app.bundleIdentifier
    }

    private func startInputMonitoring() {
        stopInputMonitoring()
        hasInputPermission = CGPreflightListenEventAccess()
        if let pid = recordingState.projectID,
           let idx = projects.firstIndex(where: { $0.id == pid }),
           hasInputPermission,
           !projects[idx].keyboardTelemetryAuthorized {
            projects[idx].keyboardTelemetryAuthorized = true
        }
        lastMousePoint = NSEvent.mouseLocation
        distanceRemainder = 0
        scrollRemainderPt = 0

        var mask: NSEvent.EventTypeMask = [
            .leftMouseDown, .rightMouseDown, .otherMouseDown,
            .scrollWheel, .mouseMoved,
            .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
        ]
        if hasInputPermission {
            mask.insert(.keyDown)
        }

        globalInputMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handleInputEvent(event)
        }
        localInputMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handleInputEvent(event)
            return event
        }
    }

    private func stopInputMonitoring() {
        if let monitor = globalInputMonitor {
            NSEvent.removeMonitor(monitor)
            globalInputMonitor = nil
        }
        if let monitor = localInputMonitor {
            NSEvent.removeMonitor(monitor)
            localInputMonitor = nil
        }
        lastMousePoint = nil
        distanceRemainder = 0
        scrollRemainderPt = 0
    }

    private func handleInputEvent(_ event: NSEvent) {
        guard recordingState.isRecording, !isScreenLockedOrAsleep else { return }
        switch event.type {
        case .keyDown:
            if !event.isARepeat {
                sessionKeyPresses += 1
            }
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            sessionMouseClicks += 1
        case .scrollWheel:
            guard event.momentumPhase.isEmpty else { return }
            if event.hasPreciseScrollingDeltas {
                if event.phase == .began {
                    sessionMouseScrolls += 1
                    scrollRemainderPt = 0
                } else {
                    scrollRemainderPt += abs(event.scrollingDeltaY) + abs(event.scrollingDeltaX)
                    while scrollRemainderPt >= 45.0 {
                        scrollRemainderPt -= 45.0
                        sessionMouseScrolls += 1
                    }
                }
            } else if abs(event.deltaY) + abs(event.deltaX) > 0 {
                sessionMouseScrolls += 1
            }
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            let pt = NSEvent.mouseLocation
            if let prev = lastMousePoint {
                let dx = pt.x - prev.x
                let dy = pt.y - prev.y
                let dist = hypot(dx, dy)
                if dist > 0 && dist < 2000.0 {
                    distanceRemainder += dist
                    let whole = Int(distanceRemainder)
                    if whole > 0 {
                        distanceRemainder -= Double(whole)
                        sessionMouseDistancePx += whole
                    }
                }
            }
            lastMousePoint = pt
        default:
            break
        }
    }

    private func applySessionMetricsToProject(at index: Int) -> Bool {
        let hasDelta = sessionElapsedSeconds > 0
            || sessionKeyPresses > 0
            || sessionMouseClicks > 0
            || sessionMouseScrolls > 0
            || sessionMouseDistancePx > 0
            || !sessionAppUsageSeconds.isEmpty
        guard hasDelta else { return false }

        if sessionElapsedSeconds > 0 {
            projects[index].totalActiveSeconds += sessionElapsedSeconds
            projects[index].inputTrackedSeconds += sessionElapsedSeconds
            sessionElapsedSeconds = 0
        }
        if sessionKeyPresses > 0 {
            projects[index].inputKeyPresses += sessionKeyPresses
            projects[index].keyboardTelemetryAuthorized = true
            sessionKeyPresses = 0
        }
        if sessionMouseClicks > 0 {
            projects[index].inputMouseClicks += sessionMouseClicks
            sessionMouseClicks = 0
        }
        if sessionMouseScrolls > 0 {
            projects[index].inputMouseScrolls += sessionMouseScrolls
            sessionMouseScrolls = 0
        }
        if sessionMouseDistancePx > 0 {
            projects[index].inputMouseDistancePx += sessionMouseDistancePx
            sessionMouseDistancePx = 0
        }
        if !sessionAppUsageSeconds.isEmpty {
            for (appName, secs) in sessionAppUsageSeconds where secs > 0 {
                projects[index].appUsageSeconds[appName, default: 0] += secs
            }
            projects[index].appUsageTrackingAuthorized = true
            sessionAppUsageSeconds = [:]
        }
        if hasInputPermission {
            projects[index].keyboardTelemetryAuthorized = true
        }
        return true
    }

    func flushActiveSessionMetrics() {
        if let projectID = recordingState.projectID {
            flushSessionElapsed(for: projectID)
        }
    }

    private func flushSessionElapsed(for projectID: UUID) {
        guard let index = projects.firstIndex(where: { $0.id == projectID }) else { return }
        if applySessionMetricsToProject(at: index) {
            projects[index].updatedAt = .now
            persist(projects[index])
        }
    }

    private func captureFrame(for projectID: UUID) async {
        guard !isCapturingFrame, !isScreenLockedOrAsleep else { return }
        isCapturingFrame = true
        defer { isCapturingFrame = false }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let chosenDisplay = content.displays.first(where: { $0.displayID == selectedDisplayID })
                ?? content.displays.first(where: { $0.displayID == CGMainDisplayID() })
                ?? content.displays.first

            guard let scDisplay = chosenDisplay else {
                lastError = Self.localized("No active display found.", "未检测到可用的显示器。")
                return
            }

            let matchingOption = availableDisplays.first(where: { $0.id == scDisplay.displayID })
            let scale = matchingOption?.scaleFactor
                ?? NSScreen.screens.first(where: {
                    ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == scDisplay.displayID
                })?.backingScaleFactor
                ?? 2.0

            let rawPixelW = Int((Double(scDisplay.width) * Double(max(1.0, scale))).rounded())
            let rawPixelH = Int((Double(scDisplay.height) * Double(max(1.0, scale))).rounded())
            let targetSize = WritingProcessStorage.evenDimensions(sourceWidth: rawPixelW, sourceHeight: rawPixelH, maxWidth: 1920)

            let filter = SCContentFilter(display: scDisplay, excludingWindows: [])
            let config = SCStreamConfiguration()
            config.width = targetSize.width
            config.height = targetSize.height
            config.showsCursor = true
            config.scalesToFit = true

            let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let now = Date.now
            let frameID = UUID()
            let storage = self.storage

            let saved = try await Task.detached(priority: .utility) {
                try Self.writeImage(
                    cgImage,
                    projectID: projectID,
                    frameID: frameID,
                    capturedAt: now,
                    storage: storage
                )
            }.value

            guard let index = projects.firstIndex(where: { $0.id == projectID }) else { return }
            let frame = WritingFrame(
                id: frameID,
                fileName: saved.fileName,
                capturedAt: now,
                width: cgImage.width,
                height: cgImage.height,
                byteSize: saved.byteSize,
                isIncluded: true,
                note: "",
                displayName: matchingOption?.name
            )
            projects[index].frames.append(frame)
            if recordingState.isRecording && recordingState.projectID == projectID {
                _ = applySessionMetricsToProject(at: index)
            }
            projects[index].updatedAt = now
            lastCaptureDate = now
            lastError = nil
            persist(projects[index])
        } catch {
            lastError = error.localizedDescription
        }
    }

    nonisolated private static func writeImage(
        _ cgImage: CGImage,
        projectID: UUID,
        frameID: UUID,
        capturedAt: Date,
        storage: WritingProcessStorage
    ) throws -> (fileName: String, byteSize: Int64) {
        try storage.ensureDirectories(for: projectID)

        let heicName = WritingProcessStorage.makeFrameFileName(capturedAt: capturedAt, id: frameID, fileExtension: "heic")
        let heicURL = storage.frameURL(projectID: projectID, fileName: heicName)
        if let dest = CGImageDestinationCreateWithURL(heicURL as CFURL, UTType.heic.identifier as CFString, 1, nil) {
            let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.78]
            CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
            if CGImageDestinationFinalize(dest) {
                let attrs = try? FileManager.default.attributesOfItem(atPath: heicURL.path)
                let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
                return (heicName, size)
            }
            try? FileManager.default.removeItem(at: heicURL)
        }

        let jpgName = WritingProcessStorage.makeFrameFileName(capturedAt: capturedAt, id: frameID, fileExtension: "jpg")
        let jpgURL = storage.frameURL(projectID: projectID, fileName: jpgName)
        guard let jpgDest = CGImageDestinationCreateWithURL(jpgURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw NSError(domain: "Planora.WritingProcess", code: 1001, userInfo: [
                NSLocalizedDescriptionKey: "Unable to create image encoder destination."
            ])
        }
        let jpgProps: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.82]
        CGImageDestinationAddImage(jpgDest, cgImage, jpgProps as CFDictionary)
        guard CGImageDestinationFinalize(jpgDest) else {
            throw NSError(domain: "Planora.WritingProcess", code: 1002, userInfo: [
                NSLocalizedDescriptionKey: "Failed to finalize captured screenshot."
            ])
        }
        let attrs = try? FileManager.default.attributesOfItem(atPath: jpgURL.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        return (jpgName, size)
    }

    private func persist(_ project: WritingProject) {
        do {
            try storage.saveProject(project)
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func installSystemObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.isScreenLockedOrAsleep = true
                    self?.lastMousePoint = nil
                }
            }
        )
        workspaceObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.isScreenLockedOrAsleep = true
                    self?.lastMousePoint = nil
                }
            }
        )
        workspaceObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.isScreenLockedOrAsleep = false
                    self?.lastMousePoint = NSEvent.mouseLocation
                }
            }
        )

        let distCenter = DistributedNotificationCenter.default()
        distributedObservers.append(
            distCenter.addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.isScreenLockedOrAsleep = true
                    self?.lastMousePoint = nil
                }
            }
        )
        distributedObservers.append(
            distCenter.addObserver(forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.isScreenLockedOrAsleep = false
                    self?.lastMousePoint = NSEvent.mouseLocation
                }
            }
        )

        let appCenter = NotificationCenter.default
        appObservers.append(
            appCenter.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let hadInput = self.hasInputPermission
                    await self.refreshPermissionLive()
                    if !hadInput && self.hasInputPermission && self.recordingState.isRecording {
                        self.startInputMonitoring()
                    }
                }
            }
        )
    }

    nonisolated static func localized(_ en: String, _ zh: String) -> String {
        PlanoraLocalization.preferredLocale.language.languageCode?.identifier == "zh" ? zh : en
    }
}
#endif

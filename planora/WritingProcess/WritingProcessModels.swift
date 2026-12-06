import Foundation

nonisolated struct WritingFrame: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var fileName: String
    var capturedAt: Date
    var width: Int
    var height: Int
    var byteSize: Int64
    var isIncluded: Bool
    var note: String
    var displayName: String?

    init(
        id: UUID = UUID(),
        fileName: String,
        capturedAt: Date = .now,
        width: Int,
        height: Int,
        byteSize: Int64 = 0,
        isIncluded: Bool = true,
        note: String = "",
        displayName: String? = nil
    ) {
        self.id = id
        self.fileName = fileName
        self.capturedAt = capturedAt
        self.width = width
        self.height = height
        self.byteSize = byteSize
        self.isIncluded = isIncluded
        self.note = note
        self.displayName = displayName
    }
}

nonisolated struct WritingProject: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var title: String
    var linkedTaskID: UUID?
    var linkedTaskTitle: String?
    var createdAt: Date
    var updatedAt: Date
    var intervalSeconds: Int
    var totalActiveSeconds: Int
    var frames: [WritingFrame]
    var deletedTimestamps: [Date]
    var inputKeyPresses: Int
    var inputMouseClicks: Int
    var inputMouseScrolls: Int
    var inputMouseDistancePx: Int
    var inputTrackedSeconds: Int
    var keyboardTelemetryAuthorized: Bool
    var appUsageSeconds: [String: Int]
    var appUsageTrackingAuthorized: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case linkedTaskID
        case linkedTaskTitle
        case createdAt
        case updatedAt
        case intervalSeconds
        case totalActiveSeconds
        case frames
        case deletedTimestamps
        case inputKeyPresses
        case inputMouseClicks
        case inputMouseScrolls
        case inputMouseDistancePx
        case inputTrackedSeconds
        case keyboardTelemetryAuthorized
        case appUsageSeconds
        case appUsageTrackingAuthorized
    }

    init(
        id: UUID = UUID(),
        title: String,
        linkedTaskID: UUID? = nil,
        linkedTaskTitle: String? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        intervalSeconds: Int = 60,
        totalActiveSeconds: Int = 0,
        frames: [WritingFrame] = [],
        deletedTimestamps: [Date] = [],
        inputKeyPresses: Int = 0,
        inputMouseClicks: Int = 0,
        inputMouseScrolls: Int = 0,
        inputMouseDistancePx: Int = 0,
        inputTrackedSeconds: Int = 0,
        keyboardTelemetryAuthorized: Bool = false,
        appUsageSeconds: [String: Int] = [:],
        appUsageTrackingAuthorized: Bool = false
    ) {
        self.id = id
        self.title = title
        self.linkedTaskID = linkedTaskID
        self.linkedTaskTitle = linkedTaskTitle
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.intervalSeconds = Self.clampedInterval(intervalSeconds)
        self.totalActiveSeconds = max(0, totalActiveSeconds)
        self.frames = frames
        self.deletedTimestamps = deletedTimestamps.sorted()
        self.inputKeyPresses = max(0, inputKeyPresses)
        self.inputMouseClicks = max(0, inputMouseClicks)
        self.inputMouseScrolls = max(0, inputMouseScrolls)
        self.inputMouseDistancePx = max(0, inputMouseDistancePx)
        self.inputTrackedSeconds = max(0, inputTrackedSeconds)
        self.keyboardTelemetryAuthorized = keyboardTelemetryAuthorized || inputKeyPresses > 0
        self.appUsageSeconds = Self.sanitizedAppUsage(appUsageSeconds)
        self.appUsageTrackingAuthorized = appUsageTrackingAuthorized || !self.appUsageSeconds.isEmpty
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.title = try container.decode(String.self, forKey: .title)
        self.linkedTaskID = try container.decodeIfPresent(UUID.self, forKey: .linkedTaskID)
        self.linkedTaskTitle = try container.decodeIfPresent(String.self, forKey: .linkedTaskTitle)
        self.createdAt = try container.decode(Date.self, forKey: .createdAt)
        self.updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        self.intervalSeconds = Self.clampedInterval(try container.decode(Int.self, forKey: .intervalSeconds))
        self.totalActiveSeconds = max(0, try container.decode(Int.self, forKey: .totalActiveSeconds))
        self.frames = try container.decodeIfPresent([WritingFrame].self, forKey: .frames) ?? []
        self.deletedTimestamps = (try container.decodeIfPresent([Date].self, forKey: .deletedTimestamps) ?? []).sorted()
        let decodedKeys = max(0, try container.decodeIfPresent(Int.self, forKey: .inputKeyPresses) ?? 0)
        self.inputKeyPresses = decodedKeys
        self.inputMouseClicks = max(0, try container.decodeIfPresent(Int.self, forKey: .inputMouseClicks) ?? 0)
        self.inputMouseScrolls = max(0, try container.decodeIfPresent(Int.self, forKey: .inputMouseScrolls) ?? 0)
        self.inputMouseDistancePx = max(0, try container.decodeIfPresent(Int.self, forKey: .inputMouseDistancePx) ?? 0)
        self.inputTrackedSeconds = max(0, try container.decodeIfPresent(Int.self, forKey: .inputTrackedSeconds) ?? 0)
        self.keyboardTelemetryAuthorized = (try container.decodeIfPresent(Bool.self, forKey: .keyboardTelemetryAuthorized) ?? false) || decodedKeys > 0
        let rawApps = try container.decodeIfPresent([String: Int].self, forKey: .appUsageSeconds) ?? [:]
        self.appUsageSeconds = Self.sanitizedAppUsage(rawApps)
        self.appUsageTrackingAuthorized = (try container.decodeIfPresent(Bool.self, forKey: .appUsageTrackingAuthorized) ?? false) || !self.appUsageSeconds.isEmpty
    }

    static let allowedIntervals = [30, 60, 120, 300]

    static func clampedInterval(_ seconds: Int) -> Int {
        if allowedIntervals.contains(seconds) { return seconds }
        return allowedIntervals.min(by: { abs($0 - seconds) < abs($1 - seconds) }) ?? 60
    }

    var sortedFrames: [WritingFrame] {
        frames.sorted {
            if $0.capturedAt != $1.capturedAt { return $0.capturedAt < $1.capturedAt }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    var selectedFrames: [WritingFrame] {
        sortedFrames.filter(\.isIncluded)
    }

    var excludedFrames: [WritingFrame] {
        sortedFrames.filter { !$0.isIncluded }
    }

    var excludedTimestamps: [Date] {
        excludedFrames.map(\.capturedAt)
    }

    var totalCapturedCount: Int {
        frames.count + deletedTimestamps.count
    }

    var allCapturedTimestamps: [Date] {
        (frames.map(\.capturedAt) + deletedTimestamps).sorted()
    }

    var totalBytes: Int64 {
        frames.reduce(0) { $0 + max(0, $1.byteSize) }
    }

    var hasInputStats: Bool {
        inputTrackedSeconds > 0
            || inputKeyPresses > 0
            || inputMouseClicks > 0
            || inputMouseScrolls > 0
            || inputMouseDistancePx > 0
    }

    func formattedInputStats(
        isChinese: Bool,
        extraKeyPresses: Int = 0,
        extraMouseClicks: Int = 0,
        extraMouseScrolls: Int = 0,
        extraMouseDistancePx: Int = 0,
        extraTrackedSeconds: Int = 0,
        keyboardAuthorizedOverride: Bool? = nil,
        includePrefix: Bool = true
    ) -> String {
        Self.formatInputStatsSummary(
            keyPresses: inputKeyPresses + max(0, extraKeyPresses),
            mouseClicks: inputMouseClicks + max(0, extraMouseClicks),
            mouseScrolls: inputMouseScrolls + max(0, extraMouseScrolls),
            mouseDistancePx: inputMouseDistancePx + max(0, extraMouseDistancePx),
            trackedSeconds: inputTrackedSeconds + max(0, extraTrackedSeconds),
            keyboardAuthorized: keyboardAuthorizedOverride ?? (keyboardTelemetryAuthorized || inputKeyPresses > 0 || extraKeyPresses > 0),
            isChinese: isChinese,
            includePrefix: includePrefix
        )
    }

    static func formatInputStatsSummary(
        keyPresses: Int,
        mouseClicks: Int,
        mouseScrolls: Int,
        mouseDistancePx: Int,
        trackedSeconds: Int,
        keyboardAuthorized: Bool,
        isChinese: Bool,
        includePrefix: Bool = true
    ) -> String {
        let intFmt = NumberFormatter()
        intFmt.locale = Locale(identifier: "en_US_POSIX")
        intFmt.numberStyle = .decimal
        intFmt.usesGroupingSeparator = true
        intFmt.groupingSeparator = ","
        func fmtInt(_ v: Int) -> String {
            intFmt.string(from: NSNumber(value: max(0, v))) ?? "\(max(0, v))"
        }
        func fmtDist(_ px: Int) -> String {
            let clean = max(0, px)
            if clean < 1000 { return "\(clean) px" }
            if clean < 100_000 { return String(format: "%.1fk px", Double(clean) / 1000.0) }
            return "\(fmtInt(clean / 1000))k px"
        }

        let kStr = fmtInt(keyPresses)
        let keyPart: String
        if !keyboardAuthorized && keyPresses == 0 {
            keyPart = isChinese ? "键盘敲击 未授予输入监控权限" : "Keystrokes (input permission not granted)"
        } else if trackedSeconds >= 60 && keyPresses > 0 {
            let kpm = Int((Double(keyPresses) / (Double(trackedSeconds) / 60.0)).rounded())
            keyPart = isChinese
                ? "键盘敲击 \(kStr) 次（约 \(fmtInt(kpm)) 次/分钟）"
                : "Keystrokes \(kStr) (~\(fmtInt(kpm))/min)"
        } else {
            keyPart = isChinese ? "键盘敲击 \(kStr) 次" : "Keystrokes \(kStr)"
        }

        let clickPart = isChinese ? "鼠标点击 \(fmtInt(mouseClicks)) 次" : "Clicks \(fmtInt(mouseClicks))"
        let scrollPart = isChinese ? "滚轮滚动 \(fmtInt(mouseScrolls)) 次" : "Scrolls \(fmtInt(mouseScrolls))"
        let distPart = isChinese ? "光标移动 \(fmtDist(mouseDistancePx))" : "Cursor travel \(fmtDist(mouseDistancePx))"
        let body = [keyPart, clickPart, scrollPart, distPart].joined(separator: includePrefix ? "    " : " · ")
        if !includePrefix { return body }
        return (isChinese ? "工作期间操作统计：" : "Activity Stats (While Recording): ") + body
    }

    static func sanitizedAppUsage(_ raw: [String: Int]) -> [String: Int] {
        var cleaned: [String: Int] = [:]
        for (key, value) in raw where value > 0 {
            let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                cleaned[trimmed, default: 0] += value
            }
        }
        return cleaned
    }

    func mergedAppUsage(extra: [String: Int] = [:]) -> [String: Int] {
        var merged = Self.sanitizedAppUsage(appUsageSeconds)
        for (key, value) in Self.sanitizedAppUsage(extra) {
            merged[key, default: 0] += value
        }
        return merged
    }

    func topAppUsageEntries(extra: [String: Int] = [:], limit: Int = 6) -> [WritingAppUsageEntry] {
        let merged = mergedAppUsage(extra: extra)
        let sorted = merged
            .map { WritingAppUsageEntry(appName: $0.key, seconds: $0.value) }
            .sorted {
                if $0.seconds != $1.seconds { return $0.seconds > $1.seconds }
                return $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending
            }
        return Array(sorted.prefix(max(1, limit)))
    }

    func formattedAppUsageSummary(
        isChinese: Bool,
        extraAppUsage: [String: Int] = [:],
        includePrefix: Bool = true
    ) -> String {
        Self.formatAppUsageSummary(
            mergedAppUsage(extra: extraAppUsage),
            isChinese: isChinese,
            includePrefix: includePrefix
        )
    }

    static func formatAppUsageSummary(
        _ usage: [String: Int],
        isChinese: Bool,
        includePrefix: Bool = true,
        limit: Int = 5
    ) -> String {
        let cleaned = sanitizedAppUsage(usage)
        let total = cleaned.values.reduce(0, +)
        guard total > 0 else { return "" }
        let entries = cleaned
            .map { WritingAppUsageEntry(appName: $0.key, seconds: $0.value) }
            .sorted {
                if $0.seconds != $1.seconds { return $0.seconds > $1.seconds }
                return $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending
            }
            .prefix(max(1, limit))

        func fmtDuration(_ secs: Int) -> String {
            let h = secs / 3600
            let m = (secs % 3600) / 60
            let s = secs % 60
            if h > 0 {
                return isChinese ? "\(h)小时\(m)分" : "\(h)h \(m)m"
            }
            if m > 0 {
                return isChinese ? "\(m)分钟" : "\(m)m"
            }
            return isChinese ? "\(s)秒" : "\(s)s"
        }

        let parts = entries.map { entry -> String in
            let pct = Int(((Double(entry.seconds) / Double(total)) * 100.0).rounded())
            return "\(entry.appName) \(fmtDuration(entry.seconds)) (\(pct)%)"
        }
        let body = parts.joined(separator: " · ")
        if !includePrefix { return body }
        return (isChinese ? "应用使用时长：" : "App Usage & Time: ") + body
    }

    var interruptionSummary: WritingInterruptionSummary {
        Self.computeInterruptions(timestamps: allCapturedTimestamps, intervalSeconds: intervalSeconds)
    }

    static func computeInterruptions(
        sortedFrames: [WritingFrame],
        intervalSeconds: Int
    ) -> WritingInterruptionSummary {
        computeInterruptions(timestamps: sortedFrames.map(\.capturedAt), intervalSeconds: intervalSeconds)
    }

    static func computeInterruptions(
        timestamps: [Date],
        intervalSeconds: Int
    ) -> WritingInterruptionSummary {
        let ordered = timestamps.sorted()
        guard ordered.count >= 2 else {
            return WritingInterruptionSummary(count: 0, totalBreakSeconds: 0)
        }
        let threshold = Double(max(intervalSeconds * 2 + 30, 180))
        var count = 0
        var totalBreakSeconds = 0
        for index in 1..<ordered.count {
            let gap = ordered[index].timeIntervalSince(ordered[index - 1])
            if gap > threshold {
                count += 1
                totalBreakSeconds += max(0, Int((gap - Double(intervalSeconds)).rounded()))
            }
        }
        return WritingInterruptionSummary(count: count, totalBreakSeconds: totalBreakSeconds)
    }
}

nonisolated struct WritingInterruptionSummary: Equatable, Sendable {
    let count: Int
    let totalBreakSeconds: Int
}

nonisolated struct WritingAppUsageEntry: Equatable, Identifiable, Sendable {
    let appName: String
    let seconds: Int
    var id: String { appName }
}

nonisolated enum WritingExportLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case chinese
    case english

    var id: String { rawValue }

    var label: String {
        switch self {
        case .chinese: "中文"
        case .english: "English"
        }
    }

    static var defaultForCurrentLocale: WritingExportLanguage {
        PlanoraLocalization.preferredLocale.language.languageCode?.identifier == "zh" ? .chinese : .english
    }
}

nonisolated enum WritingVideoResolution: String, Codable, CaseIterable, Identifiable, Sendable {
    case hd1080
    case hd720

    var id: String { rawValue }

    var maxWidth: Int {
        switch self {
        case .hd1080: 1920
        case .hd720: 1280
        }
    }

    var averageBitRate: Int {
        switch self {
        case .hd1080: 1_600_000
        case .hd720: 900_000
        }
    }

    var label: String {
        switch self {
        case .hd1080: "1080p (1920px)"
        case .hd720: "720p (1280px)"
        }
    }
}

nonisolated struct WritingVideoExportOptions: Equatable, Sendable {
    var secondsPerFrame: Double = 1.0
    var resolution: WritingVideoResolution = .hd1080
    var showTimestampWatermark: Bool = true

    static let allowedSecondsPerFrame: [Double] = [0.5, 1.0, 1.5, 2.0]
}

nonisolated enum WritingStoryboardLayout: String, Codable, CaseIterable, Identifiable, Sendable {
    case grid2x2
    case grid2x3
    case grid3x3

    var id: String { rawValue }

    var columns: Int {
        switch self {
        case .grid2x2: 2
        case .grid2x3: 2
        case .grid3x3: 3
        }
    }

    var rows: Int {
        switch self {
        case .grid2x2: 2
        case .grid2x3: 3
        case .grid3x3: 3
        }
    }

    var framesPerPage: Int { columns * rows }

    var label: String {
        switch self {
        case .grid2x2: "2 × 2"
        case .grid2x3: "2 × 3"
        case .grid3x3: "3 × 3"
        }
    }
}

nonisolated enum WritingStoryboardFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case pdf
    case png

    var id: String { rawValue }

    var fileExtension: String { rawValue }

    var label: String {
        switch self {
        case .pdf: "PDF (A4)"
        case .png: "PNG"
        }
    }
}

nonisolated struct WritingStoryboardExportOptions: Equatable, Sendable {
    var format: WritingStoryboardFormat = .pdf
    var layout: WritingStoryboardLayout = .grid2x3
    var language: WritingExportLanguage = .defaultForCurrentLocale
}

nonisolated struct WritingVideoExportResult: Equatable, Sendable {
    let url: URL
    let frameCount: Int
    let byteSize: Int64
    let durationSeconds: Double
    let codec: String
}

nonisolated struct WritingStoryboardExportResult: Equatable, Sendable {
    let primaryURL: URL
    let outputURLs: [URL]
    let pageCount: Int
    let frameCount: Int
    let byteSize: Int64
    let format: WritingStoryboardFormat
}

nonisolated struct WritingProcessStorage: Sendable {
    let rootDirectory: URL

    init(rootDirectory: URL = WritingProcessStorage.defaultRootDirectory) {
        self.rootDirectory = rootDirectory
    }

    static var defaultRootDirectory: URL {
        #if os(macOS)
        let fallback = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        #else
        let fallback = FileManager.default.temporaryDirectory
        #endif
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fallback
        return appSupport
            .appendingPathComponent("Planora", isDirectory: true)
            .appendingPathComponent("WritingProcess", isDirectory: true)
    }

    func projectDirectory(for projectID: UUID) -> URL {
        rootDirectory.appendingPathComponent(projectID.uuidString, isDirectory: true)
    }

    func metadataURL(for projectID: UUID) -> URL {
        projectDirectory(for: projectID).appendingPathComponent("project.json", isDirectory: false)
    }

    func framesDirectory(for projectID: UUID) -> URL {
        projectDirectory(for: projectID).appendingPathComponent("frames", isDirectory: true)
    }

    func frameURL(projectID: UUID, fileName: String) -> URL {
        let safeName = (fileName as NSString).lastPathComponent
        return framesDirectory(for: projectID).appendingPathComponent(safeName, isDirectory: false)
    }

    func ensureDirectories(for projectID: UUID) throws {
        try FileManager.default.createDirectory(at: framesDirectory(for: projectID), withIntermediateDirectories: true)
    }

    func loadProjects() -> [WritingProject] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: rootDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let decoder = Self.makeDecoder()
        var loaded: [WritingProject] = []
        for entry in entries {
            let values = try? entry.resourceValues(forKeys: [.isDirectoryKey])
            guard values?.isDirectory == true else { continue }
            let jsonURL = entry.appendingPathComponent("project.json", isDirectory: false)
            guard let data = try? Data(contentsOf: jsonURL),
                  let project = try? decoder.decode(WritingProject.self, from: data) else {
                continue
            }
            loaded.append(project)
        }
        return loaded.sorted { $0.updatedAt > $1.updatedAt }
    }

    func saveProject(_ project: WritingProject) throws {
        try ensureDirectories(for: project.id)
        let data = try Self.makeEncoder().encode(project)
        try data.write(to: metadataURL(for: project.id), options: [.atomic])
    }

    func deleteProject(id: UUID) throws {
        let dir = projectDirectory(for: id)
        if FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.removeItem(at: dir)
        }
    }

    func deleteFrameFile(projectID: UUID, fileName: String) {
        let url = frameURL(projectID: projectID, fileName: fileName)
        try? FileManager.default.removeItem(at: url)
    }

    @discardableResult
    static func selectAllFrames(in project: inout WritingProject) -> Int {
        var changed = 0
        for index in project.frames.indices where !project.frames[index].isIncluded {
            project.frames[index].isIncluded = true
            changed += 1
        }
        if changed > 0 { project.updatedAt = .now }
        return changed
    }

    @discardableResult
    static func deselectAllFrames(in project: inout WritingProject) -> Int {
        var changed = 0
        for index in project.frames.indices where project.frames[index].isIncluded {
            project.frames[index].isIncluded = false
            changed += 1
        }
        if changed > 0 { project.updatedAt = .now }
        return changed
    }

    @discardableResult
    static func invertSelection(in project: inout WritingProject) -> Int {
        for index in project.frames.indices {
            project.frames[index].isIncluded.toggle()
        }
        if !project.frames.isEmpty { project.updatedAt = .now }
        return project.frames.count
    }

    func removeExcludedFrames(from project: inout WritingProject) -> Int {
        let excluded = project.frames.filter { !$0.isIncluded }
        guard !excluded.isEmpty else { return 0 }
        for frame in excluded {
            deleteFrameFile(projectID: project.id, fileName: frame.fileName)
            project.deletedTimestamps.append(frame.capturedAt)
        }
        project.deletedTimestamps.sort()
        project.frames.removeAll { !$0.isIncluded }
        project.updatedAt = .now
        return excluded.count
    }

    /// Computes even pixel dimensions (minimum 64x64) scaled down to `maxWidth` while preserving aspect ratio.
    static func evenDimensions(sourceWidth: Int, sourceHeight: Int, maxWidth: Int) -> (width: Int, height: Int) {
        let sw = max(64, sourceWidth)
        let sh = max(64, sourceHeight)
        let capW = max(64, maxWidth & ~1)

        var width: Int
        var height: Int
        if sw > capW {
            let ratio = Double(capW) / Double(sw)
            width = capW
            height = Int((Double(sh) * ratio).rounded())
        } else {
            width = sw
            height = sh
        }

        width = max(64, width & ~1)
        height = max(64, height & ~1)
        return (width, height)
    }

    static func makeFrameFileName(capturedAt: Date = .now, id: UUID = UUID(), fileExtension: String = "heic") -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let prefix = formatter.string(from: capturedAt)
        let shortID = String(id.uuidString.prefix(8)).lowercased()
        let cleanExt = fileExtension.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return "\(prefix)-\(shortID).\(cleanExt.isEmpty ? "heic" : cleanExt)"
    }

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

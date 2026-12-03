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
        deletedTimestamps: [Date] = []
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

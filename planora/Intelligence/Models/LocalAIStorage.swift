import CryptoKit
import Foundation
import os
#if os(macOS)
import CFNetwork
import Darwin
#endif

nonisolated enum DownloadProxyMode: String, CaseIterable, Identifiable, Sendable {
    case automatic, direct, custom
    var id: String { rawValue }
    static let modeKey = "planora.modelDownloads.proxyMode"
    static let customURLKey = "planora.modelDownloads.customProxyURL"
}

nonisolated struct ResolvedDownloadProxy: Equatable, @unchecked Sendable {
    let dictionary: [AnyHashable: Any]?
    let summary: String

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.summary == rhs.summary }
}

nonisolated enum DownloadProxyResolver {
    /// Common local loopback proxy ports used by Clash, Clash Verge, Mihomo, Stash, Surge, Shadowrocket, V2RayN.
    static let commonLocalPorts: [(port: Int, label: String)] = [
        (7890, "Clash / Stash"),
        (7897, "Clash Verge"),
        (6152, "Surge"),
        (7893, "Stash"),
        (1087, "Shadowsocks / V2Ray"),
        (10808, "V2Ray / Sing-box"),
        (8118, "Local HTTP Proxy")
    ]

    static func resolve(defaults: UserDefaults = .standard) -> ResolvedDownloadProxy {
        let mode = DownloadProxyMode(rawValue: defaults.string(forKey: DownloadProxyMode.modeKey) ?? "automatic") ?? .automatic
        switch mode {
        case .direct:
            return ResolvedDownloadProxy(dictionary: [:], summary: "direct")
        case .custom:
            let raw = (defaults.string(forKey: DownloadProxyMode.customURLKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if let parsed = proxyDictionary(from: raw) {
                return ResolvedDownloadProxy(dictionary: parsed.dict, summary: parsed.label)
            }
            return ResolvedDownloadProxy(dictionary: nil, summary: "system")
        case .automatic:
            #if os(macOS)
            if let system = activeSystemProxy() { return system }
            #endif
            for key in ["https_proxy", "HTTPS_PROXY", "http_proxy", "HTTP_PROXY", "all_proxy", "ALL_PROXY"] {
                if let env = ProcessInfo.processInfo.environment[key],
                   let parsed = proxyDictionary(from: env) {
                    return ResolvedDownloadProxy(dictionary: parsed.dict, summary: "\(parsed.label) (env)")
                }
            }
            #if os(macOS)
            for candidate in commonLocalPorts {
                if isLoopbackPortOpen(candidate.port, timeoutMs: 45) {
                    let dict = httpProxyDictionary(host: "127.0.0.1", port: candidate.port)
                    return ResolvedDownloadProxy(dictionary: dict, summary: "127.0.0.1:\(candidate.port) (\(candidate.label))")
                }
            }
            #endif
            return ResolvedDownloadProxy(dictionary: nil, summary: "direct")
        }
    }

    static func proxyDictionary(from raw: String) -> (dict: [AnyHashable: Any], label: String)? {
        guard !raw.isEmpty else { return nil }
        let normalized = raw.contains("://") ? raw : "http://\(raw)"
        guard let url = URL(string: normalized), let host = url.host, !host.isEmpty else { return nil }
        let scheme = (url.scheme ?? "http").lowercased()
        let port = url.port ?? (scheme.hasPrefix("socks") ? 1080 : 7890)
        guard (1...65535).contains(port) else { return nil }
        #if os(macOS)
        if scheme.hasPrefix("socks") {
            let dict: [AnyHashable: Any] = [
                kCFNetworkProxiesSOCKSEnable as String: 1,
                kCFNetworkProxiesSOCKSProxy as String: host,
                kCFNetworkProxiesSOCKSPort as String: port
            ]
            return (dict, "socks5://\(host):\(port)")
        }
        return (httpProxyDictionary(host: host, port: port), "http://\(host):\(port)")
        #else
        return ([:], "\(scheme)://\(host):\(port)")
        #endif
    }

    #if os(macOS)
    private static func httpProxyDictionary(host: String, port: Int) -> [AnyHashable: Any] {
        [
            kCFNetworkProxiesHTTPEnable as String: 1,
            kCFNetworkProxiesHTTPProxy as String: host,
            kCFNetworkProxiesHTTPPort as String: port,
            kCFNetworkProxiesHTTPSEnable as String: 1,
            kCFNetworkProxiesHTTPSProxy as String: host,
            kCFNetworkProxiesHTTPSPort as String: port
        ]
    }

    private static func activeSystemProxy() -> ResolvedDownloadProxy? {
        guard let raw = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [AnyHashable: Any] else { return nil }
        if (raw[kCFNetworkProxiesHTTPSEnable as String] as? Int) == 1,
           let host = raw[kCFNetworkProxiesHTTPSProxy as String] as? String,
           let port = raw[kCFNetworkProxiesHTTPSPort as String] as? Int, !host.isEmpty {
            return ResolvedDownloadProxy(dictionary: raw, summary: "\(host):\(port) (System HTTPS)")
        }
        if (raw[kCFNetworkProxiesHTTPEnable as String] as? Int) == 1,
           let host = raw[kCFNetworkProxiesHTTPProxy as String] as? String,
           let port = raw[kCFNetworkProxiesHTTPPort as String] as? Int, !host.isEmpty {
            return ResolvedDownloadProxy(dictionary: raw, summary: "\(host):\(port) (System HTTP)")
        }
        if (raw[kCFNetworkProxiesSOCKSEnable as String] as? Int) == 1,
           let host = raw[kCFNetworkProxiesSOCKSProxy as String] as? String,
           let port = raw[kCFNetworkProxiesSOCKSPort as String] as? Int, !host.isEmpty {
            return ResolvedDownloadProxy(dictionary: raw, summary: "socks5://\(host):\(port) (System)")
        }
        if (raw[kCFNetworkProxiesProxyAutoConfigEnable as String] as? Int) == 1 {
            return ResolvedDownloadProxy(dictionary: raw, summary: "PAC (System)")
        }
        return nil
    }

    private static func isLoopbackPortOpen(_ port: Int, timeoutMs: Int32) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(UInt16(port).bigEndian)
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let res = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if res == 0 { return true }
        guard errno == EINPROGRESS else { return false }
        var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        guard poll(&pfd, 1, timeoutMs) > 0, (pfd.revents & Int16(POLLOUT)) != 0 else { return false }
        var err: Int32 = 0
        var len = socklen_t(MemoryLayout<Int32>.size)
        guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len) == 0 else { return false }
        return err == 0
    }
    #endif
}

nonisolated struct AIModelDownloadChunk: Sendable {
    let temporaryURL: URL
    let length: Int64
}

nonisolated struct AIModelTransport: Sendable {
    let download: @Sendable (LocalAIModelFile, Range<Int64>) async throws -> AIModelDownloadChunk
    let resetConnections: @Sendable () async -> Void
    private let reportingDownload: (@Sendable (LocalAIModelFile, Range<Int64>, DownloadMeter?) async throws -> AIModelDownloadChunk)?

    init(download: @escaping @Sendable (LocalAIModelFile, Range<Int64>) async throws -> AIModelDownloadChunk,
         resetConnections: @escaping @Sendable () async -> Void = {},
         reportingDownload: (@Sendable (LocalAIModelFile, Range<Int64>, DownloadMeter?) async throws -> AIModelDownloadChunk)? = nil) {
        self.download = download
        self.resetConnections = resetConnections
        self.reportingDownload = reportingDownload
    }

    func transfer(_ file: LocalAIModelFile, range: Range<Int64>, meter: DownloadMeter?) async throws -> AIModelDownloadChunk {
        meter?.beginRequest()
        defer { meter?.endRequest() }
        if let reportingDownload { return try await reportingDownload(file, range, meter) }
        let chunk = try await download(file, range)
        meter?.receive(chunk.length)
        return chunk
    }

    static var live: Self {
        let client = AIModelDownloadClient()
        return Self(download: { try await client.download($0, range: $1) },
                    resetConnections: { await client.reset() },
                    reportingDownload: { try await client.download($0, range: $1, meter: $2) })
    }
}

private nonisolated final class RangeDownloadSession: NSObject, URLSessionDownloadDelegate, Sendable {
    private struct Pending: Sendable {
        let continuation: CheckedContinuation<(URL, URLResponse), any Error>
        let meter: DownloadMeter?
        var file: Result<URL, any Error>?
    }
    private struct Cancellation: Sendable {
        var task: URLSessionDownloadTask?
        var cancelled = false
    }

    private let pending = OSAllocatedUnfairLock(initialState: [Int: Pending]())

    func download(_ request: URLRequest, session: URLSession, meter: DownloadMeter?) async throws -> (URL, URLResponse) {
        let cancellation = OSAllocatedUnfairLock(initialState: Cancellation())
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let task = cancellation.withLock { state -> URLSessionDownloadTask? in
                    guard !state.cancelled else { return nil }
                    let task = session.downloadTask(with: request)
                    pending.withLock { $0[task.taskIdentifier] = Pending(continuation: continuation, meter: meter) }
                    state.task = task
                    return task
                }
                if let task { task.resume() }
                else { continuation.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            let task = cancellation.withLock {
                $0.cancelled = true
                return $0.task
            }
            task?.cancel()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        pending.withLock { $0[downloadTask.taskIdentifier]?.meter }?.receive(bytesWritten)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("Planora-Range-\(UUID())")
        let result = Result {
            try FileManager.default.moveItem(at: location, to: copy)
            return copy
        }
        pending.withLock { $0[downloadTask.taskIdentifier]?.file = result }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let request = pending.withLock({ $0.removeValue(forKey: task.taskIdentifier) }) else { return }
        if let error {
            if let file = try? request.file?.get() { try? FileManager.default.removeItem(at: file) }
            request.continuation.resume(throwing: error)
        } else {
            request.continuation.resume(with: Result {
                guard let file = try request.file?.get() else { throw LocalAIError.invalidResponse }
                guard let response = task.response else {
                    try? FileManager.default.removeItem(at: file)
                    throw LocalAIError.invalidResponse
                }
                return (file, response)
            })
        }
    }
}

private actor AIModelDownloadClient {
    /// Motrix / YAAGL style independent TCP lane pool: multiple isolated URLSessions prevent
    /// HTTP/2 single-connection multiplexing bottlenecks over GitHub CDN and local Clash/Stash proxies.
    private static let laneCount = 8
    private var lanes: [(URLSession, RangeDownloadSession)] = []
    private var nextLane = 0
    private var activeProxySummary: String?

    deinit {
        for (session, _) in lanes { session.finishTasksAndInvalidate() }
    }

    private func nextConnection() -> (URLSession, RangeDownloadSession) {
        let resolved = DownloadProxyResolver.resolve()
        if lanes.isEmpty || activeProxySummary != resolved.summary {
            for (session, _) in lanes { session.finishTasksAndInvalidate() }
            lanes.removeAll(keepingCapacity: true)
            activeProxySummary = resolved.summary
            let perLaneMax = max(4, LocalAIDownloadPolicy.maximumConnections / Self.laneCount)
            for _ in 0..<Self.laneCount {
                let configuration = URLSessionConfiguration.ephemeral
                configuration.httpMaximumConnectionsPerHost = perLaneMax
                configuration.waitsForConnectivity = true
                configuration.timeoutIntervalForRequest = 30
                configuration.timeoutIntervalForResource = 150
                configuration.networkServiceType = .responsiveData
                if let proxyDict = resolved.dictionary {
                    configuration.connectionProxyDictionary = proxyDict
                }
                let delegate = RangeDownloadSession()
                lanes.append((URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil), delegate))
            }
            nextLane = 0
        }
        let pair = lanes[nextLane % lanes.count]
        nextLane &+= 1
        return pair
    }

    func reset() {
        for (session, _) in lanes { session.invalidateAndCancel() }
        lanes.removeAll()
        activeProxySummary = nil
        nextLane = 0
    }

    func download(_ file: LocalAIModelFile, range logicalRange: Range<Int64>, meter: DownloadMeter? = nil) async throws -> AIModelDownloadChunk {
        let (downloadURL, range, total) = try file.location(for: logicalRange)
        var request = URLRequest(url: downloadURL)
        request.setValue("bytes=\(range.lowerBound)-\(range.upperBound - 1)", forHTTPHeaderField: "Range")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (session, delegate) = nextConnection()
        let (url, response) = try await delegate.download(request, session: session, meter: meter)
        guard let http = response as? HTTPURLResponse else {
            try? FileManager.default.removeItem(at: url)
            throw LocalAIError.invalidResponse
        }
        let expectedRange = "bytes \(range.lowerBound)-\(range.upperBound - 1)/\(total)"
        let isCompleteFile = range.lowerBound == 0 && range.upperBound == total
        if http.statusCode == 408 || http.statusCode == 429 || (500...599).contains(http.statusCode) {
            try? FileManager.default.removeItem(at: url)
            throw URLError(.resourceUnavailable)
        }
        guard (http.statusCode == 206 && http.value(forHTTPHeaderField: "Content-Range") == expectedRange)
                || (http.statusCode == 200 && isCompleteFile) else {
            try? FileManager.default.removeItem(at: url)
            throw LocalAIError.invalidResponse
        }
        let size = (try url.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
        guard Int64(size) == range.count else {
            try? FileManager.default.removeItem(at: url)
            throw LocalAIError.invalidResponse
        }
        return AIModelDownloadChunk(temporaryURL: url, length: Int64(size))
    }
}

nonisolated struct LocalAIDownloadPolicy: Sendable {
    static let maximumConnections = 64
    static let rangeSize: Int64 = 4 * 1_024 * 1_024
    static let parallelKey = "planora.modelDownloads.parallel"
    static let connectionsKey = "planora.modelDownloads.connections"
    static let resumeKey = "planora.modelDownloads.resume"

    var connections = 1
    var retries = 0

    static func configured(_ defaults: UserDefaults) -> Self {
        let enabled = defaults.object(forKey: parallelKey) == nil || defaults.bool(forKey: parallelKey)
        let count = defaults.object(forKey: connectionsKey) == nil ? maximumConnections : defaults.integer(forKey: connectionsKey)
        return Self(connections: enabled ? min(maximumConnections, max(1, count)) : 1, retries: 4)
    }
}

actor LocalAIStorage {
    let root: URL
    private let transport: AIModelTransport
    private let fileManager = FileManager.default
    private let availableBytes: (@Sendable () throws -> Int64)?
    private let chunkSize = LocalAIDownloadPolicy.rangeSize

    init(root: URL, transport: AIModelTransport = .live,
         availableBytes: (@Sendable () throws -> Int64)? = nil) {
        self.root = root.standardizedFileURL
        self.transport = transport
        self.availableBytes = availableBytes
    }

    static var defaultRoot: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let name = Bundle.main.bundleIdentifier?.contains(".vlog") == true ? "Planora-Vlog" : "Planora"
        return support.appendingPathComponent(name).appendingPathComponent("AI", isDirectory: true)
    }

    private func prepare() throws {
        guard root.resolvingSymlinksInPath().path == root.path else { throw LocalAIError.unsafeStorage }
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        for name in ["Models", "Cache", "State"] {
            _ = try directory(name)
        }
    }

    private func directory(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        guard url.resolvingSymlinksInPath().path == url.path else { throw LocalAIError.unsafeStorage }
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func checkedChild(_ parent: URL, _ name: String) throws -> URL {
        guard LocalAIModelManifest.isSafeComponent(name) else { throw LocalAIError.invalidManifest }
        let url = parent.appendingPathComponent(name)
        guard url.resolvingSymlinksInPath().path == url.path else { throw LocalAIError.unsafeStorage }
        return url
    }

    func install(_ manifest: LocalAIModelManifest,
                 policy: LocalAIDownloadPolicy = .init(),
                 meter: DownloadMeter? = nil,
                 beforeCommit: @Sendable () async throws -> Void = {},
                 progress: @Sendable (Int64, Int64, Bool) async -> Void) async throws -> InstalledAIModel {
        try manifest.validate()
        guard !manifest.isLocalImport else { throw LocalAIError.invalidManifest }
        try prepare()
        let staging = try checkedChild(directory("Cache"), "\(manifest.id)-\(manifest.version).partial")
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        let manifestURL = try checkedChild(staging, "manifest.json")
        if fileManager.fileExists(atPath: manifestURL.path) {
            let saved = try JSONDecoder().decode(LocalAIModelManifest.self, from: Data(contentsOf: manifestURL))
            guard saved == manifest else { throw LocalAIError.invalidManifest }
        } else {
            try JSONEncoder().encode(manifest).write(to: manifestURL, options: .atomic)
        }
        var rangesByFile: [String: Set<Int64>] = [:]
        var completed: Int64 = 0
        var connections = min(LocalAIDownloadPolicy.maximumConnections, max(1, policy.connections))
        for file in manifest.files {
            let url = try checkedChild(staging, file.path)
            let ranges = try prepareRanges(file, at: url, staging: staging)
            rangesByFile[file.path] = ranges
            completed += ranges.reduce(0) { $0 + rangeLength(file, start: $1) }
        }
        let free = try availableBytes?() ?? Int64(root.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity ?? 0)
        let temporaryBytes = min(manifest.downloadSize - completed, Int64(connections) * chunkSize)
        guard free >= manifest.downloadSize - completed + temporaryBytes + 32 * 1_024 * 1_024 else {
            throw LocalAIError.insufficientStorage
        }
        meter?.setProgress(completed, total: manifest.downloadSize)
        await progress(completed, manifest.downloadSize, false)
        for file in manifest.files {
            let url = try checkedChild(staging, file.path)
            let saved = rangesByFile[file.path] ?? []
            let otherFiles = completed - saved.reduce(0) { $0 + rangeLength(file, start: $1) }
            if completed < otherFiles + file.size {
                await progress(completed, manifest.downloadSize, false)
            }
            connections = try await transferRanges(file, to: url, staging: staging, saved: saved,
                                                   connections: connections, retryLimit: policy.retries, meter: meter) { bytes in
                meter?.setProgress(otherFiles + bytes, total: manifest.downloadSize)
                await progress(otherFiles + bytes, manifest.downloadSize, false)
            }
            completed = otherFiles + file.size
            meter?.setProgress(completed, total: manifest.downloadSize)
            await progress(completed, manifest.downloadSize, true)
            do {
                try verifyFile(file, at: url)
            } catch {
                if !(error is CancellationError) {
                    try? fileManager.removeItem(at: url)
                    if let journal = try? journalURL(file, staging: staging) { try? fileManager.removeItem(at: journal) }
                }
                throw error
            }
        }
        for file in manifest.files { try fileManager.removeItem(at: journalURL(file, staging: staging)) }
        return try await commit(manifest, staging: staging, beforeCommit: beforeCommit)
    }

    #if os(macOS)
    func fetchSparkleArchive(url: URL, size: Int64, version: String, policy: LocalAIDownloadPolicy,
                             meter: DownloadMeter? = nil) async throws -> URL {
        guard Self.allowsSparkleArchive(url, size: size) else { throw LocalAIError.invalidManifest }
        try prepare()
        let staging = try sparkleStaging(url: url, size: size, version: version)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        let file = LocalAIModelFile(path: "update.zip", downloadURL: url, size: size, sha256: "")
        let output = try checkedChild(staging, file.path)
        let saved = try prepareRanges(file, at: output, staging: staging)
        let remaining = size - saved.reduce(0) { $0 + rangeLength(file, start: $1) }
        meter?.setProgress(size - remaining, total: size)
        let free = try Int64(root.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity ?? 0)
        guard free >= remaining * 2 + size + 32 * 1_024 * 1_024 else { throw LocalAIError.insufficientStorage }
        _ = try await transferRanges(file, to: output, staging: staging, saved: saved,
                                     connections: policy.connections, retryLimit: policy.retries, meter: meter) { bytes in
            meter?.setProgress(bytes, total: size)
        }
        // Never extract or install here: Sparkle verifies the signed enclosure it originally selected.
        return output
    }

    nonisolated static func allowsSparkleArchive(_ url: URL, size: Int64) -> Bool {
        url.scheme == "https" && url.host == "github.com" && url.user == nil && url.password == nil
            && url.port == nil && url.query == nil && url.fragment == nil
            && url.path.hasPrefix("/zhangchengzezcz/planora/releases/download/")
            && url.pathExtension == "zip" && size > 0 && size <= 800 * 1_024 * 1_024
    }

    private func sparkleStaging(url: URL, size: Int64, version: String) throws -> URL {
        let key = SHA256.hash(data: Data("\(version)\n\(size)\n\(url.absoluteString)".utf8))
            .map { String(format: "%02x", $0) }.joined()
        return try checkedChild(directory("Cache"), key)
    }

    func removePartialSparkleArchive(url: URL, size: Int64, version: String) throws {
        guard Self.allowsSparkleArchive(url, size: size) else { throw LocalAIError.invalidManifest }
        let staging = try sparkleStaging(url: url, size: size, version: version)
        if fileManager.fileExists(atPath: staging.path) { try fileManager.removeItem(at: staging) }
    }

    func discardDeliveredSparkleArchive(_ file: URL) throws {
        let stage = file.deletingLastPathComponent()
        let cache = try directory("Cache")
        guard file.lastPathComponent == "update.zip", stage.deletingLastPathComponent().path == cache.path,
              stage.lastPathComponent.count == 64, try checkedChild(cache, stage.lastPathComponent).path == stage.path else {
            throw LocalAIError.unsafeStorage
        }
        try fileManager.removeItem(at: stage)
    }
    #endif

    private func transferRanges(_ file: LocalAIModelFile, to output: URL, staging: URL, saved: Set<Int64>,
                                connections: Int, retryLimit: Int, meter: DownloadMeter?,
                                progress: @Sendable (Int64) async -> Void) async throws -> Int {
        let journal = try journalURL(file, staging: staging)
        var saved = saved
        var connections = connections
        var received = saved.reduce(0) { $0 + rangeLength(file, start: $1) }
        while true {
            try Task.checkCancellation()
            meter?.setLimit(connections)
            var pending = stride(from: Int64(0), to: file.size, by: Int(chunkSize))
                .filter { !saved.contains($0) }.makeIterator()
            let retries = connections > 1 ? min(1, retryLimit) : retryLimit
            do {
                try await withThrowingTaskGroup(of: Int64.self) { group in
                    for _ in 0..<connections {
                        guard let start = pending.next() else { break }
                        group.addTask { try await self.receiveRange(file, start: start, output: output, journal: journal, retries: retries, meter: meter) }
                    }
                    while let bytes = try await group.next() {
                        received += bytes
                        await progress(received)
                        if let start = pending.next() {
                            group.addTask { try await self.receiveRange(file, start: start, output: output, journal: journal, retries: retries, meter: meter) }
                        }
                    }
                }
                return connections
            } catch let error as URLError where connections > 1 && retryLimit > 0 && Self.isRetryable(error) {
                try Task.checkCancellation()
                // A saturated connection can reset. Reopen it while keeping every committed range.
                connections = max(1, connections / 4)
                await transport.resetConnections()
                saved = try prepareRanges(file, at: output, staging: staging)
                received = saved.reduce(0) { $0 + rangeLength(file, start: $1) }
                await progress(received)
            }
        }
    }

    private func journalURL(_ file: LocalAIModelFile, staging: URL) throws -> URL {
        try checkedChild(staging, ".ranges-\(file.path).json")
    }

    private func rangeLength(_ file: LocalAIModelFile, start: Int64) -> Int64 {
        min(chunkSize, file.size - start)
    }

    private func prepareRanges(_ file: LocalAIModelFile, at output: URL, staging: URL) throws -> Set<Int64> {
        let journal = try journalURL(file, staging: staging)
        let size = try sizeOfFile(output)
        guard size <= file.size else { throw LocalAIError.verificationFailed(file.path) }
        let ranges: Set<Int64>
        if fileManager.fileExists(atPath: journal.path) {
            ranges = try JSONDecoder().decode(Set<Int64>.self, from: Data(contentsOf: journal))
            guard ranges.allSatisfy({ $0 >= 0 && $0 < file.size && $0 % chunkSize == 0 && $0 + rangeLength(file, start: $0) <= size }) else {
                throw LocalAIError.verificationFailed(file.path)
            }
        } else {
            // The old downloader saved a contiguous prefix. Only whole ranges count.
            ranges = Set(stride(from: Int64(0), to: size, by: Int(chunkSize)).filter { $0 + rangeLength(file, start: $0) <= size })
            try JSONEncoder().encode(ranges).write(to: journal, options: .atomic)
        }
        if !fileManager.fileExists(atPath: output.path) { fileManager.createFile(atPath: output.path, contents: nil) }
        return ranges
    }

    private func receiveRange(_ file: LocalAIModelFile, start: Int64, output: URL, journal: URL, retries: Int,
                              meter: DownloadMeter?) async throws -> Int64 {
        let length = rangeLength(file, start: start)
        var failures = 0
        let chunk: AIModelDownloadChunk
        while true {
            try Task.checkCancellation()
            do {
                chunk = try await transport.transfer(file, range: start..<(start + length), meter: meter)
                break
            } catch let error as URLError where failures < retries && Self.isRetryable(error) {
                failures += 1
                try await Task.sleep(for: .seconds(1 << (failures - 1)))
            } catch let error as URLError {
                // Do not surface an expiring signed redirect URL in app errors or test logs.
                throw URLError(error.code)
            }
        }
        defer { try? fileManager.removeItem(at: chunk.temporaryURL) }
        try Task.checkCancellation()
        guard chunk.length == length, try sizeOfFile(chunk.temporaryURL) == length else { throw LocalAIError.invalidResponse }
        let handle = try FileHandle(forWritingTo: output)
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(start))
        let input = try FileHandle(forReadingFrom: chunk.temporaryURL)
        defer { try? input.close() }
        while let data = try input.read(upToCount: 256 * 1_024), !data.isEmpty { try handle.write(contentsOf: data) }
        try handle.synchronize()
        var saved = try JSONDecoder().decode(Set<Int64>.self, from: Data(contentsOf: journal))
        saved.insert(start)
        try JSONEncoder().encode(saved).write(to: journal, options: .atomic)
        return length
    }

    nonisolated static func isRetryable(_ error: URLError) -> Bool {
        switch error.code {
        case .timedOut, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .networkConnectionLost,
             .notConnectedToInternet, .resourceUnavailable: true
        default: false
        }
    }

    func importModel(_ manifest: LocalAIModelManifest, from source: URL,
                     beforeCommit: @Sendable () async throws -> Void = {},
                     progress: @Sendable (Int64, Int64, Bool) async -> Void) async throws -> InstalledAIModel {
        try manifest.validate()
        guard source.isFileURL else { throw LocalAIError.invalidManifest }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let source = source.standardizedFileURL
        guard source.resolvingSymlinksInPath().path == source.path else { throw LocalAIError.unsafeStorage }
        try prepare()
        let free = try availableBytes?() ?? Int64(root.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity ?? 0)
        guard free >= manifest.downloadSize + 32 * 1_024 * 1_024 else { throw LocalAIError.insufficientStorage }

        let staging = try checkedChild(directory("Cache"), "model-import-\(UUID().uuidString)")
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fileManager.removeItem(at: staging) }
        var completed: Int64 = 0
        for file in manifest.files {
            try Task.checkCancellation()
            let original = try checkedChild(source, file.path)
            let attributes = try? original.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard attributes?.isRegularFile == true, attributes?.fileSize.map(Int64.init) == file.size else {
                throw LocalAIError.verificationFailed(file.path)
            }
            let copy = try checkedChild(staging, file.path)
            try fileManager.copyItem(at: original, to: copy)
            completed += file.size
            await progress(completed, manifest.downloadSize, true)
            try verifyFile(file, at: try checkedChild(staging, file.path))
        }
        try JSONEncoder().encode(manifest).write(to: checkedChild(staging, "manifest.json"), options: .atomic)
        return try await commit(manifest, staging: staging, beforeCommit: beforeCommit)
    }

    private func commit(_ manifest: LocalAIModelManifest, staging: URL,
                        beforeCommit: @Sendable () async throws -> Void) async throws -> InstalledAIModel {
        try Task.checkCancellation()
        try await beforeCommit()
        try Task.checkCancellation()
        let destination = try checkedChild(directory("Models"), manifest.id)
        if fileManager.fileExists(atPath: destination.path) {
            _ = try fileManager.replaceItemAt(destination, withItemAt: staging)
        } else {
            try fileManager.moveItem(at: staging, to: destination)
        }
        return InstalledAIModel(manifest: manifest, directory: URL(fileURLWithPath: destination.path, isDirectory: true))
    }

    func installed(_ modelID: String) throws -> InstalledAIModel? {
        try prepare()
        let location = try checkedChild(directory("Models"), modelID)
        guard fileManager.fileExists(atPath: location.path) else { return nil }
        let manifestURL = try checkedChild(location, "manifest.json")
        let manifest = try JSONDecoder().decode(LocalAIModelManifest.self, from: Data(contentsOf: manifestURL))
        try manifest.validate()
        guard manifest.id == modelID else { throw LocalAIError.invalidManifest }
        if manifest.isLocalImport {
            let expected = Set(manifest.files.map(\.path) + ["manifest.json"])
            guard Set(try fileManager.contentsOfDirectory(atPath: location.path)) == expected else {
                throw LocalAIError.invalidManifest
            }
        }
        for file in manifest.files { try verifyFile(file, at: checkedChild(location, file.path)) }
        return InstalledAIModel(manifest: manifest, directory: URL(fileURLWithPath: location.path, isDirectory: true))
    }

    func hasPartial(_ manifest: LocalAIModelManifest) throws -> Bool {
        try manifest.validate()
        return fileManager.fileExists(atPath: try checkedChild(directory("Cache"), "\(manifest.id)-\(manifest.version).partial").path)
    }

    func removePartial(_ manifest: LocalAIModelManifest) throws {
        try manifest.validate()
        let location = try checkedChild(directory("Cache"), "\(manifest.id)-\(manifest.version).partial")
        if fileManager.fileExists(atPath: location.path) { try fileManager.removeItem(at: location) }
    }

    func delete(_ modelID: String) throws {
        try prepare()
        let location = try checkedChild(directory("Models"), modelID)
        if fileManager.fileExists(atPath: location.path) { try fileManager.removeItem(at: location) }
    }

    func clearCache() throws {
        try prepare()
        let location = try directory("Cache")
        try fileManager.removeItem(at: location)
        _ = try directory("Cache")
    }

    func removeAllModels() throws {
        try prepare()
        let location = try directory("Models")
        try fileManager.removeItem(at: location)
        _ = try directory("Models")
        try clearCache()
    }

    func preferences() throws -> LocalAIPreferences {
        try prepare()
        let url = try checkedChild(directory("State"), "preferences.json")
        guard fileManager.fileExists(atPath: url.path) else { return LocalAIPreferences() }
        return try JSONDecoder().decode(LocalAIPreferences.self, from: Data(contentsOf: url))
    }

    func savePreferences(_ preferences: LocalAIPreferences) throws {
        try prepare()
        try JSONEncoder().encode(preferences).write(to: checkedChild(directory("State"), "preferences.json"), options: .atomic)
    }

    func usage() throws -> AIStorageUsage {
        try prepare()
        return AIStorageUsage(models: try directorySize(directory("Models")), cache: try directorySize(directory("Cache")))
    }

    private func directorySize(_ url: URL) throws -> Int64 {
        guard let enumerator = fileManager.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey]) else { return 0 }
        var size: Int64 = 0
        for case let item as URL in enumerator {
            let values = try item.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey])
            guard values.isSymbolicLink != true else { throw LocalAIError.unsafeStorage }
            if values.isRegularFile == true { size += Int64(values.fileSize ?? 0) }
        }
        return size
    }

    private func sizeOfFile(_ url: URL) throws -> Int64 {
        guard fileManager.fileExists(atPath: url.path) else { return 0 }
        let attributes = try fileManager.attributesOfItem(atPath: url.path)
        return (attributes[.size] as? NSNumber)?.int64Value ?? 0
    }

    private func verifyFile(_ file: LocalAIModelFile, at url: URL) throws {
        guard try sizeOfFile(url) == file.size else { throw LocalAIError.verificationFailed(file.path) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while let data = try handle.read(upToCount: 1_024 * 1_024), !data.isEmpty {
            try Task.checkCancellation()
            hash.update(data: data)
        }
        let actual = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard actual == file.sha256 else { throw LocalAIError.verificationFailed(file.path) }
    }
}

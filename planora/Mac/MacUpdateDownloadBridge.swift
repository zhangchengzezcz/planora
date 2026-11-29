#if os(macOS)
import Foundation
import Network

@MainActor
final class MacUpdateDownloadBridge {
    private struct Archive: Sendable {
        let url: URL
        let size: Int64
        let version: String
        let policy: LocalAIDownloadPolicy
        let meter: DownloadMeter
    }

    private let storage: LocalAIStorage
    let monitor = DownloadMonitor()
    private(set) var routedMeter: DownloadMeter?
    private let queue = DispatchQueue(label: "Planora.UpdateArchive", qos: .utility)
    private var listener: NWListener?
    private var port: UInt16?
    private var routes: [String: Archive] = [:]
    private var connections: [UUID: (NWConnection, Task<Void, Never>)] = [:]
    private var activeArchive: Archive?
    private(set) var discardTask: Task<Void, Never>?

    init(storage: LocalAIStorage = LocalAIStorage(root: LocalAIStorage.defaultRoot.deletingLastPathComponent()
        .appendingPathComponent("Updates", isDirectory: true))) {
        self.storage = storage
    }

    func start() {
        guard listener == nil else { return }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        guard let listener = try? NWListener(using: parameters) else { return }
        self.listener = listener
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            Task { @MainActor in
                guard let self else { return }
                switch state {
                case .ready: self.port = listener?.port?.rawValue
                case .failed, .cancelled: self.port = nil
                default: break
                }
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in
                guard let self else { connection.cancel(); return }
                self.accept(connection)
            }
        }
        listener.start(queue: queue)
    }

    func route(url: URL, length: UInt64, version: String) -> URL? {
        guard discardTask == nil, let port, let size = Int64(exactly: length),
              LocalAIStorage.allowsSparkleArchive(url, size: size) else { return nil }
        let token = "/\(UUID().uuidString)/update.zip"
        let policy = LocalAIDownloadPolicy.configured(.standard)
        let meter = DownloadMeter()
        meter.setProgress(0, total: size)
        meter.setLimit(policy.connections)
        routedMeter = meter
        monitor.start(meter)
        let archive = Archive(url: url, size: size, version: version, policy: policy, meter: meter)
        routes[token] = archive
        activeArchive = archive
        return URL(string: "http://127.0.0.1:\(port)\(token)")
    }

    func cancelSession() {
        if let routedMeter { monitor.finish(routedMeter) }
        routedMeter = nil
        activeArchive = nil
        routes.removeAll()
        for (connection, task) in connections.values { task.cancel(); connection.cancel() }
        connections.removeAll()
    }

    func cancelDownloadAndDiscard() {
        guard let archive = activeArchive else { return }
        let tasks = connections.values.map { $0.1 }
        cancelSession()
        discardTask = Task { [weak self, storage] in
            for task in tasks { await task.value }
            do { try await storage.removePartialSparkleArchive(url: archive.url, size: archive.size, version: archive.version) }
            catch { NSLog("Planora could not discard the canceled update: %@", error.localizedDescription) }
            self?.discardTask = nil
        }
    }

    func stop() {
        cancelSession()
        listener?.cancel()
        listener = nil
        port = nil
    }

    private func accept(_ connection: NWConnection) {
        guard !routes.isEmpty, connections.count < 2 else { connection.cancel(); return }
        let id = UUID()
        let task = Task { [weak self] in
            guard let self else { connection.cancel(); return }
            defer { self.connections.removeValue(forKey: id); connection.cancel() }
            do {
                let route = try await Self.readRoute(connection)
                guard let archive = self.routes.removeValue(forKey: route) else {
                    try await Self.send(Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8), to: connection)
                    return
                }
                let file = try await self.storage.fetchSparkleArchive(url: archive.url, size: archive.size,
                    version: archive.version, policy: archive.policy, meter: archive.meter)
                try await Task.detached(priority: .utility) {
                    try await Self.serve(file: file, size: archive.size, to: connection)
                }.value
                try? await self.storage.discardDeliveredSparkleArchive(file)
            } catch {
                if !Task.isCancelled {
                    try? await Self.send(Data("HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8), to: connection)
                }
            }
        }
        connections[id] = (connection, task)
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .cancelled, .failed:
                Task { @MainActor in self?.connections[id]?.1.cancel() }
            default: break
            }
        }
        connection.start(queue: queue)
    }

    private nonisolated static func readRoute(_ connection: NWConnection) async throws -> String {
        var buffer = Data()
        let readTimeout = Task {
            do { try await Task.sleep(for: .seconds(5)); connection.cancel() } catch { }
        }
        defer { readTimeout.cancel() }
        while buffer.count < 4096 {
            let packet: Data = try await withCheckedThrowingContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 4096 - buffer.count) { data, _, _, error in
                    if let error { continuation.resume(throwing: error) }
                    else { continuation.resume(returning: data ?? Data()) }
                }
            }
            guard !packet.isEmpty else { break }
            buffer.append(packet)
            if buffer.range(of: Data("\r\n\r\n".utf8)) != nil,
               let first = String(data: buffer, encoding: .ascii)?.split(separator: "\r\n").first {
                let fields = first.split(separator: " ")
                guard fields.count == 3, fields[0] == "GET", fields[2].hasPrefix("HTTP/1.") else { break }
                return String(fields[1])
            }
        }
        throw LocalAIError.invalidRequest
    }

    private nonisolated static func serve(file: URL, size: Int64, to connection: NWConnection) async throws {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let headers = "HTTP/1.1 200 OK\r\nContent-Length: \(size)\r\nContent-Type: application/zip\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n"
        try await send(Data(headers.utf8), to: connection)
        var remaining = size
        while remaining > 0 {
            guard let data = try handle.read(upToCount: Int(min(256 * 1_024, remaining))), !data.isEmpty else {
                throw LocalAIError.invalidResponse
            }
            try await send(data, to: connection)
            remaining -= Int64(data.count)
        }
    }

    private nonisolated static func send(_ data: Data, to connection: NWConnection) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume() }
            })
        }
    }
}
#endif

import Foundation
import Observation
import os

nonisolated final class DownloadMeter: Sendable {
    struct Reading: Sendable {
        var received: Int64 = 0
        var completed: Int64 = 0
        var total: Int64 = 0
        var activeRequests = 0
        var parallelLimit = 1
    }

    private let value = OSAllocatedUnfairLock(initialState: Reading())

    func read() -> Reading { value.withLock { $0 } }
    func receive(_ bytes: Int64) { value.withLock { $0.received += max(0, bytes) } }
    func beginRequest() { value.withLock { $0.activeRequests += 1 } }
    func endRequest() { value.withLock { $0.activeRequests = max(0, $0.activeRequests - 1) } }
    func setLimit(_ limit: Int) { value.withLock { $0.parallelLimit = limit } }
    func setProgress(_ completed: Int64, total: Int64) {
        value.withLock {
            $0.completed = completed
            $0.total = total
        }
    }
}

@MainActor @Observable
final class DownloadMonitor {
    struct Sample: Identifiable {
        let id: Double
        let bytesPerSecond: Int64
    }

    private(set) var reading = DownloadMeter.Reading()
    private(set) var samples: [Sample] = []
    private(set) var bytesPerSecond: Int64 = 0
    private(set) var running = false
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var lastSample: (time: Double, bytes: Int64)?

    func start(_ meter: DownloadMeter) {
        timer?.cancel()
        samples = []
        bytesPerSecond = 0
        running = true
        reading = meter.read()
        lastSample = (ProcessInfo.processInfo.systemUptime, reading.received)
        timer = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self else { return }
                self.sample(meter.read(), time: ProcessInfo.processInfo.systemUptime)
            }
        }
    }

    func finish(_ meter: DownloadMeter) {
        timer?.cancel()
        timer = nil
        let time = ProcessInfo.processInfo.systemUptime
        if time - (lastSample?.time ?? time) >= 0.25 { sample(meter.read(), time: time) }
        else { reading = meter.read() }
        running = false
        reading.activeRequests = 0
        bytesPerSecond = 0
    }

    func sample(_ latest: DownloadMeter.Reading, time: Double) {
        reading = latest
        if let lastSample, time > lastSample.time {
            bytesPerSecond = Int64((Double(max(0, latest.received - lastSample.bytes)) / (time - lastSample.time)).rounded())
            samples.append(Sample(id: time, bytesPerSecond: bytesPerSecond))
            samples.removeAll { $0.id < time - 120 }
        }
        lastSample = (time, latest.received)
    }
}

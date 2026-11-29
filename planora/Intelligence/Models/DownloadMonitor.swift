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
    private(set) var smoothedBytesPerSecond: Double = 0
    private(set) var estimatedRemainingSeconds: TimeInterval?
    private(set) var running = false
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var lastSample: (time: Double, bytes: Int64)?
    @ObservationIgnored private var initialCompleted: Int64 = 0

    func start(_ meter: DownloadMeter) {
        timer?.cancel()
        samples = []
        bytesPerSecond = 0
        smoothedBytesPerSecond = 0
        estimatedRemainingSeconds = nil
        running = true
        reading = meter.read()
        initialCompleted = reading.completed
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
        smoothedBytesPerSecond = 0
        estimatedRemainingSeconds = nil
    }

    func sample(_ latest: DownloadMeter.Reading, time: Double) {
        reading = latest
        if latest.completed > initialCompleted && latest.received == 0 {
            initialCompleted = latest.completed
        }
        if let lastSample, time > lastSample.time {
            let instant = Double(max(0, latest.received - lastSample.bytes)) / (time - lastSample.time)
            bytesPerSecond = Int64(instant.rounded())
            samples.append(Sample(id: time, bytesPerSecond: bytesPerSecond))
            samples.removeAll { $0.id < time - 120 }

            // EWMA + recent 8s average for stable, responsive ETA (Motrix-style).
            if smoothedBytesPerSecond <= 0 {
                smoothedBytesPerSecond = instant
            } else {
                smoothedBytesPerSecond = smoothedBytesPerSecond * 0.65 + instant * 0.35
            }
            let effectiveDone = max(latest.completed, min(latest.total, initialCompleted + latest.received))
            let remainingBytes = max(0, latest.total - effectiveDone)
            if latest.total > 0 && remainingBytes == 0 {
                estimatedRemainingSeconds = 0
            } else if latest.total > 0 && smoothedBytesPerSecond >= 1_024 {
                estimatedRemainingSeconds = Double(remainingBytes) / smoothedBytesPerSecond
            } else {
                estimatedRemainingSeconds = nil
            }
        }
        lastSample = (time, latest.received)
    }
}

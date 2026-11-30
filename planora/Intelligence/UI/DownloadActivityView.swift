#if os(macOS) || os(iOS)
import Charts
import SwiftUI

struct DownloadRateLabel: View {
    let monitor: DownloadMonitor
    static func speed(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) + "/s"
    }

    static func etaText(_ seconds: TimeInterval?, running: Bool) -> String? {
        let t = AILocalized.text
        guard running else { return nil }
        guard let seconds, seconds.isFinite, seconds >= 0 else {
            return t("Estimating…", "计算剩余时间…")
        }
        let total = Int(seconds.rounded(.up))
        if total <= 1 { return t("Almost done", "即将完成") }
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return t("~\(hours)h \(minutes)m left", "剩余约 \(hours) 小时 \(minutes) 分")
        }
        if minutes > 0 {
            return t("~\(minutes)m \(secs)s left", "剩余约 \(minutes) 分 \(secs) 秒")
        }
        return t("~\(secs)s left", "剩余约 \(secs) 秒")
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { metrics }
            VStack(alignment: .leading, spacing: 4) { metrics }
        }
        .font(.callout)
        .monospacedDigit()
    }

    @ViewBuilder private var metrics: some View {
        let t = AILocalized.text
        Label(Self.speed(monitor.bytesPerSecond), systemImage: "speedometer")
            .accessibilityLabel(t("Download Speed", "下载速度") + ": " + Self.speed(monitor.bytesPerSecond))
        if let eta = Self.etaText(monitor.estimatedRemainingSeconds, running: monitor.running) {
            Label(eta, systemImage: "clock")
                .accessibilityLabel(t("Estimated Time Remaining", "预计剩余时间") + ": " + eta)
        }
        Label("\(monitor.reading.activeRequests) / \(monitor.reading.parallelLimit)", systemImage: "point.3.connected.trianglepath.dotted")
            .help(t("Active range requests / parallel limit", "活跃下载请求／并发上限"))
            .accessibilityLabel(t("Active download requests / parallel limit", "活跃下载请求／并发上限")
                + ": \(monitor.reading.activeRequests) / \(monitor.reading.parallelLimit)")
    }
}

struct DownloadActivityView: View {
    let monitor: DownloadMonitor

    var body: some View {
        let t = AILocalized.text
        let newest = monitor.samples.last?.id ?? 0
        VStack(alignment: .leading, spacing: 12) {
            Text(t("Download Activity", "下载活动")).font(.headline)
            DownloadRateLabel(monitor: monitor)
            Chart(monitor.samples) { sample in
                let speed = Double(sample.bytesPerSecond) / 1_000_000
                AreaMark(x: .value("Seconds", sample.id - newest), y: .value("MB/s", speed))
                    .foregroundStyle(Color.accentColor.opacity(0.12))
                LineMark(x: .value("Seconds", sample.id - newest), y: .value("MB/s", speed))
                    .foregroundStyle(Color.accentColor)
            }
            .chartXScale(domain: -120.0...0.0)
            .chartXAxis {
                AxisMarks(values: [-120.0, -60.0, 0.0]) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let seconds = value.as(Double.self) {
                            Text(seconds == 0 ? t("Now", "现在") : "\(Int(seconds)) s")
                        }
                    }
                }
            }
            .chartYAxisLabel("MB/s")
            .frame(height: 150)
            .accessibilityLabel(t("Download speed over the last two minutes", "最近两分钟的下载速度"))
            .overlay {
                if monitor.samples.count < 2 {
                    Text(t("Waiting for samples", "等待速度采样")).font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .frame(idealWidth: 340, maxWidth: 380)
    }
}
#endif

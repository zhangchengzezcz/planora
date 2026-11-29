#if os(macOS)
import Charts
import SwiftUI

struct DownloadRateLabel: View {
    let monitor: DownloadMonitor
    static func speed(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) + "/s"
    }

    var body: some View {
        let t = IntelligenceSettingsView.title
        HStack(spacing: 12) {
            Label(Self.speed(monitor.bytesPerSecond), systemImage: "speedometer")
                .accessibilityLabel(t("Download Speed", "下载速度") + ": " + Self.speed(monitor.bytesPerSecond))
            Label("\(monitor.reading.activeRequests) / \(monitor.reading.parallelLimit)", systemImage: "point.3.connected.trianglepath.dotted")
                .help(t("Active range requests / parallel limit", "活跃下载请求／并发上限"))
                .accessibilityLabel(t("Active download requests / parallel limit", "活跃下载请求／并发上限")
                    + ": \(monitor.reading.activeRequests) / \(monitor.reading.parallelLimit)")
        }
        .font(.callout)
        .monospacedDigit()
    }
}

struct DownloadActivityView: View {
    let monitor: DownloadMonitor

    var body: some View {
        let t = IntelligenceSettingsView.title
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
        .frame(width: 340)
    }
}
#endif

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import planora

@MainActor
final class MacPrivacyAndUpdateTests: XCTestCase {
    func testWelcomeWindowKeepsItsRatioWithoutWindowControls() {
        let display = NSRect(x: 0, y: 0, width: 1512, height: 982)
        let window = PlanoraWelcomeWindow(availableFrame: display,
            welcome: PlanoraPrivacyWelcome(hasAgreed: .constant(false), onContinue: {}, onDecline: {}))
        window.contentView?.layoutSubtreeIfNeeded()
        let types: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        XCTAssertTrue(types.allSatisfy { window.standardWindowButton($0)?.isHidden != false })
        XCTAssertEqual(window.frame.size, NSSize(width: 1120, height: 760))
        XCTAssertTrue(display.contains(window.frame))
        XCTAssertFalse(window.styleMask.contains(.resizable))
        XCTAssertTrue(window.collectionBehavior.contains(.fullScreenNone))
        XCTAssertTrue(window.canBecomeKey)
        XCTAssertEqual(window.contentView?.frame.size, window.frame.size)
        let smaller = NSRect(x: 0, y: 0, width: 1280, height: 650)
        let frame = PlanoraWelcomeWindow.preferredFrame(in: smaller)
        XCTAssertTrue(smaller.contains(frame))
        XCTAssertEqual(frame.width / frame.height, 1120 / 760.0, accuracy: 0.005)
        window.fit(to: smaller)
        XCTAssertEqual(window.frame, frame)
    }

    func testAgreementRevisionAndWelcomeLayout() async throws {
        XCTAssertFalse(PlanoraPrivacyConsent.permitsUse(acceptedRevision: 0))
        XCTAssertFalse(PlanoraPrivacyConsent.permitsUse(acceptedRevision: 1))
        XCTAssertTrue(PlanoraPrivacyConsent.permitsUse(acceptedRevision: PlanoraPrivacyConsent.revision))
        XCTAssertEqual(PlanoraAgreementDocument.terms.title(in: .init(identifier: "en")), "Planora User Agreement")
        XCTAssertEqual(PlanoraAgreementDocument.privacy.title(in: .init(identifier: "zh-Hans")), "Planora 隐私政策")
        for (label, scheme, checked, language, isUpgrade) in [("Chinese, fresh", ColorScheme.light, false, "zh-Hans", false),
                                                   ("English, upgrade", .dark, false, "en", true),
                                                   ("Chinese, upgrade", .light, false, "zh-Hans", true)] {
            let view = NSHostingView(rootView: PlanoraPrivacyWelcome(hasAgreed: .constant(checked),
                onContinue: {}, onDecline: {}, language: .init(identifier: language), isUpgrade: isUpgrade)
                .environment(\.colorScheme, scheme))
            view.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            view.frame = .init(x: 0, y: 0, width: 1120, height: 760)
            let window = PlanoraWelcomeWindow(availableFrame: .init(x: 0, y: 0, width: 1512, height: 982))
            window.contentView = view
            window.orderFront(nil)
            defer { window.close() }
            try await Task.sleep(for: .milliseconds(350))
            view.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let attachment = XCTAttachment(data: try XCTUnwrap(bitmap.representation(using: .png, properties: [:])),
                                           uniformTypeIdentifier: "public.png")
            attachment.name = "Planora 2.3 Privacy Welcome - \(label)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    func testLoopbackArchiveUsesTheRangedDownloaderAndServesIdenticalBytes() async throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("Update-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let bytes = Data(repeating: 96, count: 4 * 1024 * 1024) + Data([1, 2, 3])
        let storage = LocalAIStorage(root: root, transport: AIModelTransport { file, range in
            XCTAssertTrue(file.downloadURL?.path.hasPrefix("/zhangchengzezcz/planora/") == true)
            try await Task.sleep(for: .milliseconds(1_200))
            let url = root.appendingPathComponent(UUID().uuidString)
            try bytes.subdata(in: Int(range.lowerBound)..<Int(range.upperBound)).write(to: url)
            return AIModelDownloadChunk(temporaryURL: url, length: range.upperBound - range.lowerBound)
        })
        let bridge = MacUpdateDownloadBridge(storage: storage)
        bridge.start()
        defer { bridge.stop() }
        let source = try XCTUnwrap(URL(string: "https://github.com/zhangchengzezcz/planora/releases/download/2.0/Planora-2.0-macOS.zip"))
        var local: URL?
        for _ in 0..<100 {
            local = bridge.route(url: source, length: UInt64(bytes.count), version: "47")
            if local != nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let url = try XCTUnwrap(local)
        XCTAssertEqual(url.host, "127.0.0.1")
        let bridged = try XCTUnwrap(bridge.routedMeter)
        let wire = DownloadMeter()
        let file = LocalAIModelFile(path: "update.zip", downloadURL: url, size: Int64(bytes.count), sha256: "")
        let transfer = Task { try await AIModelTransport.live.transfer(file, range: 0..<file.size, meter: wire) }
        defer { transfer.cancel() }
        for _ in 0..<80 {
            if bridged.read().activeRequests > 0 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertGreaterThan(bridged.read().activeRequests, 0)
        XCTAssertEqual(bridged.read().completed, 0)
        XCTAssertEqual(wire.read().received, 0)
        let chunk = try await transfer.value
        defer { try? FileManager.default.removeItem(at: chunk.temporaryURL) }
        let downloaded = try Data(contentsOf: chunk.temporaryURL)
        XCTAssertEqual(downloaded, bytes)
        XCTAssertEqual(bridged.read().received, file.size)
        XCTAssertEqual(bridged.read().completed, file.size)
        XCTAssertEqual(bridged.read().activeRequests, 0)
        XCTAssertEqual(wire.read().received, file.size)
        XCTAssertNil(bridge.route(url: URL(string: "https://example.com/other.zip")!, length: 100, version: "47"))
    }

    func testTransferMonitorSeparatesResumedBytesFromRateAndLimitsHistory() {
        let meter = DownloadMeter()
        let monitor = DownloadMonitor()
        meter.setProgress(2_000_000, total: 5_000_000)
        monitor.sample(meter.read(), time: 100)
        meter.receive(1_500_000)
        meter.beginRequest()
        meter.setLimit(4)
        monitor.sample(meter.read(), time: 101.5)
        XCTAssertEqual(monitor.bytesPerSecond, 1_000_000)
        XCTAssertEqual(monitor.reading.completed, 2_000_000)
        XCTAssertEqual(monitor.reading.activeRequests, 1)
        XCTAssertEqual(monitor.reading.parallelLimit, 4)
        meter.endRequest()
        monitor.sample(meter.read(), time: 222)
        XCTAssertEqual(monitor.reading.activeRequests, 0)
        XCTAssertEqual(monitor.bytesPerSecond, 0)
        XCTAssertEqual(monitor.samples.count, 1)
    }

    func testExplicitUpdateCancellationDiscardsStaging() async throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("UpdateCancel-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = LocalAIStorage(root: root, transport: AIModelTransport { _, _ in
            try await Task.sleep(for: .seconds(30))
            throw URLError(.cancelled)
        })
        let bridge = MacUpdateDownloadBridge(storage: storage)
        bridge.start()
        defer { bridge.stop() }
        let source = try XCTUnwrap(URL(string: "https://github.com/zhangchengzezcz/planora/releases/download/2.0/Planora-2.0-macOS.zip"))
        var local: URL?
        for _ in 0..<100 {
            local = bridge.route(url: source, length: 8 * 1_024 * 1_024, version: "47")
            if local != nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let url = try XCTUnwrap(local)
        let meter = try XCTUnwrap(bridge.routedMeter)
        let request = Task { try await URLSession.shared.data(from: url) }
        defer { request.cancel() }
        for _ in 0..<100 {
            if meter.read().activeRequests > 0 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let cache = root.appendingPathComponent("Cache")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: cache.path).count, 1)
        bridge.cancelDownloadAndDiscard()
        await bridge.discardTask?.value
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: cache.path).isEmpty)
        XCTAssertNil(bridge.routedMeter)
    }
}
#endif

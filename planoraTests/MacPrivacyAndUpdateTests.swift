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
            attachment.name = "Planora 2.1 Privacy Welcome - \(label)"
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
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        let (downloaded, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(downloaded, bytes)
        XCTAssertNil(bridge.route(url: URL(string: "https://example.com/other.zip")!, length: 100, version: "47"))
    }
}
#endif

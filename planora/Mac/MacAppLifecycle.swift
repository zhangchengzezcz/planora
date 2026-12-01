#if os(macOS)
import AppKit
import SwiftUI

@MainActor
final class MacMainWindowPresenter {
    static let shared = MacMainWindowPresenter()
    nonisolated(unsafe) private let notificationCenter: NotificationCenter
    private let prepareApplication: () -> Void
    private let isApplicationActive: () -> Bool
    private let activateApplication: () -> Void
    private let showExistingWindow: () -> Bool
    private var pendingOpenWindow: (() -> Void)?
    nonisolated(unsafe) private var activationObserver: NSObjectProtocol?
    nonisolated(unsafe) private var fallbackTask: Task<Void, Never>?
    private let fallbackDelay: Duration?

    init(notificationCenter: NotificationCenter = .default,
         prepareApplication: (() -> Void)? = nil,
         isApplicationActive: (() -> Bool)? = nil,
         activateApplication: (() -> Void)? = nil,
         showExistingWindow: (() -> Bool)? = nil,
         fallbackDelay: Duration? = nil) {
        self.notificationCenter = notificationCenter
        self.prepareApplication = prepareApplication ?? {
            if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        }
        self.isApplicationActive = isApplicationActive ?? { NSApp.isActive }
        self.activateApplication = activateApplication ?? {
            NSRunningApplication.current.activate(options: [.activateAllWindows])
            NSApp.activate()
        }
        self.showExistingWindow = showExistingWindow ?? { MacMainWindowLifecycle.WindowObserver.showExistingWindow() }
        self.fallbackDelay = fallbackDelay
    }

    func request(openWindow: @escaping () -> Void) {
        pendingOpenWindow = openWindow
        prepareApplication()
        if isApplicationActive() {
            presentPendingWindow(force: false)
        } else if activationObserver == nil {
            // App activation is asynchronous. Do not restore a window in the previous app's Space.
            activationObserver = notificationCenter.addObserver(
                forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.presentPendingWindow(force: false) }
            }
            activateApplication()
            // Safety fallback for .accessory -> .regular transition on macOS when triggered from status bar.
            if let delay = fallbackDelay ?? (self === MacMainWindowPresenter.shared ? .milliseconds(250) : nil) {
                fallbackTask?.cancel()
                fallbackTask = Task { [weak self] in
                    try? await Task.sleep(for: delay)
                    self?.presentPendingWindow(force: true)
                }
            }
        }
    }

    private func presentPendingWindow(force: Bool) {
        guard (force || isApplicationActive()), let openWindow = pendingOpenWindow else { return }
        pendingOpenWindow = nil
        fallbackTask?.cancel()
        fallbackTask = nil
        if let activationObserver { notificationCenter.removeObserver(activationObserver) }
        activationObserver = nil
        if !showExistingWindow() { openWindow() }
    }

    deinit {
        fallbackTask?.cancel()
        if let activationObserver { notificationCenter.removeObserver(activationObserver) }
    }
}

enum MacCloseBehavior: String, CaseIterable, Identifiable {
    case ask, background, quit
    var id: String { rawValue }
    static let key = "planora.window-close-behavior"
    var title: String {
        let chinese = PlanoraLocalization.preferredLocale.language.languageCode?.identifier == "zh"
        switch self {
        case .ask: return chinese ? "关闭时询问" : "Ask When Closing"
        case .background: return chinese ? "在菜单栏后台运行" : "Keep Running in Menu Bar"
        case .quit: return chinese ? "退出应用" : "Quit App"
        }
    }
}

@MainActor
struct MacMainWindowLifecycle: NSViewRepresentable {
    static var isTerminating = false
    static let didBecomeKey = Notification.Name("planora.main-window-did-become-key")
    static var canPresentMainContent: Bool {
        NSApp.isActive && WindowObserver.hasKeyMainWindow
    }
    func makeNSView(context: Context) -> WindowObserver { WindowObserver() }
    func updateNSView(_ view: WindowObserver, context: Context) {}

    final class WindowObserver: NSView {
        private static let mainWindows = NSHashTable<NSWindow>.weakObjects()
        static var hasKeyMainWindow: Bool {
            mainWindows.allObjects.contains(where: { $0.isKeyWindow })
        }
        static func showExistingWindow() -> Bool {
            let tracked = mainWindows.allObjects
            let visibleOrMini = tracked.filter { $0.isVisible || $0.isMiniaturized }
            guard let window = visibleOrMini.first(where: { $0.isKeyWindow }) ?? visibleOrMini.first ?? tracked.first else {
                return false
            }
            window.alphaValue = 1
            if window.isMiniaturized {
                window.deminiaturize(nil)
            } else {
                window.makeKeyAndOrderFront(nil)
            }
            return true
        }
        nonisolated(unsafe) private var observers: [NSObjectProtocol] = []
        private weak var observedWindow: NSWindow?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, window !== observedWindow else { return }
            observers.forEach(NotificationCenter.default.removeObserver)
            observers.removeAll()
            observedWindow = window
            Self.mainWindows.add(window)
            observers.append(NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    if NSApp.activationPolicy() != .regular {
                        NSApp.setActivationPolicy(.regular)
                    }
                    NotificationCenter.default.post(name: MacMainWindowLifecycle.didBecomeKey, object: nil)
                }
            })
            observers.append(NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main
            ) { [weak window] _ in
                Task { @MainActor in
                    guard !Self.mainWindows.allObjects.contains(where: {
                        $0 !== window && $0.isVisible
                    }) else { return }
                    Self.handleLastWindowClosed()
                }
            })
        }

        private static func handleLastWindowClosed() {
            guard !MacMainWindowLifecycle.isTerminating else { return }
            let defaults = UserDefaults.standard
            var behavior = MacCloseBehavior(rawValue: defaults.string(forKey: MacCloseBehavior.key) ?? "ask") ?? .ask
            if behavior == .ask {
                let chinese = PlanoraLocalization.preferredLocale.language.languageCode?.identifier == "zh"
                let alert = NSAlert()
                alert.messageText = chinese ? "关闭窗口后，Planora 要继续运行吗？" : "Keep Planora running after closing the window?"
                alert.informativeText = chinese
                    ? "后台运行会隐藏 Dock 图标，并保留菜单栏。你可以稍后在设置中更改。"
                    : "Background mode hides the Dock icon and keeps the menu bar available. You can change this in Settings."
                alert.addButton(withTitle: MacCloseBehavior.background.title)
                alert.addButton(withTitle: MacCloseBehavior.quit.title)
                behavior = alert.runModal() == .alertFirstButtonReturn ? .background : .quit
                defaults.set(behavior.rawValue, forKey: MacCloseBehavior.key)
            }
            if behavior == .background {
                NSApp.setActivationPolicy(.accessory)
                MacMenuBarController.shared.status?.isVisible = true
            } else {
                NSApp.terminate(nil)
            }
        }

        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }
}
#endif

#if os(macOS)
import AppKit
import SwiftData
import SwiftUI

@MainActor
private enum MacMenuGlass {
    static let radius: CGFloat = 27
    static let blurMask = makeMask(opacity: 0.86)
    static let tintMask = makeMask(opacity: 1)

    private static func makeMask(opacity: CGFloat) -> NSImage {
        let edge = radius * 2 + 2
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }
            context.setBlendMode(.copy)
            context.setFillColor(gray: 0, alpha: opacity)
            context.addPath(CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.fillPath()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

enum PlanoraMenuBarIcon {
    static let size = NSSize(width: 22, height: 18)
    static let image: NSImage = {
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setFill()
            let artwork = NSBezierPath()
            let bars: [(CGFloat, CGFloat, CGFloat)] = [
                (205, 230, 190), (435, 230, 395), (140, 390, 450), (630, 390, 255),
                (125, 550, 175), (340, 550, 510), (190, 710, 315), (545, 710, 235)
            ]
            // Original Flow01...Flow08 icon geometry, without its background.
            for (x, y, width) in bars {
                artwork.append(NSBezierPath(roundedRect: NSRect(x: x,
                    y: 1024 - y - 102, width: width, height: 102),
                    xRadius: 36, yRadius: 36))
            }
            var rotation = AffineTransform()
            rotation.rotate(byDegrees: 12)
            artwork.transform(using: rotation)
            let bounds = artwork.bounds
            let scale = min((size.width - 1) / bounds.width, (size.height - 1) / bounds.height)
            var placement = AffineTransform()
            placement.translate(x: size.width / 2, y: size.height / 2)
            placement.scale(scale)
            placement.translate(x: -bounds.midX, y: -bounds.midY)
            artwork.transform(using: placement)
            artwork.fill()
            return true
        }
        image.isTemplate = true
        return image
    }()
}

struct MacMenuBarView: View {
    static let cornerRadius = MacMenuGlass.radius
    let onOpenMain: () -> Void
    let onAskAI: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    @Query(sort: \PlanoraTask.createdDate) private var tasks: [PlanoraTask]
    @State private var connection = ManageBacConnectionStorage.load()

    static func rankedOpenTasks(_ tasks: [PlanoraTask]) -> [PlanoraTask] {
        tasks.filter { !$0.isCompleted && !$0.isDeleted && !$0.isArchived }
            .sorted {
                if $0.priority != $1.priority { return $0.priority.rawValue > $1.priority.rawValue }
                let lhs = ($0.hasDeadline ? $0.deadline : nil) ?? .distantFuture
                let rhs = ($1.hasDeadline ? $1.deadline : nil) ?? .distantFuture
                if lhs != rhs { return lhs < rhs }
                if $0.createdDate != $1.createdDate { return $0.createdDate > $1.createdDate }
                return $0.id.uuidString < $1.id.uuidString
            }
    }

    var body: some View {
        let pending = Self.rankedOpenTasks(tasks)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Planora").font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                headerControls
            }

            Divider()
            HStack {
                Text("Open Tasks").accessibilityAddTraits(.isHeader)
                Spacer()
                Text(pending.count, format: .number).monospacedDigit()
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)

            if pending.isEmpty {
                Label("No Upcoming Tasks", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            } else {
                VStack(spacing: 0) {
                    ForEach(pending.prefix(2)) { task in
                        MacMenuTaskRow(task: task) {
                            MacTaskRoute.request(task.id)
                            onOpenMain()
                        }
                    }
                }
                .padding(.horizontal, -8)
            }
            Divider()
            if let connection {
                HStack(spacing: 6) {
                    ForEach(ManageBacSyncMode.allCases) { mode in
                        Button(mode.title, systemImage: mode.symbol) {
                            MacSyncRoute.request(.sync(connection, mode))
                            onOpenMain()
                        }
                    }
                    Spacer(minLength: 0)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                Button("Connect Account", systemImage: "link", action: onOpenMain)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            HStack {
                if let date = connection?.lastSyncDate {
                    HStack(spacing: 4) {
                        Text("Last Sync")
                        Text(date, format: .dateTime.month().day().hour().minute())
                    }
                }
                Spacer()
                Button("Quit Planora") { NSApp.terminate(nil) }
                    .buttonStyle(.plain)
                    .padding(.vertical, 4)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 342)
        .background {
            let dark = colorScheme == .dark
            let tint = dark ? Color.black : Color.white
            if reduceTransparency {
                RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous).fill(tint)
            } else {
                LinearGradient(stops: dark ? [
                    .init(color: .black.opacity(0.999), location: 0),
                    .init(color: .black.opacity(0.996), location: 0.57),
                    .init(color: .black.opacity(0.92), location: 0.73),
                    .init(color: .black.opacity(0.58), location: 0.88),
                    .init(color: .black.opacity(0.18), location: 1)
                ] : [
                    .init(color: .white.opacity(0.72), location: 0),
                    .init(color: .white.opacity(0.64), location: 0.57),
                    .init(color: .white.opacity(0.43), location: 0.78),
                    .init(color: .white.opacity(0.12), location: 1)
                ], startPoint: .top, endPoint: .bottom)
                .mask {
                    let r = Self.cornerRadius
                    Image(nsImage: MacMenuGlass.tintMask)
                        .resizable(capInsets: EdgeInsets(top: r, leading: r, bottom: r, trailing: r))
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .manageBacConnectionDidChange)) { _ in
            connection = ManageBacConnectionStorage.load()
        }
    }

    private var headerControls: some View {
        let askAI = AILocalized.text("Ask AI", "问问 AI")
        let openPlanora = String(localized: "Open Planora")
        return HStack(spacing: 0) {
            Button(action: onAskAI) {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles").accessibilityHidden(true)
                    Text(verbatim: "AI")
                }
                .font(.subheadline.weight(.semibold))
                .frame(width: 52, height: 28)
            }
            .buttonStyle(MacMenuHeaderControlStyle())
            .help(askAI)
            .accessibilityLabel(askAI)

            Rectangle()
                .fill(Color.primary.opacity(0.12))
                .frame(width: 1, height: 12)
                .accessibilityHidden(true)

            Button(action: onOpenMain) {
                Image(systemName: "macwindow")
                    .font(.subheadline.weight(.medium))
                    .frame(width: 34, height: 28)
            }
            .buttonStyle(MacMenuHeaderControlStyle())
            .help(openPlanora)
            .accessibilityLabel(openPlanora)
        }
        .padding(2)
        .background(Color.primary.opacity(reduceTransparency ? 0.12 : 0.055), in: Capsule())
    }
}

private struct MacMenuHeaderControlStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .background(Color.primary.opacity(configuration.isPressed ? 0.16 : (hovered ? 0.08 : 0)), in: Capsule())
            .contentShape(Capsule())
            .onHover { hovered = $0 }
    }
}

private struct MacMenuTaskRow: View {
    let task: PlanoraTask
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(task.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                    Text(PlanoraFormat.subjectDisplayName(task.subject))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 3) {
                    HStack(spacing: 4) {
                        if task.displayPriority == .high {
                            Image(systemName: "flag.fill").foregroundStyle(Color.planoraAmber)
                                .accessibilityHidden(true)
                        }
                        Text(task.displayPriority.title)
                    }
                    if task.hasDeadline, let deadline = task.deadline {
                        Text(deadline, format: .dateTime.month(.defaultDigits).day().hour().minute())
                            .foregroundStyle(deadline < Date() ? Color.planoraAmber : Color.secondary)
                            .monospacedDigit()
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(hovered ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

@MainActor
private final class MacMenuGlassPanel: NSPanel {
    var dismiss: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { dismiss?() }
}

@MainActor
final class MacMenuBarController: NSObject {
    static let shared = MacMenuBarController()
    private var menu: MacMenuGlassPanel?
    private var menuContent: NSHostingView<AnyView>?
    private weak var menuAnchor: NSView?
    private var localMouseMonitor: Any?
    private var globalMouseMonitor: Any?
    private(set) var status: NSStatusItem?
    private(set) var chat: NSPanel?
    private var openMainAction: (() -> Void)?
    var menuIsOpen: Bool { menu?.isVisible == true }

    func install(store: PlanoraStore, container: ModelContainer, openMain: @escaping () -> Void) {
        openMainAction = openMain
        if status == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.autosaveName = "com.zhangchengze.planora.menubar"
            item.isVisible = true
            item.button?.image = PlanoraMenuBarIcon.image
            item.button?.toolTip = "Planora"
            item.button?.setAccessibilityLabel("Planora")
            item.button?.target = self
            item.button?.action = #selector(toggleStatusMenu)
            item.button?.sendAction(on: [.leftMouseUp])
            status = item
        } else {
            status?.isVisible = true
        }
        let root = MacMenuBarView(onOpenMain: { [weak self] in
            self?.closeMenu()
            self?.reopenMainWindow()
        }, onAskAI: { [weak self, weak store] in
            self?.showChat(userName: store?.userName ?? "", container: container)
        }).modelContainer(container)
            .fixedSize()
            .onGeometryChange(for: CGSize.self, of: \.size) { [weak self] size in
                self?.positionMenu(contentSize: size)
            }
        if let menuContent { menuContent.rootView = AnyView(root) }
        else { menuContent = NSHostingView(rootView: AnyView(root)) }
    }

    func reopenMainWindow() {
        let open = openMainAction ?? {}
        MacMainWindowPresenter.shared.request(openWindow: open)
    }

    @objc private func toggleStatusMenu() {
        guard let button = status?.button else { return }
        toggleMenu(anchoredTo: button)
    }

    func toggleMenu(anchoredTo anchor: NSView) {
        if menuIsOpen { closeMenu(); return }
        guard let content = menuContent, anchor.window != nil else { return }
        closeMenu()
        let panel = MacMenuGlassPanel(
            contentRect: NSRect(origin: .zero, size: content.fittingSize),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.dismiss = { [weak self] in self?.closeMenu() }
        let glass = NSVisualEffectView()
        glass.blendingMode = .behindWindow
        glass.material = .popover
        glass.state = .active
        glass.wantsLayer = true
        glass.maskImage = MacMenuGlass.blurMask
        glass.layer?.cornerRadius = MacMenuBarView.cornerRadius
        glass.layer?.cornerCurve = .continuous
        glass.layer?.masksToBounds = true
        content.frame = glass.bounds
        content.autoresizingMask = [.width, .height]
        glass.addSubview(content)
        panel.contentView = glass
        menu = panel
        menuAnchor = anchor
        positionMenu(contentSize: content.fittingSize)
        panel.makeKeyAndOrderFront(nil)
        installOutsideClickMonitors()
    }

    private func positionMenu(contentSize: CGSize) {
        guard let menu, let anchor = menuAnchor, let window = anchor.window,
              let frame = (window.screen ?? NSScreen.main)?.visibleFrame,
              contentSize.width > 0, contentSize.height > 0 else { return }
        let button = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let left = min(max(button.midX - contentSize.width / 2, frame.minX + 8),
                       max(frame.minX + 8, frame.maxX - contentSize.width - 8))
        let top = min(button.minY, frame.maxY) - 5
        menu.setFrame(NSRect(x: left, y: max(frame.minY + 8, top - contentSize.height),
                             width: contentSize.width, height: contentSize.height), display: menu.isVisible)
    }

    private func installOutsideClickMonitors() {
        let events: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
            guard let self, self.menuIsOpen, event.window !== self.menu else { return event }
            if let anchor = self.menuAnchor, event.window === anchor.window,
               anchor.bounds.contains(anchor.convert(event.locationInWindow, from: nil)),
               event.type == .leftMouseDown { return event }
            self.closeMenu()
            return event
        }
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] _ in
            Task { @MainActor in self?.closeMenu() }
        }
    }

    private func closeMenu() {
        if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        localMouseMonitor = nil
        globalMouseMonitor = nil
        menuContent?.removeFromSuperview()
        menu?.close()
        menu = nil
        menuAnchor = nil
    }

    func showChat(userName: String, container: ModelContainer) {
        // Close before assigning keyboard focus to the independent panel.
        closeMenu()
        if let chat, chat.isVisible {
            NSRunningApplication.current.activate(options: [.activateAllWindows])
            chat.makeKeyAndOrderFront(nil)
            return
        }
        let screen = status?.button?.window?.screen ?? NSScreen.main ?? NSScreen.screens.first
        let available = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 700)
        let width = min(456, available.width - 32)
        let height = min(600, available.height - 32)
        let buttonFrame = status?.button.flatMap { button in
            button.window?.convertToScreen(button.convert(button.bounds, to: nil))
        }
        let left = min(max((buttonFrame?.midX ?? available.maxX) - width / 2, available.minX + 16),
                       available.maxX - width - 16)
        let window = NSPanel(contentRect: NSRect(x: left, y: available.maxY - height - 12,
                                                width: width, height: height),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered, defer: false)
        window.title = IntelligenceSettingsView.title("Ask AI", "问问 AI")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.isFloatingPanel = true
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.standardWindowButton(.closeButton)?.isHidden = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        let frame = window.frame
        let host = NSHostingView(rootView: IntelligenceChatView(userName: userName, onClose: { [weak window] in
            window?.close()
        }).padding(.top, 14).modelContainer(container))
        host.sizingOptions = []
        window.contentView = host
        window.contentMinSize = NSSize(width: min(width, 350), height: min(height, 410))
        window.setFrame(frame, display: false)
        chat = window
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        window.makeKeyAndOrderFront(nil)
    }

    func remove() {
        closeMenu()
        menuContent = nil
        chat?.close()
        chat = nil
        if let status { NSStatusBar.system.removeStatusItem(status) }
        status = nil
    }
}

struct MacMenuBarInstaller: View {
    let store: PlanoraStore
    @Environment(\.modelContext) private var context
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .task {
                MacMenuBarController.shared.install(store: store, container: context.container) { openWindow(id: "main") }
            }
    }
}

@MainActor
enum MacSyncRoute {
    static var pending: ManageBacFlow?
    static let notification = Notification.Name("planora.open-sync")
    static func request(_ flow: ManageBacFlow) {
        pending = flow
        NotificationCenter.default.post(name: notification, object: nil)
    }
}

@MainActor
enum MacTaskRoute {
    private static var pendingTaskID: UUID?
    static let notification = Notification.Name("planora.open-task")

    static func request(_ taskID: UUID, notificationCenter: NotificationCenter = .default) {
        pendingTaskID = taskID
        notificationCenter.post(name: notification, object: nil)
    }

    static func takePendingTask() -> UUID? {
        defer { pendingTaskID = nil }
        return pendingTaskID
    }
}
#endif

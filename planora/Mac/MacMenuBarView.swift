#if os(macOS)
import AppKit
import SwiftData
import SwiftUI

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
    static let cornerRadius = PlanoraSiriGlassMetrics.floatingCornerRadius
    let onOpenMain: () -> Void
    let onAskAI: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Query(
        filter: #Predicate<PlanoraTask> { !$0.isCompleted && $0.deletedDate == nil && $0.archivedDate == nil },
        sort: \PlanoraTask.createdDate
    ) private var tasks: [PlanoraTask]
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
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                headerControls
            }

            Divider().overlay(Color.white.opacity(0.10))
            if WritingProcessController.shared.recordingState.isActive,
               let activeProject = WritingProcessController.shared.recordingProject {
                MacMenuWritingProcessStrip(project: activeProject)
                Divider().overlay(Color.white.opacity(0.10))
            }
            HStack {
                Text("Open Tasks").accessibilityAddTraits(.isHeader)
                Spacer()
                Text(pending.count, format: .number).monospacedDigit()
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.white.opacity(0.62))

            if pending.isEmpty {
                Label("No Upcoming Tasks", systemImage: "checkmark.circle")
                    .foregroundStyle(Color.white.opacity(0.68))
                    .padding(.vertical, 12)
            } else {
                VStack(spacing: 2) {
                    ForEach(pending.prefix(2)) { task in
                        MacMenuTaskRow(task: task) {
                            MacTaskRoute.request(task.id)
                            onOpenMain()
                        }
                    }
                }
                .padding(.horizontal, -8)
            }
            Divider().overlay(Color.white.opacity(0.10))
            GlassEffectContainer(spacing: 6) {
                if let connection {
                    HStack(spacing: 6) {
                        ForEach(ManageBacSyncMode.allCases) { mode in
                            Button {
                                MacSyncRoute.request(.sync(connection, mode))
                                onOpenMain()
                            } label: {
                                Label(mode.title, systemImage: mode.symbol)
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.regular.interactive(), in: Capsule())
                        }
                        Spacer(minLength: 0)
                    }
                } else {
                    Button(action: onOpenMain) {
                        Label("Connect Account", systemImage: "link")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: Capsule())
                }
            }
            HStack(alignment: .firstTextBaseline) {
                if let date = connection?.lastSyncDate {
                    HStack(spacing: 4) {
                        Text("Last Sync")
                        Text(date, format: .dateTime.month().day().hour().minute())
                    }
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.black)
                }
                Spacer()
                Button("Quit Planora") { NSApp.terminate(nil) }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.black)
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
            }
        }
        .padding(18)
        .frame(width: 342)
        .background {
            PlanoraSiriObsidianVeil()
        }
        .preferredColorScheme(.dark)
        .onReceive(NotificationCenter.default.publisher(for: .manageBacConnectionDidChange)) { _ in
            connection = ManageBacConnectionStorage.load()
        }
    }

    private var headerControls: some View {
        let askAI = AILocalized.text("Ask AI", "问问 AI")
        let openPlanora = String(localized: "Open Planora")
        return GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                Button(action: onAskAI) {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles").accessibilityHidden(true)
                        Text(verbatim: "AI")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .frame(height: 30)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Capsule())
                .help(askAI)
                .accessibilityLabel(askAI)

                Button(action: onOpenMain) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
                .help(openPlanora)
                .accessibilityLabel(openPlanora)
            }
        }
    }
}

private struct MacMenuWritingProcessStrip: View {
    let project: WritingProject
    @Bindable private var controller = WritingProcessController.shared

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(controller.recordingState.isRecording ? Color.red : Color.orange)
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 1) {
                Text(project.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(WritingProcessController.localized(
                    "\(project.frames.count) shots · \(controller.secondsUntilNextCapture)s",
                    "\(project.frames.count) 张 · 距下次 \(controller.secondsUntilNextCapture)s"
                ))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.68))
            }
            Spacer(minLength: 4)
            Button {
                Task { await controller.captureNow(projectID: project.id) }
            } label: {
                Image(systemName: "camera.fill")
                    .font(.caption)
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(0.14), in: Circle())
            }
            .buttonStyle(.plain)
            .help(WritingProcessController.localized("Capture Now", "立即补拍"))

            Button {
                if controller.recordingState.isRecording {
                    controller.pauseRecording()
                } else {
                    controller.resumeRecording()
                }
            } label: {
                Image(systemName: controller.recordingState.isRecording ? "pause.fill" : "play.fill")
                    .font(.caption)
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(0.14), in: Circle())
            }
            .buttonStyle(.plain)
            .help(controller.recordingState.isRecording
                ? WritingProcessController.localized("Pause", "暂停")
                : WritingProcessController.localized("Resume", "继续"))

            Button {
                controller.stopRecording()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.caption)
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Color.red.opacity(0.65), in: Circle())
            }
            .buttonStyle(.plain)
            .help(WritingProcessController.localized("Stop", "结束录制"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
                    Text(task.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(2)
                    Text(PlanoraFormat.subjectDisplayName(task.subject))
                        .font(.caption).foregroundStyle(Color.white.opacity(0.62)).lineLimit(1)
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
                            .foregroundStyle(deadline < Date() ? Color.planoraAmber : Color.white.opacity(0.62))
                            .monospacedDigit()
                    }
                }
                .font(.caption)
                .foregroundStyle(Color.white.opacity(0.62))
                .multilineTextAlignment(.trailing)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(Color.white.opacity(hovered ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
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
    private var compactChatFrame: NSRect?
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
        panel.hasShadow = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.dismiss = { [weak self] in self?.closeMenu() }
        let glass = PlanoraSiriGlassMetrics.makeGlassView(cornerRadius: MacMenuBarView.cornerRadius)
        content.frame = glass.bounds
        content.autoresizingMask = [.width, .height]
        glass.contentView = content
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
        let window = MacMenuGlassPanel(contentRect: NSRect(x: left, y: available.maxY - height - 12,
                                                          width: width, height: height),
            styleMask: [.borderless, .resizable, .nonactivatingPanel],
            backing: .buffered, defer: false)
        window.title = IntelligenceSettingsView.title("Ask AI", "问问 AI")
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.isFloatingPanel = true
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.dismiss = { [weak window] in window?.close() }
        let frame = window.frame
        compactChatFrame = frame
        let expandState = FloatingChatWindowState()
        let host = NSHostingView(rootView: FloatingChatRootView(
            userName: userName,
            expandState: expandState,
            onToggleExpand: { [weak self, weak window] in
                self?.toggleExpandChatWindow(window: window, state: expandState)
            },
            onOpenMain: { [weak self, weak window] in
                window?.close()
                self?.reopenMainWindow()
            },
            onClose: { [weak window] in
                window?.close()
            }
        ).modelContainer(container))
        host.sizingOptions = []
        let glass = PlanoraSiriGlassMetrics.makeGlassView(cornerRadius: PlanoraSiriGlassMetrics.floatingCornerRadius)
        host.frame = glass.bounds
        host.autoresizingMask = [.width, .height]
        glass.contentView = host
        window.contentView = glass
        window.contentMinSize = NSSize(width: min(width, 350), height: min(height, 410))
        window.setFrame(frame, display: false)
        chat = window
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        window.makeKeyAndOrderFront(nil)
    }

    private func toggleExpandChatWindow(window: NSPanel?, state: FloatingChatWindowState) {
        guard let window else { return }
        let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first
        let available = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        if state.isExpanded {
            let fallback = NSRect(x: available.midX - 228, y: available.midY - 300, width: 456, height: 600)
            let saved = compactChatFrame ?? fallback
            let clamped = NSRect(
                x: min(max(saved.minX, available.minX + 12), max(available.minX + 12, available.maxX - saved.width - 12)),
                y: min(max(saved.minY, available.minY + 12), max(available.minY + 12, available.maxY - saved.height - 12)),
                width: min(saved.width, available.width - 24),
                height: min(saved.height, available.height - 24)
            )
            window.setFrame(clamped, display: true, animate: true)
            state.isExpanded = false
        } else {
            guard available.width > 80, available.height > 80 else { return }
            compactChatFrame = window.frame
            let expanded = available.insetBy(dx: 16, dy: 16)
            window.setFrame(expanded, display: true, animate: true)
            state.isExpanded = true
        }
    }

    private struct FloatingChatRootView: View {
        let userName: String
        var expandState: FloatingChatWindowState
        let onToggleExpand: () -> Void
        let onOpenMain: () -> Void
        let onClose: () -> Void

        var body: some View {
            IntelligenceChatView(
                userName: userName,
                isFloatingExpanded: expandState.isExpanded,
                onToggleExpand: onToggleExpand,
                onOpenMain: onOpenMain,
                onClose: onClose
            )
        }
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

@MainActor @Observable
fileprivate final class FloatingChatWindowState {
    var isExpanded = false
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

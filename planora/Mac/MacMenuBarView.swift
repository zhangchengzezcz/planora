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
    let store: PlanoraStore
    let onOpenMain: () -> Void
    let onAskAI: () -> Void
    @Query(sort: \PlanoraTask.createdDate) private var tasks: [PlanoraTask]
    @State private var connection = ManageBacConnectionStorage.load()

    private var upcoming: [PlanoraTask] {
        Array(tasks.filter { !$0.isCompleted && !$0.isDeleted && !$0.isArchived }
            .sorted { ($0.deadline ?? .distantFuture) < ($1.deadline ?? .distantFuture) }.prefix(5))
    }

    var body: some View {
        Group {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Planora").font(.headline)
                        Spacer()
                        Button("Open Planora", systemImage: "macwindow", action: onOpenMain)
                            .labelStyle(.iconOnly).help(String(localized: "Open Planora"))
                    }
                    Divider()
                    Button(IntelligenceSettingsView.title("Ask AI", "问问 AI"), systemImage: "sparkles", action: onAskAI)
                        .buttonStyle(.glass)
                    if upcoming.isEmpty {
                        Text("No Upcoming Tasks").foregroundStyle(.secondary)
                    }
                    ForEach(upcoming) { task in
                        Button {
                            MacTaskRoute.request(task.id)
                            onOpenMain()
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(task.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                                    Spacer(minLength: 4)
                                    if task.displayPriority == .high {
                                        Label(task.priorityDisplayTitle, systemImage: "flag.fill")
                                            .labelStyle(.iconOnly)
                                            .font(.caption)
                                            .foregroundStyle(Color.planoraAmber)
                                            .help(task.priorityDisplayTitle)
                                    }
                                    Text(task.priorityDisplayTitle)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                HStack {
                                    Text(task.subject).lineLimit(1)
                                    Spacer()
                                    if let deadline = task.deadline {
                                        Text(deadline, format: .dateTime.month().day().hour().minute())
                                            .foregroundStyle(deadline < Date() ? Color.planoraAmber : Color.secondary)
                                    }
                                }
                                .font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Divider()
                    if let connection {
                        HStack {
                            ForEach(ManageBacSyncMode.allCases) { mode in
                                Button {
                                    MacSyncRoute.request(.sync(connection, mode))
                                    onOpenMain()
                                } label: {
                                    Label(mode.title, systemImage: mode.symbol)
                                }
                            }
                        }
                        .buttonStyle(.glass)
                    } else {
                        Button("Connect Account", systemImage: "link", action: onOpenMain)
                    }
                    HStack {
                        if let date = connection?.lastSyncDate {
                            HStack(spacing: 4) {
                                Text(String(localized: "Last Sync"))
                                Text(date, format: .dateTime.hour().minute())
                            }
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Quit Planora") { NSApp.terminate(nil) }
                    }
                    .font(.caption)
                }
                .padding(18)
                .frame(width: 360)
        }
        .onReceive(NotificationCenter.default.publisher(for: .manageBacConnectionDidChange)) { _ in
            connection = ManageBacConnectionStorage.load()
        }
    }
}

@MainActor
final class MacMenuBarController: NSObject {
    static let shared = MacMenuBarController()
    private let popover = NSPopover()
    private(set) var status: NSStatusItem?
    private(set) var chat: NSPanel?
    private var openMainAction: (() -> Void)?
    var menuIsOpen: Bool { popover.isShown }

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
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: MacMenuBarView(store: store, onOpenMain: { [weak self] in
            self?.popover.performClose(nil)
            self?.reopenMainWindow()
        }, onAskAI: { [weak self, weak store] in
            self?.showChat(userName: store?.userName ?? "", container: container)
        }).modelContainer(container))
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
        if popover.isShown { popover.performClose(nil) }
        else {
            popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        }
    }

    func showChat(userName: String, container: ModelContainer) {
        // Close before assigning keyboard focus to the independent panel.
        let animates = popover.animates
        popover.animates = false
        popover.close()
        popover.animates = animates
        if let chat, chat.isVisible {
            NSRunningApplication.current.activate(options: [.activateAllWindows])
            chat.makeKeyAndOrderFront(nil)
            return
        }
        let screen = status?.button?.window?.screen ?? NSScreen.main ?? NSScreen.screens.first
        let available = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 700)
        let width = min(440, available.width - 32)
        let height = min(600, available.height - 32)
        let window = NSPanel(contentRect: NSRect(x: available.maxX - width - 16, y: available.maxY - height - 12,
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
        let host = NSHostingView(rootView: IntelligenceChatView(userName: userName, showsSidebar: false, onClose: { [weak window] in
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
        popover.close()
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

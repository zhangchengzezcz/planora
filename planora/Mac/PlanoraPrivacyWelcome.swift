#if os(macOS)
import AppKit
import SwiftUI

enum PlanoraPrivacyConsent {
    static let key = "planora.acceptedPrivacyRevision"
    static let revision = 1

    static func permitsUse(acceptedRevision: Int) -> Bool { acceptedRevision >= revision }

    static func localized(_ en: String, _ zh: String, in locale: Locale) -> String {
        locale.language.languageCode?.identifier == "zh" ? zh : en
    }
}

enum PlanoraAgreementDocument: String, CaseIterable, Identifiable {
    case terms, privacy
    var id: Self { self }

    func title(in locale: Locale) -> String {
        switch self {
        case .terms: PlanoraPrivacyConsent.localized("Planora User Agreement", "Planora 用户协议", in: locale)
        case .privacy: PlanoraPrivacyConsent.localized("Planora Privacy Policy", "Planora 隐私政策", in: locale)
        }
    }
}

struct PlanoraPrivacyPresentation: NSViewRepresentable {
    var welcome: PlanoraPrivacyWelcome

    func makeNSView(context: Context) -> WindowProbe { WindowProbe(welcome: welcome) }
    func updateNSView(_ view: WindowProbe, context: Context) { view.update(welcome) }
    static func dismantleNSView(_ view: WindowProbe, coordinator: ()) { view.dismiss(restoreMain: false) }

    final class WindowProbe: NSView {
        private var welcome: PlanoraPrivacyWelcome
        private weak var mainWindow: NSWindow?
        private var presentation: PlanoraWelcomeWindow?
        private var screenObserver: NSObjectProtocol?
        private var dismissed = false

        init(welcome: PlanoraPrivacyWelcome) {
            self.welcome = welcome
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            Task { @MainActor [weak self] in self?.present() }
        }

        private func present() {
            guard !dismissed, presentation == nil, let window, let screen = window.screen ?? NSScreen.main else { return }
            mainWindow = window
            let panel = PlanoraWelcomeWindow(availableFrame: screen.visibleFrame)
            let hosting = NSHostingController(rootView: wrappedWelcome())
            hosting.sizingOptions = []
            panel.contentViewController = hosting
            presentation = panel
            panel.makeKeyAndOrderFront(nil)
            window.orderOut(nil)
            screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                object: NSApp, queue: .main) { [weak panel] _ in
                    MainActor.assumeIsolated {
                        if let panel, let screen = panel.screen ?? NSScreen.main {
                            panel.setFrame(PlanoraWelcomeWindow.preferredFrame(in: screen.visibleFrame), display: true)
                        }
                    }
                }
        }

        func update(_ welcome: PlanoraPrivacyWelcome) {
            self.welcome = welcome
            if let hosting = presentation?.contentViewController as? NSHostingController<PlanoraPrivacyWelcome> {
                hosting.rootView = wrappedWelcome()
            }
        }

        private func wrappedWelcome() -> PlanoraPrivacyWelcome {
            var view = welcome
            let accept = view.onContinue
            view.onContinue = { [weak self] in
                self?.dismiss(restoreMain: true)
                accept()
            }
            return view
        }

        func dismiss(restoreMain: Bool) {
            dismissed = true
            if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
            screenObserver = nil
            presentation?.orderOut(nil)
            presentation?.close()
            presentation = nil
            if restoreMain { mainWindow?.makeKeyAndOrderFront(nil) }
        }
    }
}

final class PlanoraWelcomeWindow: NSWindow {
    init(availableFrame: NSRect) {
        let frame = Self.preferredFrame(in: availableFrame)
        super.init(contentRect: frame, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        collectionBehavior = [.fullScreenNone, .ignoresCycle]
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        titlebarSeparatorStyle = .none
        for type: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(type)?.isHidden = true
        }
        backgroundColor = .windowBackgroundColor
        setFrame(frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    static func preferredFrame(in available: NSRect) -> NSRect {
        let standard = NSSize(width: 1120, height: 760)
        let scale = max(0.25, min(1, (available.width - 72) / standard.width, (available.height - 64) / standard.height))
        let size = NSSize(width: (standard.width * scale).rounded(.down), height: (standard.height * scale).rounded(.down))
        return NSRect(x: (available.midX - size.width / 2).rounded(),
                      y: (available.midY - size.height / 2).rounded(), width: size.width, height: size.height)
    }
}

struct PlanoraPrivacyWelcome: View {
    @Binding var hasAgreed: Bool
    var onContinue: () -> Void
    var onDecline: () -> Void
    var language = PlanoraLocalization.preferredLocale
    @State private var document: PlanoraAgreementDocument?

    private func t(_ en: String, _ zh: String) -> String { PlanoraPrivacyConsent.localized(en, zh, in: language) }

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            ScrollView {
                VStack(alignment: .leading, spacing: min(34, max(24, height * 0.041))) {
                    introduction(headingGap: min(42, max(24, height * 0.052)),
                                 rowGap: min(35, max(18, height * 0.044)))
                    consentControls(spacing: min(28, max(16, height * 0.035)))
                }
                .frame(maxWidth: 650, alignment: .leading)
                .padding(.horizontal, 30)
                .padding(.top, min(110, max(38, height * 0.137)))
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(minWidth: 500, minHeight: 530)
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(item: $document) { PlanoraPrivacyAgreementView(document: $0, language: language) }
    }

    private func introduction(headingGap: CGFloat, rowGap: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: headingGap) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Planora 2.0").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text(t("What's New", "新功能")).font(.headline).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: rowGap) {
                feature("sparkles", t("Planora AI, on this Mac", "端内 Planora AI"),
                    t("Turn notices into draft tasks, plan your week, and ask about your studies.",
                      "从通知提取任务草稿、规划一周安排，或向本地学习助手提问。"))
                feature("flag", t("Automatic task priority", "自动任务优先级"),
                    t("Local rules and AI assess unfinished tasks. Your manual choices are kept.",
                      "本地规则与 AI 检查未完成任务，并保留你明确设置的手动优先级。"))
                feature("arrow.down.circle", t("Resumable downloads", "可续传下载"),
                    t("Model and supported app downloads pick up where they left off.",
                      "模型及支持的 App 更新下载可从已完成的分段继续。"))
            }
        }
    }

    private func consentControls(spacing: CGFloat) -> some View {
        VStack(spacing: spacing) {
            VStack(alignment: .leading, spacing: 10) {
                Text(t("Your learning content stays on this Mac. Planora never uploads it to Planora servers or cloud AI services.",
                       "学习内容保留在此 Mac。Planora 不会将这些内容上传到 Planora 服务器或云端 AI 服务。"))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 18) { documentLinks }
                    VStack(alignment: .leading, spacing: 8) { documentLinks }
                }
                Toggle(t("I agree to the User Agreement and Privacy Policy", "我同意《用户协议》和《隐私政策》"), isOn: $hasAgreed)
                    .toggleStyle(.checkbox)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                guard hasAgreed else { return }
                onContinue()
            } label: {
                Text(t("Continue", "继续")).font(.headline).frame(maxWidth: 290, minHeight: 24)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(!hasAgreed)

            Button(t("Decline and Quit", "拒绝并退出"), role: .cancel, action: onDecline)
                .buttonStyle(.link)
        }
    }

    private var documentLinks: some View {
        ForEach(PlanoraAgreementDocument.allCases) { document in
            Button { self.document = document } label: {
                HStack(spacing: 6) {
                    Text(document.title(in: language))
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).accessibilityHidden(true)
                }
                .font(.callout.weight(.medium))
                .foregroundStyle(Color(nsColor: .linkColor))
            }
            .buttonStyle(.link)
        }
    }

    private func feature(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 25, weight: .medium))
                .foregroundStyle(.tint)
                .frame(width: 36, height: 34, alignment: .top)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct PlanoraPrivacyAgreementView: View {
    @Environment(\.dismiss) private var dismiss
    let document: PlanoraAgreementDocument
    var language = PlanoraLocalization.preferredLocale
    private func t(_ en: String, _ zh: String) -> String { PlanoraPrivacyConsent.localized(en, zh, in: language) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(document.title(in: language))
                        .font(.title.bold()).accessibilityAddTraits(.isHeader)
                    Text(t("Revision 1 · Planora 2.0 for Mac", "第 1 版 · 适用于 Mac 版 Planora 2.0"))
                        .foregroundStyle(.secondary)
                    if document == .privacy {
                        privacySections
                    } else {
                        termsSections
                    }
                }
                .padding(28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Spacer()
                Button(t("Done", "完成")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(18)
        }
        .frame(minWidth: 530, idealWidth: 610, minHeight: 420, idealHeight: 570)
    }

    private var privacySections: some View {
        Group {
            section(t("What stays on your Mac", "保留在 Mac 上的信息"),
                        t("Tasks, notes, courses, attendance, profile information, imported notices, and local settings are stored on this Mac. Planora does not upload this content to Planora servers, cloud AI providers, analytics, or model-training services.",
                          "任务、笔记、课程、出勤、个人资料、导入的通知和本地设置保存在此 Mac。Planora 不会将这些内容上传到 Planora 服务器、云端 AI、分析服务或模型训练服务。"))
                    section(t("How Planora AI uses your data", "Planora AI 如何使用数据"),
                        t("Text extraction from supported images, model inference, and priority assessment run on this Mac. There is no cloud AI fallback. You can use manual priority and remove the model in Settings.",
                          "受支持图片的文字识别、模型推理与优先级判断都在此 Mac 上运行，不会退回到云端 AI。你可在设置中改用手动优先级或删除模型。"))
                    section(t("When Planora uses the network", "什么时候需要联网"),
                        t("Checking for updates, downloading software, or downloading the optional model connects to the public download service. That service receives standard request information such as your IP address, but not your learning content. When you choose to connect ManageBac, its own login and sync run directly with your school's service. You can disconnect it; Planora does not route those requests through Planora servers.",
                          "检查更新、下载 App 或下载可选模型时，会连接公开下载服务。服务可收到 IP 地址等常规网络请求信息，但不会收到学习内容。仅当你选择连接 ManageBac 时，登录与同步才会直接与学校服务通信；你可随时断开连接，Planora 不会中转这些请求。"))
                    section(t("Your choices and copies", "由你决定如何保存和分享"),
                        t("Local reminders use macOS notification settings. You choose where to save or share an exported backup. A cloud folder or sharing service you select follows its own privacy rules. Deleting the local AI model or its downloads does not delete tasks. The consent choice is stored on this Mac.",
                          "本地提醒遵循 macOS 通知设置。导出备份后，由你选择保存或分享位置；你选择的云同步目录或外部服务适用其自身规则。删除本地 AI 模型或下载缓存不会删除任务。同意状态仅保存在此 Mac。"))
        }
    }

    private var termsSections: some View {
        Group {
            section(t("Using Planora", "使用 Planora"),
                    t("Planora helps you organize learning. Use the app and any connected school service in accordance with their applicable rules. Keep a backup of important tasks and check official school notices for deadlines and requirements.",
                      "Planora 用于管理学习事务。使用 App 及连接的学校服务时，请遵守适用规则。重要任务建议保留备份；截止日期和要求以学校正式通知为准。"))
            section(t("Review AI suggestions", "核对 AI 建议"),
                    t("AI can misread a notice or make incomplete suggestions. Review draft tasks, dates, and study plans before applying them. Automatic priority can adjust eligible tasks, and you can switch to manual priority at any time.",
                      "AI 可能误读通知或给出不完整的建议。应用前请核对任务草稿、日期和学习计划。自动模式可以评估符合条件的任务，你可以随时切换到手动优先级。"))
            section(t("Updates and your choice", "更新与选择"),
                    t("Planora offers optional model and software downloads. You can manage them in Settings. Declining the agreement quits the Mac app and menu bar assistant without deleting existing data.",
                      "Planora 提供可选的模型和软件更新下载，可在设置中管理。拒绝协议会退出 Mac 应用及菜单栏助手，不会删除现有数据。"))
        }
    }

    private func section(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(detail).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
}
#endif

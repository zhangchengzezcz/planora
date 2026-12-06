#if os(macOS)
import AppKit
import SwiftUI

enum PlanoraPrivacyConsent {
    static let key = "planora.acceptedPrivacyRevision"
    static let whatsNewVersionKey = "planora.lastSeenWhatsNewVersion"
    static let revision = 2

    static var currentReleaseVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "2.3"
    }

    static func permitsUse(acceptedRevision: Int) -> Bool { acceptedRevision >= revision }

    /// Shows the fixed 1120x760 welcome window on fresh installs (requiring checkbox agreement)
    /// AND whenever an existing user upgrades to a newer Planora version (showing What's New with Agree & Continue).
    static func shouldPresent(acceptedRevision: Int, seenVersion: String, currentVersion: String = currentReleaseVersion) -> Bool {
        if !permitsUse(acceptedRevision: acceptedRevision) { return true }
        return seenVersion != currentVersion
    }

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
        private var hostWindowObservers: [NSObjectProtocol] = []
        private var dismissed = false

        init(welcome: PlanoraPrivacyWelcome) {
            self.welcome = welcome
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, !dismissed else { return }
            suppressHostWindow(window)
            present()
        }

        private func suppressHostWindow(_ window: NSWindow) {
            window.ignoresMouseEvents = true
            window.alphaValue = 0
            window.orderOut(nil)
        }

        private func bringWelcomeToFront() {
            guard !dismissed, let panel = presentation else { return }
            if let mainWindow { suppressHostWindow(mainWindow) }
            NSRunningApplication.current.activate(options: [.activateAllWindows])
            NSApp.activate()
            panel.makeKeyAndOrderFront(nil)
        }

        private func present() {
            guard !dismissed, presentation == nil, let window else { return }
            let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first
            let available = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            mainWindow = window
            let panel = PlanoraWelcomeWindow(availableFrame: available, welcome: wrappedWelcome())
            presentation = panel
            suppressHostWindow(window)
            // If SwiftUI finishes its initial Window scene presentation on the next run-loop turn
            // and tries to order mainWindow front/key, immediately bounce focus back to the welcome panel.
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification] {
                let observer = NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.bringWelcomeToFront() }
                }
                hostWindowObservers.append(observer)
            }
            bringWelcomeToFront()
            DispatchQueue.main.async { [weak self] in
                self?.bringWelcomeToFront()
            }
            screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                object: NSApp, queue: .main) { [weak panel] _ in
                    MainActor.assumeIsolated {
                        if let panel, let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first {
                            panel.fit(to: screen.visibleFrame)
                        }
                    }
                }
        }

        func update(_ welcome: PlanoraPrivacyWelcome) {
            self.welcome = welcome
            presentation?.update(wrappedWelcome())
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
            for observer in hostWindowObservers { NotificationCenter.default.removeObserver(observer) }
            hostWindowObservers.removeAll()
            if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
            screenObserver = nil
            presentation?.orderOut(nil)
            presentation?.close()
            presentation = nil
            if restoreMain, let mainWindow {
                let minSize = NSSize(width: 1180, height: 760)
                if mainWindow.frame.width < 900 || mainWindow.frame.height < 600 {
                    let screenFrame = (mainWindow.screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
                        ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
                    let width = min(minSize.width, screenFrame.width - 40)
                    let height = min(minSize.height, screenFrame.height - 40)
                    let restored = NSRect(x: (screenFrame.midX - width / 2).rounded(),
                                          y: (screenFrame.midY - height / 2).rounded(),
                                          width: width, height: height)
                    mainWindow.setFrame(restored, display: false)
                }
                mainWindow.ignoresMouseEvents = false
                mainWindow.alphaValue = 1
                mainWindow.makeKeyAndOrderFront(nil)
            }
        }
    }
}

final class PlanoraWelcomeWindow: NSWindow {
    private var hosting: NSHostingView<PlanoraPrivacyWelcome>?

    init(availableFrame: NSRect, welcome: PlanoraPrivacyWelcome? = nil) {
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
        if let welcome {
            let view = NSHostingView(rootView: welcome)
            // The SwiftUI fitting size must not become the startup window size.
            view.sizingOptions = []
            view.frame = NSRect(origin: .zero, size: frame.size)
            view.autoresizingMask = [.width, .height]
            contentView = view
            hosting = view
        }
        fit(to: availableFrame)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    func update(_ welcome: PlanoraPrivacyWelcome) { hosting?.rootView = welcome }

    func fit(to availableFrame: NSRect) {
        let frame = Self.preferredFrame(in: availableFrame)
        minSize = frame.size
        maxSize = frame.size
        contentMinSize = .zero
        contentMaxSize = frame.size
        contentMinSize = frame.size
        setFrame(frame, display: isVisible)
    }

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
    var isUpgrade = false
    @State private var document: PlanoraAgreementDocument?
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
        .background {
            let appearance = PlanoraAppearanceStorage.load()
            if appearance.rainyGlass.isActiveToday {
                PlanoraRainyGlassBackdrop(intensity: appearance.rainyGlass.effectiveIntensity)
                    .overlay(.ultraThinMaterial.opacity(0.45))
                    .ignoresSafeArea()
            } else {
                Color(nsColor: .windowBackgroundColor)
            }
        }
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(40))
                    appeared = true
                }
            }
        }
        .sheet(item: $document) { PlanoraPrivacyAgreementView(document: $0, language: language) }
    }

    private func introduction(headingGap: CGFloat, rowGap: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: headingGap) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Planora \(PlanoraPrivacyConsent.currentReleaseVersion)").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text(t("What's New", "新功能")).font(.headline).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: rowGap) {
                feature("cloud.rain", t("Rainy Fog Glass & Accurate Grade Trigger", "雨雾玻璃特别外观与精准低分判定"),
                    t("Activates misty forest/neon rainy glass on synced ≤4 scores (1–2 heavy rain) without mistaking raw quiz points like 3/5 for level 5, with translucent sidebar, Settings bar, and light cards.", "同步到 ≤4 分自动开启当日雨雾玻璃（1–2 分大雨），优先识别总评等级不再被 3/5 小测分误触发；侧栏、设置顶栏、写作过程与浅色卡片同步透出。"))
                    .modifier(WelcomeFeatureTransition(visible: appeared || reduceMotion, delay: 0, reduceMotion: reduceMotion))
                feature("sparkles.rectangle.stack", t("WWDC25 Liquid Glass & Smooth Performance", "WWDC25 液态玻璃与实机性能重塑"),
                    t("Unified GlassEffectContainer pill transitions eliminate segment stutter, paired with background image prewarming, 24fps shader throttling, seamless droplets, and lazy task filtering.", "采用 WWDC25 GlassEffectContainer 消除分段滑动卡顿，配合后台图像预解码、24fps 着色节流、无缝雨滴边缘与异步惰性任务筛选，流畅省电。"))
                    .modifier(WelcomeFeatureTransition(visible: appeared || reduceMotion, delay: 0.045, reduceMotion: reduceMotion))
                feature("macbook.and.iphone", t("Refined Across All Five Platforms", "五大平台体验同步精修"),
                    t("Windows adds seamless 24fps Rainy Glass and Glisse optical glass; Android phones adopt iPhone-style grouped Settings, floating glass tab bar, and dedicated APK updates.", "Windows 同步 24fps 无缝雨雾与 Glisse 高通透玻璃；Android 手机重构为 iPhone 风格设置、悬浮液态玻璃底栏及专属 APK 更新通道。"))
                    .modifier(WelcomeFeatureTransition(visible: appeared || reduceMotion, delay: 0.09, reduceMotion: reduceMotion))
            }
        }
    }

    private func consentControls(spacing: CGFloat) -> some View {
        VStack(spacing: spacing) {
            VStack(alignment: .leading, spacing: 10) {
                Text(t("Learning content is stored on this Mac. On-device AI does not send it to the cloud. If you choose an external model, Planora sends the request directly to that provider.",
                       "学习内容保存在此 Mac。端侧 AI 不会将内容发送到云端。只有选择外部模型时，Planora 才会把相应请求直接发给该服务商。"))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 18) { documentLinks }
                    VStack(alignment: .leading, spacing: 8) { documentLinks }
                }
                if isUpgrade {
                    Text(t("Choosing Agree and Continue confirms that you accept both documents.", "点击「同意并继续」即表示你接受上述两份文件。"))
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Toggle(t("I agree to the User Agreement and Privacy Policy", "我同意《用户协议》和《隐私政策》"), isOn: $hasAgreed)
                        .toggleStyle(.checkbox)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                guard isUpgrade || hasAgreed else { return }
                onContinue()
            } label: {
                Text(isUpgrade ? t("Agree and Continue", "同意并继续") : t("Continue", "继续"))
                    .font(.headline).frame(maxWidth: 290, minHeight: 24)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(!isUpgrade && !hasAgreed)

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

    private struct WelcomeFeatureTransition: ViewModifier {
        let visible: Bool
        let delay: Double
        let reduceMotion: Bool

        func body(content: Content) -> some View {
            content.opacity(visible ? 1 : 0).offset(y: visible ? 0 : 8)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.22).delay(delay), value: visible)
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
                    Text(t("Planora for Mac", "适用于 Mac 版 Planora"))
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
                        t("Tasks, notes, courses, attendance, profile information, notices, and settings are stored on this Mac. Planora does not upload this content to Planora servers, analytics, or model-training services. Optional external connections are described below.",
                          "任务、笔记、课程、出勤、个人资料、通知和设置保存在此 Mac。Planora 不会将这些内容上传到 Planora 服务器、分析或模型训练服务。可选的外部连接见下文。"))
                    section(t("How Planora AI uses your data", "Planora AI 如何使用数据"),
                        t("Planora Mini, Apple On-Device Foundation Models, OCR, and automatic priority scans run on this Mac. If you select an external model, Planora sends the active request directly to that provider. It can include recent chat turns, relevant task context, or text you submitted for processing. API keys are stored in macOS Keychain and used to authenticate requests to the chosen provider.",
                          "Planora Mini、Apple 端侧模型、图片文字识别和自动优先级判断均在此 Mac 上运行。选择外部模型时，Planora 会将当前请求直接发给该服务商，其中可能含有近期对话、相关任务上下文或你主动提交的文字。API 密钥保存在 macOS 钥匙串中，用于向所选服务商验证请求。"))
                    section(t("Conversation history", "聊天记录"),
                        t("Study Assistant conversations are saved on this Mac. When a conversation gets long, Planora sends recent turns and short excerpts from earlier messages to the on-device model. This does not replace the saved transcript. You can delete individual conversations from the history menu.",
                          "学习助手的聊天记录保存在此 Mac。对话较长时，Planora 仅将近期对话和较早消息的部分摘录交给设备内模型，不会改写已保存的记录。你可以在聊天记录菜单中逐条删除对话。"))
                    section(t("When Planora uses the network", "什么时候需要联网"),
                        t("Checking for updates, downloading software, or downloading the optional model connects to the public download service. That service receives standard request information such as your IP address, but not your learning content. When you choose to enable Web Search or click AI Find Resources, Planora sends only sanitized search keywords (or task subject and title) to public reference APIs (or your optional Tavily/Brave API key) without uploading saved notes or personal details. When you choose to connect ManageBac, its own login and sync run directly with your school's service. You can disconnect it; Planora does not route those requests through Planora servers.",
                          "检查更新、下载 App 或下载可选模型时，会连接公开下载服务；服务仅收到 IP 地址等常规网络请求信息，不会收到学习内容。仅当你主动开启「联网搜索」或点击「AI 查找资料」时，Planora 才会把脱敏后的检索关键词（或任务科目与标题）发往公开资料接口（或你自行填写的 Tavily / Brave 密钥），不会上传任务笔记或个人资料。仅当你选择连接 ManageBac 时，登录与同步才会直接与学校服务通信；你可随时断开连接，Planora 不会中转这些请求。"))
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

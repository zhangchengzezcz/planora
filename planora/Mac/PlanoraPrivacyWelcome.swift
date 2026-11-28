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

struct PlanoraPrivacyFullscreen: NSViewRepresentable {
    var onEnter: (NSWindow) -> Void

    func makeNSView(context: Context) -> WindowProbe {
        let view = WindowProbe()
        view.onEnter = onEnter
        return view
    }

    func updateNSView(_ view: WindowProbe, context: Context) {
        view.onEnter = onEnter
    }

    static func dismantleNSView(_ view: WindowProbe, coordinator: ()) { view.restoreWindow() }

    final class WindowProbe: NSView {
        var onEnter: ((NSWindow) -> Void)?
        private var observers: [NSObjectProtocol] = []
        private var requested = false
        private weak var welcomeWindow: NSWindow?
        private var windowState: (movable: Bool, resizable: Bool, title: NSWindow.TitleVisibility, transparent: Bool)?
        private let controlTypes: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        private var buttonStates: [(NSButton, Bool, Bool)] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            guard welcomeWindow !== window else { return }
            restoreWindow()
            welcomeWindow = window
            windowState = (window.isMovable, window.styleMask.contains(.resizable), window.titleVisibility, window.titlebarAppearsTransparent)
            window.isMovable = false
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            for kind in controlTypes {
                if let button = window.standardWindowButton(kind) {
                    buttonStates.append((button, button.isHidden, button.isEnabled))
                    button.isHidden = true
                    button.isEnabled = false
                }
            }
            observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification,
                object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.requestFullscreen() }
                })
            observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didExitFullScreenNotification,
                object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.welcomeWindow?.styleMask.remove(.resizable)
                    }
                })
            Task { @MainActor [weak self] in self?.requestFullscreen() }
        }

        private func requestFullscreen() {
            guard !requested, let window = welcomeWindow, window.isKeyWindow else { return }
            requested = true
            guard !window.styleMask.contains(.fullScreen) else { return }
            onEnter?(window)
            window.toggleFullScreen(nil)
        }

        func restoreWindow() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers.removeAll()
            if let window = welcomeWindow, let state = windowState {
                window.isMovable = state.movable
                window.titleVisibility = state.title
                window.titlebarAppearsTransparent = state.transparent
                if state.resizable && !window.styleMask.contains(.resizable) {
                    window.styleMask.insert(.resizable)
                }
            }
            for (button, hidden, enabled) in buttonStates {
                button.isHidden = hidden
                button.isEnabled = enabled
            }
            buttonStates.removeAll()
            welcomeWindow = nil
            windowState = nil
            requested = false
        }

        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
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
            let room = min(260, max(0, height - 590))
            ScrollView {
                VStack(alignment: .leading, spacing: min(42, max(28, height * 0.046))) {
                    introduction(room: room)
                    consentControls(spacing: 17 + room * 0.085)
                }
                .frame(maxWidth: 650, alignment: .leading)
                .padding(.horizontal, 30)
                .padding(.top, min(128, max(34, height * 0.137)))
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(minWidth: 500, minHeight: 530)
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(item: $document) { PlanoraPrivacyAgreementView(document: $0, language: language) }
    }

    private func introduction(room: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 26 + room * 0.13) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Planora 2.0").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text(t("What's New", "新功能")).font(.headline).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 22 + room * 0.17) {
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

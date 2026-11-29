#if os(macOS)
import AppKit
import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct IntelligenceChatView: View {
    private struct ExtractedAttachment: Equatable {
        let name: String
        let text: String
        let isOCR: Bool
    }

    private enum ImportKind {
        case image, document
        var contentTypes: [UTType] {
            switch self {
            case .image: [.png, .jpeg, .heic, .tiff]
            case .document: [.pdf, .plainText]
            }
        }
    }

    var userName: String
    var workspaceDrawerToggle: (() -> Void)?
    var isDrawerExpanded = false
    var onSwitchToPlanning: (() -> Void)?
    var onClose: (() -> Void)?
    @Query private var tasks: [PlanoraTask]
    @State private var session: AIChatSession
    @State private var manager = LocalAIModelManager.shared
    @State private var backendStore = AIBackendStore.shared
    @State private var draft = ""
    @State private var showsHistory = false
    @State private var renamingThread: AIChatThread?
    @State private var renameDraft = ""
    @State private var showsModels = false
    @State private var showsContextModePopover = false
    @AppStorage(AIChatContextMode.storageKey) private var contextModeRaw = AIChatContextMode.automatic.rawValue
    @AppStorage(AIWebSearchSettings.enabledKey) private var webSearchEnabled = false
    @State private var importKind: ImportKind?
    @State private var isExtractingAttachment = false
    @State private var attachment: ExtractedAttachment?
    @State private var attachmentError: String?
    @State private var copiedAttachmentText = false
    @State private var composerWidth: CGFloat = 640
    @State private var showsTelemetryPopover = false
    #if arch(arm64)
    @State private var liveTelemetry = MLXLiveTelemetry.shared
    #endif
    @State private var isEditorFocused = false
    @State private var editorFocusToken = 0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private let t = IntelligenceSettingsView.title
    private var messages: [AIChatMessage] { session.current?.messages ?? [] }
    private var replying: Bool { session.replyingTo != nil && session.replyingTo == session.currentID }
    private var activeModel: InstalledAIModel? { manager.modelForRequest(needsEnhancedUnderstanding: true) }
    private var allIncompleteTasks: [AIPlanningTask] {
        AIPlanningSnapshot.tasks(tasks)
            .sorted { ($0.deadline ?? $0.plannedDate ?? .distantFuture) < ($1.deadline ?? $1.plannedDate ?? .distantFuture) }
    }
    private var researchCandidateTasks: [AIPlanningTask] {
        Array(allIncompleteTasks.prefix(8))
    }
    private var incompleteTaskCount: Int { allIncompleteTasks.count }

    init(
        userName: String = "",
        session: AIChatSession = .shared,
        workspaceDrawerToggle: (() -> Void)? = nil,
        isDrawerExpanded: Bool = false,
        onSwitchToPlanning: (() -> Void)? = nil,
        onClose: (() -> Void)? = nil
    ) {
        self.userName = userName
        self.workspaceDrawerToggle = workspaceDrawerToggle
        self.isDrawerExpanded = isDrawerExpanded
        self.onSwitchToPlanning = onSwitchToPlanning
        self.onClose = onClose
        _session = State(initialValue: session)
    }

    var body: some View {
        chatMainPane
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .task {
            await session.load()
            if manager.installedModels.isEmpty { await manager.refreshModels() }
            if onClose != nil { editorFocusToken += 1 }
        }
        .sheet(isPresented: $showsModels) { IntelligenceModelSheet() }
        .fileImporter(
            isPresented: Binding(get: { importKind != nil }, set: { if !$0 { importKind = nil } }),
            allowedContentTypes: importKind?.contentTypes ?? [.image, .pdf, .plainText]
        ) { result in
            let kind = importKind
            importKind = nil
            handleImportedFile(result, isOCR: kind == .image)
        }
        .alert(
            t("Rename Conversation", "重命名对话"),
            isPresented: Binding(get: { renamingThread != nil }, set: { if !$0 { renamingThread = nil } }),
            presenting: renamingThread
        ) { thread in
            TextField(t("Title", "对话名称"), text: $renameDraft)
            Button(t("Save", "保存")) {
                session.rename(thread.id, title: renameDraft)
                renamingThread = nil
            }
            Button(String(localized: "Cancel"), role: .cancel) { renamingThread = nil }
        }
    }

    // MARK: - Main Chat Canvas

    private var chatMainPane: some View {
        VStack(spacing: 0) {
            chatHeader
            Divider().opacity(0.45)

            Group {
                if messages.isEmpty && !replying {
                    VStack(spacing: 16) {
                        Image(systemName: "sparkles").font(.system(size: 34, weight: .medium))
                            .foregroundStyle(.tint).accessibilityHidden(true)
                        Text(userName.isEmpty ? t("Ask Planora", "问问 Planora") : t("Hi, \(userName)", "\(userName)，你好"))
                            .font(.title2.weight(.semibold)).multilineTextAlignment(.center)
                        if !researchCandidateTasks.isEmpty {
                            VStack(spacing: 8) {
                                Text(t("Research study materials for your tasks", "按任务联网查找参考资料"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 8) {
                                    ForEach(researchCandidateTasks.prefix(3)) { item in
                                        Button {
                                            session.researchTask(.init(title: item.title, subject: item.subject, type: item.type))
                                        } label: {
                                            HStack(spacing: 5) {
                                                Image(systemName: "globe")
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(Color.accentColor)
                                                Text(item.title)
                                                    .font(.system(size: 12, weight: .medium))
                                                    .lineLimit(1)
                                            }
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 6)
                                            .background(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045),
                                                        in: Capsule())
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(!session.ready || replying)
                                        .help(t("Search public study resources for this task", "为该任务检索公开学习资料（不发送私密备注）"))
                                    }
                                }
                                .frame(maxWidth: 660)
                            }
                            .padding(.top, 4)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { scroll in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 18) {
                                ForEach(messages) { message in bubble(message) }
                                if replying {
                                    if session.partial.isEmpty {
                                        HStack(spacing: 8) {
                                            ProgressView().controlSize(.small)
                                            Text(session.searchingWeb
                                                 ? t("Searching public study sources…", "正在联网检索公开资料…")
                                                 : t("Preparing reply…", "正在准备回复…"))
                                                .foregroundStyle(.secondary)
                                        }
                                    } else {
                                        bubble(.init(role: .assistant, text: session.partial))
                                    }
                                }
                                Color.clear.frame(height: 1).id("chat-bottom")
                            }
                            .frame(maxWidth: 720).padding(20).frame(maxWidth: .infinity)
                        }
                        .defaultScrollAnchor(.bottom, for: .initialOffset)
                        .onChange(of: messages.count) { scroll.scrollTo("chat-bottom", anchor: .bottom) }
                        .onChange(of: session.partial) { if replying { scroll.scrollTo("chat-bottom", anchor: .bottom) } }
                        .onChange(of: session.currentID) { scroll.scrollTo("chat-bottom", anchor: .bottom) }
                    }
                }
            }

            if let notice = session.webSearchNotice {
                IntelligenceFeedback(message: notice, isError: false)
                    .padding(.horizontal, 16).padding(.bottom, 4)
            }

            if let error = session.error ?? session.storageError {
                HStack {
                    IntelligenceFeedback(message: error, isError: true)
                    Button(t("Local Model…", "本地模型…")) { showsModels = true }
                }.padding(.horizontal, 16).padding(.bottom, 4)
            }
            if let attachmentError {
                IntelligenceFeedback(message: attachmentError, isError: true)
                    .padding(.horizontal, 16).padding(.bottom, 4)
            }
            if combinedPayload.utf8.count > 4_000 {
                Text(t("Shorten this message before sending.", "请缩短消息或附件文字后再发送。"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            composer
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { composerWidth = $0 }
                .frame(maxWidth: 740)
                .padding(.horizontal, 16).padding(.bottom, 14).padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var chatHeader: some View {
        HStack(spacing: 10) {
            if let workspaceDrawerToggle {
                Button(action: workspaceDrawerToggle) {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isDrawerExpanded ? t("Hide AI Sidebar", "隐藏 AI 侧栏") : t("Show AI Sidebar", "显示 AI 侧栏"))
                .accessibilityLabel(isDrawerExpanded ? t("Hide AI Sidebar", "隐藏 AI 侧栏") : t("Show AI Sidebar", "显示 AI 侧栏"))
            } else {
                Button { showsHistory.toggle() } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Capsule().frame(width: 17, height: 2)
                        Capsule().frame(width: 11, height: 2)
                    }.frame(width: 30, height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(t("Conversations", "聊天记录"))
                .accessibilityLabel(t("Conversations", "聊天记录"))
                .popover(isPresented: $showsHistory, arrowEdge: .bottom) { history }
            }

            Text(session.current?.title ?? (workspaceDrawerToggle != nil ? t("New Chat", "新聊天") : t("Study Assistant", "学习助手")))
                .font(.headline)
                .lineLimit(1)
            Spacer()

            if workspaceDrawerToggle != nil, !isDrawerExpanded, let onSwitchToPlanning {
                Button(action: onSwitchToPlanning) {
                    Label(t("Smart Schedule", "智能规划"), systemImage: "calendar.badge.clock")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if let current = session.current {
                Menu {
                    Button(t("Rename…", "重命名…"), systemImage: "pencil") {
                        renameDraft = current.title ?? ""
                        renamingThread = current
                    }
                    Button(t("New Chat", "新聊天"), systemImage: "square.and.pencil") {
                        session.select(nil)
                        editorFocusToken += 1
                    }
                    Divider()
                    Button(t("Delete Conversation", "删除当前对话"), systemImage: "trash", role: .destructive) {
                        session.delete(current.id)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(t("Conversation Actions", "对话操作"))
                .accessibilityLabel(t("Conversation Actions", "对话操作"))
            }

            if let onClose {
                ProfileAvatarView(name: userName, size: 24).accessibilityHidden(true)
                Button(action: onClose) { Image(systemName: "xmark").frame(width: 26, height: 30) }
                    .buttonStyle(.plain).help(t("Close", "关闭"))
                    .accessibilityLabel(t("Close", "关闭"))
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }

    // MARK: - Composer (with Vision OCR / File Text Extraction `+` Button)

    private var modelTitleParts: (name: String, tag: String) {
        let info = backendStore.activeTitleParts(installedLocal: activeModel)
        return (info.name, info.tag)
    }

    private var activeBackendReady: Bool {
        backendStore.activeTitleParts(installedLocal: activeModel).isReady
    }

    private var composer: some View {
        let isDark = colorScheme == .dark
        let cardFill = isDark ? Color(nsColor: .controlBackgroundColor) : Color(nsColor: .textBackgroundColor)
        let outerRingFill = Color.primary.opacity(isDark ? 0.05 : 0.025)
        let outerRingStroke = Color.primary.opacity(isDark ? 0.14 : 0.085)
        let innerStroke = Color.primary.opacity(isEditorFocused ? (isDark ? 0.28 : 0.20) : (isDark ? 0.15 : 0.10))
        let shadowColor = Color.black.opacity(isDark ? 0.24 : 0.05)

        return VStack(alignment: .leading, spacing: 8) {
            if isExtractingAttachment {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(t("Recognizing text locally (Apple Vision OCR)…", "正在本机识别文字（Apple Vision OCR）…"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
            } else if let attachment {
                attachmentBanner(attachment)
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
            }
            composerInputField
            composerBottomBar
        }
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(cardFill))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(innerStroke, lineWidth: 1)
                .allowsHitTesting(false)
        )
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(reduceTransparency ? Color(nsColor: .windowBackgroundColor) : outerRingFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(outerRingStroke, lineWidth: 1)
                .allowsHitTesting(false)
        )
        .shadow(color: shadowColor, radius: 10, x: 0, y: 3)
    }

    private func attachmentBanner(_ item: ExtractedAttachment) -> some View {
        let isDark = colorScheme == .dark
        return HStack(spacing: 8) {
            Image(systemName: item.isOCR ? "text.viewfinder" : "doc.text")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    Text(t("OCR · \(item.text.count) chars", "已提取 \(item.text.count) 字（纯文字）"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Text(item.text.replacingOccurrences(of: "\n", with: " "))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.text, forType: .string)
                copiedAttachmentText = true
                Task {
                    try? await Task.sleep(for: .seconds(1.8))
                    copiedAttachmentText = false
                }
            } label: {
                Label(copiedAttachmentText ? t("Copied", "已复制") : t("Copy Text", "复制文字"),
                      systemImage: copiedAttachmentText ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)

            Button {
                attachment = nil
                attachmentError = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(t("Remove Attachment", "移除提取文字"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(isDark ? 0.07 : 0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var composerInputField: some View {
        MacIMEAwareChatEditor(
            text: $draft,
            placeholder: t("Ask anything about your tasks or study…", "问问 Planora，了解任务或学习问题…"),
            isFocused: $isEditorFocused,
            focusToken: editorFocusToken,
            canSendText: { liveText in canSendPayload(for: liveText) },
            onSendText: { liveText in send(overrideDraft: liveText) }
        )
        .padding(.horizontal, 14)
        .padding(.top, attachment == nil && !isExtractingAttachment ? 12 : 4)
        .padding(.bottom, 6)
    }

    private var composerBottomBar: some View {
        HStack(spacing: 8) {
            attachOCRButton
            webSearchToggleButton
            modelPickerButton
            Spacer(minLength: 4)
            if composerWidth >= 560 {
                telemetryPill
                Spacer(minLength: 4)
            }
            if composerWidth >= 420 {
                onDevicePrivacyBadge
            }
            sendStopButton
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }

    private var webSearchToggleButton: some View {
        let isDark = colorScheme == .dark
        return Button {
            webSearchEnabled.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "globe")
                    .font(.system(size: 12.5, weight: .medium))
                if composerWidth >= 360 {
                    Text(t("Web", "联网"))
                        .font(.system(size: 12, weight: .medium))
                }
            }
            .foregroundStyle(webSearchEnabled ? Color.accentColor : Color.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                Capsule().fill(webSearchEnabled ? Color.accentColor.opacity(isDark ? 0.22 : 0.13) : Color.clear)
            )
            .overlay {
                Capsule()
                    .strokeBorder(webSearchEnabled ? Color.accentColor.opacity(0.35) : Color.primary.opacity(isDark ? 0.14 : 0.09), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .buttonStyle(.plain)
        .help(webSearchEnabled
              ? t("Web search enabled: sends sanitized keywords to public reference sources (or use /web).",
                  "已开启联网搜索：仅发送脱敏查询词检索公开资料（也可输入 /web 单次触发）。")
              : t("Enable web search (off by default). Sends only sanitized keywords via your configured proxy.",
                  "开启联网搜索（默认关闭）：仅发送脱敏查询词，自动适配系统与 Clash/Stash 代理。"))
        .accessibilityLabel(t("Web Search", "联网搜索"))
        .accessibilityValue(webSearchEnabled ? t("On", "已开启") : t("Off", "已关闭"))
    }

    private var attachOCRButton: some View {
        Menu {
            Button(t("OCR Text from Image…", "识别图片文字（OCR）…"), systemImage: "text.viewfinder") {
                importKind = .image
            }
            Button(t("OCR Image from Clipboard", "识别剪贴板图片文字（OCR）"), systemImage: "doc.on.clipboard") {
                extractClipboardImage()
            }
            Divider()
            Button(t("Extract Text from PDF / File…", "提取 PDF / 文本文件文字…"), systemImage: "doc.text") {
                importKind = .document
            }
            if !researchCandidateTasks.isEmpty {
                Divider()
                Menu(t("Research a Task", "根据任务查找资料"), systemImage: "globe") {
                    ForEach(researchCandidateTasks.prefix(8)) { item in
                        Button(item.subject.isEmpty ? item.title : "\(item.subject) · \(item.title)") {
                            session.researchTask(.init(title: item.title, subject: item.subject, type: item.type))
                        }
                    }
                }
            }
            if workspaceDrawerToggle == nil {
                Divider()
                Button(t("New Conversation", "新建对话"), systemImage: "square.and.pencil") {
                    session.select(nil)
                    attachment = nil
                    editorFocusToken += 1
                }
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(isExtractingAttachment)
        .help(t("OCR Image or Extract File Text (text-only model)", "识别图片 OCR 或提取 PDF/文本文字（仅传文字给模型）"))
        .accessibilityLabel(t("OCR Image or Extract File Text", "识别图片 OCR 或提取文件文字"))
    }

    private var modelPickerButton: some View {
        let parts = modelTitleParts
        return Menu {
            Button {
                backendStore.select(.localMLX)
            } label: {
                Label(
                    activeModel?.manifest.displayName ?? t("Planora Mini (Local MLX)", "Planora Mini（本机 MLX）"),
                    systemImage: backendStore.activeBackend == .localMLX ? "checkmark" : "cpu"
                )
            }
            Divider()
            Button {
                backendStore.refreshAppleAvailability()
                backendStore.select(.appleSiriLocal)
            } label: {
                Label(
                    t("Apple On-Device Model (Siri AI)", "Apple 本地模型（Siri AI）"),
                    systemImage: backendStore.activeBackend == .appleSiriLocal ? "checkmark" : "apple.intelligence"
                )
            }
            Button {
                backendStore.refreshAppleAvailability()
                backendStore.select(.appleChinaMainland)
            } label: {
                Label(
                    t("China AI (Qwen Direct)", "中国大陆 AI（通义千问直连）"),
                    systemImage: backendStore.activeBackend == .appleChinaMainland ? "checkmark" : "sparkles"
                )
            }
            if !backendStore.profiles.isEmpty {
                Divider()
                ForEach(backendStore.profiles) { profile in
                    Button {
                        backendStore.select(.externalAPI(profile.id))
                    } label: {
                        Label(
                            "\(profile.name) · \(profile.modelName)",
                            systemImage: backendStore.activeBackend == .externalAPI(profile.id) ? "checkmark" : "cloud"
                        )
                    }
                }
            }
            Divider()
            Button(t("Import & Manage Models…", "导入与管理模型…"), systemImage: "slider.horizontal.3") {
                showsModels = true
            }
        } label: {
            HStack(spacing: 5) {
                Text(parts.name)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if composerWidth >= 360 {
                    Text(parts.tag)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(t("Switch AI Model or Import API", "切换 AI 模型或导入外部 API"))
    }

    private var contextMode: AIChatContextMode {
        AIChatContextMode(rawValue: contextModeRaw) ?? .automatic
    }

    private func contextModeTitle(_ mode: AIChatContextMode) -> String {
        switch mode {
        case .pureChat: t("Pure Chat", "纯净对话")
        case .automatic: t("Smart Context", "智能按需")
        case .alwaysTasks: t("Always Tasks", "始终带任务")
        }
    }

    private func contextModeSubtitle(_ mode: AIChatContextMode) -> String {
        switch mode {
        case .pureChat: t("Chat only without task JSON. Use /tasks to include on demand.", "不附带任务清单，减少干扰；输入 /tasks 可临时携带。")
        case .automatic: t("Automatically attaches saved tasks when you ask about tasks or subjects.", "提问涉及任务、作业、截止时间或科目时自动附带。")
        case .alwaysTasks: t("Always includes upcoming tasks and notes on every message.", "每轮对话都附带近期任务与说明，适合连续规划。")
        }
    }

    private func contextModeIcon(_ mode: AIChatContextMode) -> String {
        switch mode {
        case .pureChat: "lock"
        case .automatic: "shield"
        case .alwaysTasks: "checkmark.shield"
        }
    }

    private var onDevicePrivacyBadge: some View {
        Button {
            showsContextModePopover.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: contextModeIcon(contextMode))
                    .font(.system(size: 12))
                Text(contextModeTitle(contextMode))
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .opacity(0.75)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .help(t("Task Context & On-Device Mode", "本机对话上下文模式"))
        .popover(isPresented: $showsContextModePopover, arrowEdge: .top) {
            contextModePopover
        }
    }

    private var contextModePopover: some View {
        let isDark = colorScheme == .dark
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(t("This Conversation", "当前对话"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Image(systemName: "info.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .help(t("All processing stays on this Mac. Choose when saved tasks JSON is shared with the local model.",
                            "所有推理仅在此 Mac 本机运行。可自主决定何时向本地模型附带任务 JSON。"))
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 4)

            ForEach(AIChatContextMode.allCases) { mode in
                let selected = contextMode == mode
                Button {
                    contextModeRaw = mode.rawValue
                    showsContextModePopover = false
                } label: {
                    HStack(alignment: .center, spacing: 11) {
                        Image(systemName: contextModeIcon(mode))
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(selected ? .primary : .secondary)
                            .frame(width: 22, alignment: .center)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(contextModeTitle(mode))
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(.primary)
                                if mode == .automatic {
                                    Text(t("Default", "默认"))
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.primary.opacity(isDark ? 0.12 : 0.07), in: Capsule())
                                }
                            }
                            Text(contextModeSubtitle(mode))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 6)
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.primary)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(selected ? Color.primary.opacity(isDark ? 0.10 : 0.055) : .clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .frame(width: 310)
    }

    private var sendStopButton: some View {
        let isDark = colorScheme == .dark
        let stopFill = Color.primary.opacity(isDark ? 0.14 : 0.08)
        let idleFill = Color.primary.opacity(isDark ? 0.12 : 0.07)
        let redSquare = Color(red: 0.90, green: 0.27, blue: 0.25)

        return Button {
            if replying { session.stop() } else { send() }
        } label: {
            ZStack {
                if replying {
                    Circle().fill(stopFill)
                    RoundedRectangle(cornerRadius: 3).fill(redSquare).frame(width: 11, height: 11)
                } else {
                    Circle().fill(canSend ? Color.accentColor : idleFill)
                    Image(systemName: "arrow.up")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(canSend ? Color.white : Color.secondary)
                }
            }
            .frame(width: 32, height: 32)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!replying && !canSend)
        .accessibilityLabel(replying ? t("Stop", "停止") : t("Send", "发送"))
    }

    private var displayedContextTokens: Int {
        #if arch(arm64)
        if liveTelemetry.contextTokens > 0 && (replying || !messages.isEmpty) {
            return liveTelemetry.contextTokens
        }
        #endif
        // Honest token estimate for loaded historical conversations (~2.2 bytes per token across ZH/EN).
        let bytes = messages.reduce(0) { $0 + $1.text.utf8.count } + draft.utf8.count
        return bytes == 0 ? 0 : max(1, Int(Double(bytes) / 2.2))
    }

    private var displayedContextRatio: Double {
        min(1.0, max(0.0, Double(displayedContextTokens) / 4_096.0))
    }

    private var displayedSpeed: Double? {
        #if arch(arm64)
        return liveTelemetry.tokensPerSecond
        #else
        return nil
        #endif
    }

    private var telemetryPill: some View {
        let isDark = colorScheme == .dark
        let ready = activeBackendReady
        let ratio = displayedContextRatio
        let ringColor: Color = ratio > 0.85 ? .red : (ratio > 0.65 ? .orange : .accentColor)
        let speed = displayedSpeed

        return Button {
            showsTelemetryPopover.toggle()
        } label: {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(ready ? Color.indigo.opacity(0.75) : Color.orange)
                        .frame(width: 6, height: 6)
                    Text(t("Open Tasks", "未完成任务"))
                        .foregroundStyle(.secondary)
                    Text("\(incompleteTaskCount)")
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.green.opacity(isDark ? 0.9 : 0.78))
                        .monospacedDigit()
                }

                Rectangle()
                    .fill(Color.primary.opacity(0.14))
                    .frame(width: 1, height: 12)

                HStack(spacing: 5) {
                    if replying && speed == nil {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        ZStack {
                            Circle()
                                .stroke(Color.primary.opacity(0.16), lineWidth: 1.8)
                            Circle()
                                .trim(from: 0, to: max(ratio, ratio > 0 ? 0.04 : 0))
                                .stroke(ringColor, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .animation(.easeOut(duration: 0.25), value: ratio)
                        }
                        .frame(width: 12, height: 12)
                    }
                    if let speed {
                        Text(String(format: "%.1f tok/s", speed))
                            .fontWeight(.semibold)
                            .foregroundStyle(Color.accentColor)
                            .monospacedDigit()
                    } else {
                        Text(replying ? t("Generating…", "生成中…") : "\(Int((ratio * 100).rounded()))%")
                            .fontWeight(.medium)
                            .foregroundStyle(replying ? Color.accentColor : Color.secondary)
                            .monospacedDigit()
                    }
                }
            }
            .font(.system(size: 11.5))
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(Color.primary.opacity(isDark ? 0.05 : 0.025), in: Capsule())
            .overlay {
                Capsule()
                    .strokeBorder(Color.primary.opacity(isDark ? 0.14 : 0.09), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .buttonStyle(.plain)
        .help(t("Live MLX Context & Speed Details", "查看本机 MLX 上下文占用与实时速度"))
        .popover(isPresented: $showsTelemetryPopover, arrowEdge: .top) {
            telemetryPopover
        }
    }

    private var telemetryPopover: some View {
        let ratio = displayedContextRatio
        return VStack(alignment: .leading, spacing: 10) {
            Text(t("On-Device Inference Telemetry", "本机推理实时状态"))
                .font(.headline)
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent(t("Context Window", "上下文占用")) {
                    Text("\(displayedContextTokens) / 4,096 tok (\(Int((ratio * 100).rounded()))%)")
                        .monospacedDigit()
                }
                ProgressView(value: ratio, total: 1.0)
                if let speed = displayedSpeed {
                    LabeledContent(t("Generation Speed", "实时生成速度")) {
                        Text(String(format: "%.1f tok/s", speed))
                            .monospacedDigit()
                            .foregroundStyle(Color.accentColor)
                    }
                }
                #if arch(arm64)
                if let ttft = liveTelemetry.firstTokenSeconds {
                    LabeledContent(t("First Token Latency", "首字响应延迟")) {
                        Text(String(format: "%.2f s", ttft)).monospacedDigit()
                    }
                }
                if liveTelemetry.outputTokens > 0 {
                    LabeledContent(t("Last Reply Tokens", "本轮输出")) {
                        Text("\(liveTelemetry.outputTokens) tokens").monospacedDigit()
                    }
                }
                if liveTelemetry.peakMemoryBytes > 0 {
                    LabeledContent(t("Peak MLX Memory", "MLX 峰值内存")) {
                        Text(ByteCountFormatter.string(fromByteCount: Int64(liveTelemetry.peakMemoryBytes), countStyle: .memory))
                            .monospacedDigit()
                    }
                }
                #endif
                LabeledContent(t("Open Tasks", "全部未完成任务")) {
                    Text("\(incompleteTaskCount) · \(contextModeTitle(contextMode))")
                        .foregroundStyle(.secondary)
                }
                if !allIncompleteTasks.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(allIncompleteTasks.prefix(6)) { item in
                            HStack(spacing: 6) {
                                Text(item.title)
                                    .font(.caption)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                if let due = item.deadline ?? item.plannedDate {
                                    Text(due.formatted(.dateTime.month(.abbreviated).day()))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                }
            }
            .font(.callout)
        }
        .padding(14)
        .frame(width: 296)
    }

    // MARK: - OCR / File Handling & Messaging

    private func handleImportedFile(_ result: Result<URL, any Error>, isOCR: Bool) {
        do {
            let url = try result.get()
            attachmentError = nil
            isExtractingAttachment = true
            Task {
                defer { isExtractingAttachment = false }
                do {
                    let extracted = try await AIInputImporter.read(url)
                    let bounded = AIChatContext.prefix(extracted.trimmingCharacters(in: .whitespacesAndNewlines), bytes: 3_000)
                    attachment = ExtractedAttachment(name: url.lastPathComponent, text: bounded, isOCR: isOCR)
                    editorFocusToken += 1
                } catch {
                    attachmentError = t("Could not recognize text from \(url.lastPathComponent). Try a clearer image or shorter file.",
                                        "未能从 \(url.lastPathComponent) 提取文字，请尝试更清晰的图片或更短的文档。")
                }
            }
        } catch {
            if (error as NSError).code != NSUserCancelledError {
                attachmentError = error.localizedDescription
            }
        }
    }

    private func extractClipboardImage() {
        let pasteboard = NSPasteboard.general
        let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff)
        guard let data else {
            attachmentError = t("No image found on the clipboard.", "剪贴板中没有检测到图片。")
            return
        }
        attachmentError = nil
        isExtractingAttachment = true
        Task {
            defer { isExtractingAttachment = false }
            do {
                let extracted = try await AIInputImporter.readImage(data)
                let bounded = AIChatContext.prefix(extracted.trimmingCharacters(in: .whitespacesAndNewlines), bytes: 3_000)
                attachment = ExtractedAttachment(name: t("Clipboard Image", "剪贴板图片"), text: bounded, isOCR: true)
                editorFocusToken += 1
            } catch {
                attachmentError = t("No readable text was detected in the clipboard image.", "剪贴板图片中未识别到有效文字。")
            }
        }
    }

    private func payload(for rawDraft: String) -> String {
        let trimmed = rawDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let attachment else { return trimmed }
        let header = t("[Extracted text from \(attachment.name)]", "【从 \(attachment.name) 识别的文字】")
        if trimmed.isEmpty {
            return "\(header)\n\(attachment.text)"
        }
        return "\(trimmed)\n\n\(header)\n\(attachment.text)"
    }

    private var combinedPayload: String { payload(for: draft) }

    private func canSendPayload(for rawDraft: String) -> Bool {
        let text = payload(for: rawDraft)
        return session.ready && session.replyingTo == nil && !isExtractingAttachment
            && text.utf8.count <= 4_000 && !text.isEmpty
    }

    private var canSend: Bool { canSendPayload(for: draft) }

    private func send(overrideDraft: String? = nil) {
        let raw = overrideDraft ?? draft
        guard canSendPayload(for: raw) else { return }
        let message = payload(for: raw)
        let snapshot = AIPlanningSnapshot.tasks(tasks, includeNotes: true)
        let includeTasks = AIChatContext.shouldIncludeTasks(
            for: message,
            mode: contextMode,
            subjects: snapshot.map(\.subject),
            titles: snapshot.map(\.title)
        )
        let context = includeTasks ? AIContextBuilder.chatSummary(tasks: snapshot, now: Date(), calendar: .current) : ""
        session.send(message, tasks: context, webSearch: webSearchEnabled)
        draft = ""
        attachment = nil
        attachmentError = nil
        editorFocusToken += 1
    }

    private func formattedMessageText(_ message: AIChatMessage) -> Text {
        if message.role == .assistant,
           let parsed = try? AttributedString(
               markdown: message.text,
               options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
           ) {
            return Text(parsed)
        }
        return Text(verbatim: message.text)
    }

    private func bubble(_ message: AIChatMessage) -> some View {
        HStack(alignment: .top, spacing: 8) {
            if message.role == .user { Spacer(minLength: 28) }
            if message.role == .assistant {
                Image(systemName: "sparkles").foregroundStyle(.tint).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 8) {
                formattedMessageText(message)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, message.role == .user ? 12 : 0)
                    .padding(.vertical, message.role == .user ? 8 : 0)
                    .background(message.role == .user ? Color.accentColor.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 10))
                if message.role == .assistant, let sources = message.sources, !sources.isEmpty {
                    webSourcesStrip(sources)
                }
            }
            if message.role == .assistant { Spacer(minLength: 10) }
        }
    }

    private func webSourcesStrip(_ sources: [AIWebSource]) -> some View {
        let isDark = colorScheme == .dark
        return VStack(alignment: .leading, spacing: 5) {
            Text(t("Sources", "参考来源"))
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(sources) { source in
                        Button {
                            if let url = URL(string: source.url) {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "globe")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Color.accentColor)
                                Text(source.title)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(source.provider)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(isDark ? 0.08 : 0.045), in: Capsule())
                            .overlay {
                                Capsule()
                                    .strokeBorder(Color.primary.opacity(isDark ? 0.14 : 0.08), lineWidth: 1)
                                    .allowsHitTesting(false)
                            }
                        }
                        .buttonStyle(.plain)
                        .help(source.url)
                    }
                }
            }
        }
        .padding(.top, 2)
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(t("New Conversation", "新对话"), systemImage: "square.and.pencil") {
                session.select(nil); showsHistory = false; editorFocusToken += 1
            }
            if !session.threads.isEmpty {
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(session.threads) { thread in
                            HStack(spacing: 4) {
                                Button { session.select(thread.id); showsHistory = false } label: {
                                    Label(thread.title ?? t("Conversation", "聊天"), systemImage: "bubble.left")
                                        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(6)
                                }
                                .buttonStyle(.plain)
                                Button { session.delete(thread.id) } label: {
                                    Image(systemName: "trash").font(.caption).foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help(t("Delete Conversation", "删除对话"))
                            }
                            .contextMenu {
                                Button(t("Delete Conversation", "删除对话"), role: .destructive) { session.delete(thread.id) }
                            }
                        }
                    }
                }.frame(maxHeight: 300)
            }
        }.padding(12).frame(width: 260)
    }
}

// MARK: - Native AppKit IME-Aware Chat Editor (Fixes Chinese/CJK Pinyin Enter-to-Commit)

private struct MacIMEAwareChatEditor: View {
    @Binding var text: String
    let placeholder: String
    @Binding var isFocused: Bool
    let focusToken: Int
    let canSendText: (String) -> Bool
    let onSendText: (String) -> Void
    @State private var measuredHeight: CGFloat = 24

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(.system(size: 14))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
                    .padding(.leading, 4)
                    .allowsHitTesting(false)
            }
            MacIMEAwareTextViewRepresentable(
                text: $text,
                isFocused: $isFocused,
                focusToken: focusToken,
                measuredHeight: $measuredHeight,
                canSendText: canSendText,
                onSendText: onSendText
            )
            .frame(height: min(max(measuredHeight, 24), 126))
        }
    }
}

private struct MacIMEAwareTextViewRepresentable: NSViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    let focusToken: Int
    @Binding var measuredHeight: CGFloat
    let canSendText: (String) -> Bool
    let onSendText: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        let textView = IMEChatNSTextView()
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.font = .systemFont(ofSize: 14)
        textView.textColor = .labelColor
        textView.insertionPointColor = .controlAccentColor
        textView.textContainerInset = NSSize(width: 0, height: 2)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 4
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.string = text
        textView.onFocusChange = { focused in
            DispatchQueue.main.async {
                if context.coordinator.parent.isFocused != focused {
                    context.coordinator.parent.isFocused = focused
                }
            }
        }

        scrollView.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.scrollView = scrollView
        context.coordinator.lastFocusToken = focusToken
        DispatchQueue.main.async { context.coordinator.recalculateHeight() }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }
        // Never clobber active IME marked text (e.g., Pinyin composition with underline).
        if !textView.hasMarkedText(), textView.string != text {
            if text.isEmpty {
                textView.unmarkText()
            }
            textView.string = text
            context.coordinator.recalculateHeight()
        }
        if focusToken != context.coordinator.lastFocusToken {
            context.coordinator.lastFocusToken = focusToken
            DispatchQueue.main.async {
                if let win = textView.window, win.firstResponder !== textView {
                    win.makeFirstResponder(textView)
                }
            }
        }
    }

    final class IMEChatNSTextView: NSTextView {
        var onFocusChange: ((Bool) -> Void)?

        override func becomeFirstResponder() -> Bool {
            let ok = super.becomeFirstResponder()
            if ok { onFocusChange?(true) }
            return ok
        }

        override func resignFirstResponder() -> Bool {
            let ok = super.resignFirstResponder()
            if ok { onFocusChange?(false) }
            return ok
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MacIMEAwareTextViewRepresentable
        weak var textView: IMEChatNSTextView?
        weak var scrollView: NSScrollView?
        var lastFocusToken = 0

        init(_ parent: MacIMEAwareTextViewRepresentable) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView else { return }
            if parent.text != textView.string {
                parent.text = textView.string
            }
            recalculateHeight()
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                // Crucial macOS CJK IME rule: if marked text is active (e.g. Pinyin committing English),
                // let AppKit/IMK handle Return so the text commits instead of prematurely sending!
                if textView.hasMarkedText() {
                    return false
                }
                if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                    textView.insertNewlineIgnoringFieldEditor(nil)
                    recalculateHeight()
                    return true
                }
                let liveText = textView.string
                if parent.canSendText(liveText) {
                    parent.onSendText(liveText)
                    textView.unmarkText()
                    textView.string = ""
                    recalculateHeight()
                }
                return true
            }
            return false
        }

        func recalculateHeight() {
            guard let textView, let layoutManager = textView.layoutManager,
                  let textContainer = textView.textContainer else { return }
            layoutManager.ensureLayout(for: textContainer)
            let used = layoutManager.usedRect(for: textContainer).height + textView.textContainerInset.height * 2 + 4
            let clamped = min(max(ceil(used), 24), 126)
            scrollView?.hasVerticalScroller = used > 126
            if abs(parent.measuredHeight - clamped) > 0.5 {
                parent.measuredHeight = clamped
            }
        }
    }
}
#endif

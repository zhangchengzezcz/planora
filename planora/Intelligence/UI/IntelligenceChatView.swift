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
    var isFloatingExpanded = false
    var onSwitchToPlanning: (() -> Void)?
    var onToggleExpand: (() -> Void)?
    var onOpenMain: (() -> Void)?
    var onClose: (() -> Void)?
    @Query private var tasks: [PlanoraTask]
    @State private var session: AIChatSession
    @State private var manager = LocalAIModelManager.shared
    @State private var backendStore = AIBackendStore.shared
    @State private var draft = ""
    @State private var showsHistory = false
    @State private var showsFloatingSidebar = false
    @State private var showsAccountPopover = false
    @State private var drawerSearch = ""
    @State private var showsDrawerSearch = false
    @State private var hoveredDrawerThreadID: UUID?
    @State private var hoveredAvatar = false
    @State private var renamingThread: AIChatThread?
    @State private var renameDraft = ""
    @State private var showsModels = false
    @State private var showsWebSearchPopover = false
    @State private var showsModelPickerPopover = false
    @State private var showsConversationActionsPopover = false
    @State private var showsContextModePopover = false
    @AppStorage(AIChatContextMode.storageKey) private var contextModeRaw = AIChatContextMode.automatic.rawValue
    @AppStorage(AIWebSearchMode.storageKey) private var webSearchModeRaw = AIWebSearchMode.automatic.rawValue
    @State private var importKind: ImportKind?
    @State private var lastRequestedImportKind: ImportKind?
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
    private var isEffectiveDark: Bool { onClose != nil || colorScheme == .dark }
    private var messages: [AIChatMessage] { session.current?.messages ?? [] }
    private var replying: Bool { session.replyingTo != nil && session.replyingTo == session.currentID }
    private var activeModel: InstalledAIModel? { manager.modelForRequest(needsEnhancedUnderstanding: true) }
    private var allIncompleteTasks: [AIPlanningTask] {
        AIPlanningSnapshot.tasks(tasks, includeNotes: true)
            .sorted { ($0.deadline ?? $0.plannedDate ?? .distantFuture) < ($1.deadline ?? $1.plannedDate ?? .distantFuture) }
    }
    private var researchCandidateTasks: [AIPlanningTask] {
        Array(allIncompleteTasks.prefix(8))
    }
    private var incompleteTaskCount: Int { allIncompleteTasks.count }

    init(
        userName: String = "",
        session: AIChatSession? = nil,
        workspaceDrawerToggle: (() -> Void)? = nil,
        isDrawerExpanded: Bool = false,
        isFloatingExpanded: Bool = false,
        onSwitchToPlanning: (() -> Void)? = nil,
        onToggleExpand: (() -> Void)? = nil,
        onOpenMain: (() -> Void)? = nil,
        onClose: (() -> Void)? = nil
    ) {
        self.userName = userName
        self.workspaceDrawerToggle = workspaceDrawerToggle
        self.isDrawerExpanded = isDrawerExpanded
        self.isFloatingExpanded = isFloatingExpanded
        self.onSwitchToPlanning = onSwitchToPlanning
        self.onToggleExpand = onToggleExpand
        self.onOpenMain = onOpenMain
        self.onClose = onClose
        _session = State(initialValue: session ?? .shared)
    }

    var body: some View {
        chatMainPane
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if onClose != nil, showsFloatingSidebar {
                floatingSidebarOverlay
            }
        }
        .animation(.snappy(duration: 0.24), value: showsFloatingSidebar)
        .background {
            if onClose != nil {
                PlanoraSiriObsidianVeil().ignoresSafeArea()
            } else {
                Color.clear
            }
        }
        .environment(\.colorScheme, onClose != nil ? .dark : colorScheme)
        .preferredColorScheme(onClose != nil ? .dark : nil)
        .task {
            await session.load()
            if manager.installedModels.isEmpty { await manager.refreshModels() }
            if onClose != nil { editorFocusToken += 1 }
        }
        .sheet(isPresented: $showsModels) { IntelligenceModelSheet() }
        .fileImporter(
            isPresented: Binding(get: { importKind != nil }, set: { if !$0 { importKind = nil } }),
            allowedContentTypes: (importKind ?? lastRequestedImportKind)?.contentTypes ?? [.image, .pdf, .plainText]
        ) { result in
            let kind = importKind ?? lastRequestedImportKind
            importKind = nil
            lastRequestedImportKind = nil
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
            Divider().overlay(isEffectiveDark ? Color.white.opacity(0.10) : Color.black.opacity(0.08))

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
                                            session.researchTask(researchRequest(for: item))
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
                                        }
                                        .buttonStyle(.plain)
                                        .glassEffect(.regular.interactive(), in: Capsule())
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
                                    if session.partial.isEmpty && session.partialReasoning.isEmpty {
                                        HStack(spacing: 8) {
                                            ProgressView().controlSize(.small)
                                            Text(streamingStatusLabel)
                                                .foregroundStyle(.secondary)
                                        }
                                    } else {
                                        bubble(.init(
                                            role: .assistant,
                                            text: session.partial,
                                            reasoning: session.partialReasoning.isEmpty ? nil : session.partialReasoning
                                        ))
                                    }
                                }
                                Color.clear.frame(height: 1).id("chat-bottom")
                            }
                            .frame(maxWidth: 720).padding(20).frame(maxWidth: .infinity)
                        }
                        .defaultScrollAnchor(.bottom, for: .initialOffset)
                        .onChange(of: messages.count) { scroll.scrollTo("chat-bottom", anchor: .bottom) }
                        .onChange(of: session.partial) { if replying { scroll.scrollTo("chat-bottom", anchor: .bottom) } }
                        .onChange(of: session.partialReasoning) { if replying { scroll.scrollTo("chat-bottom", anchor: .bottom) } }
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
            if combinedPayload.utf8.count > backendStore.chatBudget.inputBytes {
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
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(isEffectiveDark ? Color.white : Color.primary)
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
                .help(isDrawerExpanded ? t("Hide AI Sidebar", "隐藏 AI 侧栏") : t("Show AI Sidebar", "显示 AI 侧栏"))
                .accessibilityLabel(isDrawerExpanded ? t("Hide AI Sidebar", "隐藏 AI 侧栏") : t("Show AI Sidebar", "显示 AI 侧栏"))
            } else {
                Button {
                    if onClose != nil {
                        withAnimation(.snappy(duration: 0.24)) {
                            showsFloatingSidebar.toggle()
                        }
                    } else {
                        showsHistory.toggle()
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 3.5) {
                        Capsule().frame(width: 14, height: 1.8)
                        Capsule().frame(width: 9, height: 1.8)
                    }
                    .foregroundStyle(isEffectiveDark ? Color.white : Color.primary)
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
                .help(t("Conversations", "聊天记录"))
                .accessibilityLabel(t("Conversations", "聊天记录"))
                .popover(isPresented: $showsHistory, arrowEdge: .bottom) { history }
            }

            Group {
                HStack(spacing: 0) {
                    Text(session.current?.title ?? (workspaceDrawerToggle != nil ? t("New Chat", "新聊天") : t("Study Assistant", "学习助手")))
                        .font(.headline)
                        .foregroundStyle(isEffectiveDark ? Color.white : Color.primary)
                        .lineLimit(1)
                    Spacer()
                }
                .contentShape(Rectangle())
                .gesture(WindowDragGesture())
            }

            if workspaceDrawerToggle != nil, !isDrawerExpanded, let onSwitchToPlanning {
                Button(action: onSwitchToPlanning) {
                    Label(t("Smart Schedule", "智能规划"), systemImage: "calendar.badge.clock")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Capsule())
            }

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    if let current = session.current {
                        Button {
                            showsConversationActionsPopover.toggle()
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(isEffectiveDark ? Color.white : Color.primary)
                                .frame(width: 30, height: 30)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: Circle())
                        .help(t("Conversation Actions", "对话操作"))
                        .accessibilityLabel(t("Conversation Actions", "对话操作"))
                        .popover(isPresented: $showsConversationActionsPopover, arrowEdge: .bottom) {
                            conversationActionsPopover(for: current)
                        }
                    }

                    if let onClose {
                        Button {
                            showsAccountPopover.toggle()
                        } label: {
                            ProfileAvatarView(name: userName, size: 28)
                                .frame(width: 30, height: 30)
                                .contentShape(Circle())
                                .scaleEffect(hoveredAvatar ? 1.06 : 1.0)
                                .animation(.snappy(duration: 0.16), value: hoveredAvatar)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: Circle())
                        .onHover { hoveredAvatar = $0 }
                        .help(t("Account & Settings", "账号与设置"))
                        .accessibilityLabel(t("Account", "账号"))
                        .popover(isPresented: $showsAccountPopover, arrowEdge: .bottom) {
                            accountPopover
                        }

                        Button(action: onClose) {
                            Image(systemName: "xmark")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(isEffectiveDark ? Color.white : Color.primary)
                                .frame(width: 30, height: 30)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: Circle())
                        .help(t("Close", "关闭"))
                        .accessibilityLabel(t("Close", "关闭"))
                        .keyboardShortcut(.cancelAction)
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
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
        let floating = onClose != nil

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
        .padding(floating ? 0 : 4)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(floating ? .clear : (reduceTransparency ? Color(nsColor: .windowBackgroundColor) : outerRingFill))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(floating ? .clear : outerRingStroke, lineWidth: 1)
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

    private var accountPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 11) {
                ProfileAvatarView(name: userName, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(userName.isEmpty ? "Planora" : userName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(activeBackendReady ? Color.green : Color.orange)
                            .frame(width: 6, height: 6)
                        Text("\(modelTitleParts.name) · \(modelTitleParts.tag)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }

            Divider()

            VStack(spacing: 4) {
                accountPopoverButton(
                    title: t("New Chat", "新聊天"),
                    systemImage: "square.and.pencil"
                ) {
                    showsAccountPopover = false
                    session.select(nil)
                    attachment = nil
                    editorFocusToken += 1
                }

                accountPopoverButton(
                    title: t("Models & API Settings…", "模型与 API 设置…"),
                    systemImage: "slider.horizontal.3"
                ) {
                    showsAccountPopover = false
                    showsModels = true
                }

                if let onOpenMain {
                    accountPopoverButton(
                        title: t("Open Main Window", "打开 Planora 主窗口"),
                        systemImage: "macwindow"
                    ) {
                        showsAccountPopover = false
                        onOpenMain()
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 248)
    }

    private func accountPopoverButton(title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func conversationActionsPopover(for current: AIChatThread) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            accountPopoverButton(title: t("Rename…", "重命名…"), systemImage: "pencil") {
                showsConversationActionsPopover = false
                renameDraft = current.title ?? ""
                renamingThread = current
            }
            accountPopoverButton(title: t("New Chat", "新聊天"), systemImage: "square.and.pencil") {
                showsConversationActionsPopover = false
                session.select(nil)
                editorFocusToken += 1
            }
            Divider().padding(.vertical, 2)
            Button {
                showsConversationActionsPopover = false
                session.delete(current.id)
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "trash")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 18)
                    Text(t("Delete Conversation", "删除当前对话"))
                        .font(.system(size: 13, weight: .medium))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.red)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .frame(width: 196)
    }

    private var composerBottomBar: some View {
        HStack(spacing: 8) {
            attachOCRButton
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    webSearchToggleButton
                    modelPickerButton
                }
            }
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

    private var webSearchMode: AIWebSearchMode {
        AIWebSearchMode(rawValue: webSearchModeRaw) ?? .automatic
    }

    private var streamingStatusLabel: String {
        if session.searchingWeb {
            if let q = session.activeSearchQuery, !q.isEmpty {
                return t("Searching \"\(q)\"…", "正在联网搜索「\(q)」…")
            }
            return t("Searching public study sources…", "正在联网检索公开资料…")
        }
        return t("Preparing reply…", "正在准备回复…")
    }

    private func researchRequest(for item: AIPlanningTask) -> AIResearchRequest {
        let contextJSON = AIContextBuilder.fullTasksJSON(
            tasks: [item],
            now: Date(),
            calendar: .current,
            maxBytes: backendStore.activeExternalProfile != nil ? 12_000 : 2_000
        )
        return .init(title: item.title, subject: item.subject, type: item.type, taskContext: contextJSON)
    }

    private var webSearchToggleButton: some View {
        let active = webSearchMode != .off
        return Button {
            showsWebSearchPopover.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: webSearchMode == .automatic ? "sparkle.magnifyingglass" : "globe")
                    .font(.system(size: 12))
                if composerWidth >= 360 {
                    Text(webSearchMode.title)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .opacity(0.75)
            }
            .foregroundStyle(active ? Color.accentColor : Color.primary.opacity(0.84))
            .padding(.horizontal, 10)
            .padding(.vertical, 5.5)
            .frame(minHeight: 28)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Capsule())
        .help(webSearchMode.subtitle)
        .accessibilityLabel(t("Web Search Mode", "联网搜索模式"))
        .accessibilityValue(webSearchMode.title)
        .popover(isPresented: $showsWebSearchPopover, arrowEdge: .top) {
            webSearchPopover
        }
    }

    private var webSearchPopover: some View {
        let isDark = colorScheme == .dark
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(t("Web Search", "联网搜索"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 4)

            ForEach(AIWebSearchMode.allCases) { mode in
                let selected = webSearchMode == mode
                Button {
                    webSearchModeRaw = mode.rawValue
                    showsWebSearchPopover = false
                } label: {
                    HStack(alignment: .center, spacing: 11) {
                        Image(systemName: mode == .automatic ? "sparkle.magnifyingglass" : (mode == .always ? "globe" : "nosign"))
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(selected ? .primary : .secondary)
                            .frame(width: 22, alignment: .center)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(mode.title)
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
                            Text(mode.subtitle)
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
        .frame(width: 300)
    }

    private var attachOCRButton: some View {
        Menu {
            Button(t("OCR Text from Image…", "识别图片文字（OCR）…"), systemImage: "text.viewfinder") {
                lastRequestedImportKind = .image
                importKind = .image
            }
            Button(t("OCR Image from Clipboard", "识别剪贴板图片文字（OCR）"), systemImage: "doc.on.clipboard") {
                extractClipboardImage()
            }
            Divider()
            Button(t("Extract Text from PDF / File…", "提取 PDF / 文本文件文字…"), systemImage: "doc.text") {
                lastRequestedImportKind = .document
                importKind = .document
            }
            if !researchCandidateTasks.isEmpty {
                Divider()
                Menu(t("Research a Task", "根据任务查找资料"), systemImage: "globe") {
                    ForEach(researchCandidateTasks.prefix(8)) { item in
                        Button(item.subject.isEmpty ? item.title : "\(item.subject) · \(item.title)") {
                            session.researchTask(researchRequest(for: item))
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
        return Button {
            showsModelPickerPopover.toggle()
        } label: {
            HStack(spacing: 5) {
                Text(parts.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.primary.opacity(0.92))
                    .lineLimit(1)
                if composerWidth >= 360 {
                    Text(parts.tag)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .opacity(0.75)
            }
            .foregroundStyle(Color.primary.opacity(0.84))
            .padding(.horizontal, 10)
            .padding(.vertical, 5.5)
            .frame(minHeight: 28)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Capsule())
        .help(t("Switch AI Model or Import API", "切换 AI 模型或导入外部 API"))
        .popover(isPresented: $showsModelPickerPopover, arrowEdge: .top) {
            modelPickerPopover
        }
    }

    private var modelPickerPopover: some View {
        let isDark = colorScheme == .dark
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(t("Models & Thinking", "模型与思考模式"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(t("Manage…", "管理…")) {
                    showsModelPickerPopover = false
                    showsModels = true
                }
                .font(.system(size: 12, weight: .medium))
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, 8)
            .padding(.top, 6)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    modelOptionRow(
                        title: activeModel?.manifest.displayName ?? t("Planora Mini (Local MLX)", "Planora Mini（本机 MLX）"),
                        subtitle: activeModel != nil ? t("On-Device MLX", "本机 MLX 推理") : t("Not Installed", "未安装"),
                        icon: "cpu",
                        selected: backendStore.activeBackend == .localMLX
                    ) {
                        backendStore.select(.localMLX)
                        showsModelPickerPopover = false
                    }

                    modelOptionRow(
                        title: AppleFoundationModelEngine.displayName,
                        subtitle: AppleFoundationModelEngine.availabilityDescription(backendStore.appleAvailability),
                        icon: "apple.intelligence",
                        selected: backendStore.activeBackend == .appleSiriLocal
                    ) {
                        backendStore.refreshAppleAvailability()
                        backendStore.select(.appleSiriLocal)
                        showsModelPickerPopover = false
                    }

                    if !backendStore.profiles.isEmpty {
                        Divider().padding(.vertical, 2)
                        ForEach(backendStore.profiles) { profile in
                            let isSelected = backendStore.activeBackend == .externalAPI(profile.id)
                            let models = profile.preset.suggestedModels
                            VStack(alignment: .leading, spacing: 8) {
                                Button {
                                    backendStore.select(.externalAPI(profile.id))
                                    if models.isEmpty && !profile.supportsThinking {
                                        showsModelPickerPopover = false
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "cloud")
                                            .font(.system(size: 13))
                                            .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(profile.name)
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(.primary)
                                            Text(profile.preset.modelTitle(profile.requestModelID))
                                                .font(.system(size: 11))
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if isSelected {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundStyle(Color.accentColor)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if !models.isEmpty {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 6) {
                                            ForEach(models, id: \.self) { modelID in
                                                let activeModelChip = isSelected && profile.requestModelID == modelID
                                                Button {
                                                    backendStore.updateProfileModel(id: profile.id, modelName: modelID)
                                                } label: {
                                                    Text(profile.preset.modelTitle(modelID))
                                                        .font(.system(size: 11, weight: .medium))
                                                        .foregroundStyle(activeModelChip ? .white : .primary.opacity(0.85))
                                                        .padding(.horizontal, 9)
                                                        .padding(.vertical, 4)
                                                        .background(
                                                            Capsule().fill(activeModelChip ? Color.accentColor : Color.primary.opacity(isDark ? 0.12 : 0.08))
                                                        )
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                    }
                                }

                                if profile.supportsThinking {
                                    HStack(spacing: 5) {
                                        Image(systemName: "brain.head.profile")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                        ForEach(AIExternalThinking.allCases) { effort in
                                            let activeThinking = isSelected && profile.effectiveThinking == effort
                                            Button {
                                                backendStore.updateProfileThinking(id: profile.id, thinking: effort)
                                            } label: {
                                                Text(effort.title)
                                                    .font(.system(size: 11, weight: .medium))
                                                    .foregroundStyle(activeThinking ? .white : .secondary)
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 3.5)
                                                    .background(
                                                        Capsule().fill(activeThinking ? Color.accentColor.opacity(0.9) : Color.primary.opacity(isDark ? 0.10 : 0.06))
                                                    )
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                }
                            }
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.primary.opacity(isSelected ? (isDark ? 0.10 : 0.07) : (isDark ? 0.05 : 0.03)))
                            )
                        }
                    }
                }
            }
            .frame(maxHeight: 320)
        }
        .padding(10)
        .frame(width: 318)
    }

    private func modelOptionRow(title: String, subtitle: String, icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
        let isDark = colorScheme == .dark
        return Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 14))
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? Color.primary.opacity(isDark ? 0.10 : 0.055) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
            .foregroundStyle(Color.primary.opacity(0.84))
            .padding(.horizontal, 10)
            .padding(.vertical, 5.5)
            .frame(minHeight: 28)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Capsule())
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
        if liveTelemetry.contextTokens > 0 && replying {
            return liveTelemetry.contextTokens
        }
        #endif
        let budget = backendStore.chatBudget
        let retained = AIChatContext.compact(messages, maxTurns: budget.maxTurns,
            maxBytes: max(0, budget.totalPromptBytes - draft.utf8.count - 500)).recent
        let bytes = retained.reduce(0) { $0 + $1.text.utf8.count } + draft.utf8.count
        return bytes == 0 ? 0 : max(1, Int(Double(bytes) / 2.2))
    }

    private var displayedContextRatio: Double {
        min(1.0, max(0.0, Double(displayedContextTokens) / Double(backendStore.chatBudget.window)))
    }

    private var displayedSpeed: Double? {
        #if arch(arm64)
        return replying ? liveTelemetry.tokensPerSecond : nil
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
        .help(t("Context and Generation Details", "查看上下文与生成详情"))
        .popover(isPresented: $showsTelemetryPopover, arrowEdge: .top) {
            telemetryPopover
        }
    }

    private var telemetryPopover: some View {
        let ratio = displayedContextRatio
        return VStack(alignment: .leading, spacing: 10) {
            Text(t("Model Usage", "模型用量"))
                .font(.headline)
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent(t("Context Window", "上下文占用")) {
                    Text("\(displayedContextTokens.formatted()) / \(backendStore.chatBudget.window.formatted()) tok")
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
                if replying, let ttft = liveTelemetry.firstTokenSeconds {
                    LabeledContent(t("First Token Latency", "首字响应延迟")) {
                        Text(String(format: "%.2f s", ttft)).monospacedDigit()
                    }
                }
                if replying, liveTelemetry.outputTokens > 0 {
                    LabeledContent(t("Last Reply Tokens", "本轮输出")) {
                        Text("\(liveTelemetry.outputTokens) tokens").monospacedDigit()
                    }
                }
                if replying, backendStore.activeBackend == .localMLX, liveTelemetry.peakMemoryBytes > 0 {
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
                    let bounded = AIChatContext.prefix(extracted.trimmingCharacters(in: .whitespacesAndNewlines), bytes: min(24_000, max(6_000, backendStore.chatBudget.inputBytes / 2)))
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
                let bounded = AIChatContext.prefix(extracted.trimmingCharacters(in: .whitespacesAndNewlines), bytes: min(24_000, max(6_000, backendStore.chatBudget.inputBytes / 2)))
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
            && activeBackendReady && text.utf8.count <= backendStore.chatBudget.inputBytes && !text.isEmpty
    }

    private var canSend: Bool { canSendPayload(for: draft) }

    private func send(overrideDraft: String? = nil) {
        let raw = overrideDraft ?? draft
        guard canSendPayload(for: raw) else { return }
        let message = payload(for: raw)
        let snapshot = AIPlanningSnapshot.tasks(tasks, includeNotes: true)
        let includeTasks = AIChatContext.shouldIncludeTasks(
            for: message,
            history: session.current?.messages ?? [],
            mode: contextMode,
            subjects: snapshot.map(\.subject),
            titles: snapshot.map(\.title)
        )
        let budget = backendStore.chatBudget
        let context: String
        if includeTasks {
            if budget.window >= 16_384 || backendStore.activeExternalProfile != nil {
                let maxContextBytes = min(32_000, max(1_024, budget.totalPromptBytes / 3))
                context = AIContextBuilder.fullTasksJSON(tasks: snapshot, now: Date(), calendar: .current, maxBytes: maxContextBytes)
            } else {
                context = AIContextBuilder.chatSummary(tasks: snapshot, now: Date(), calendar: .current)
            }
        } else {
            context = ""
        }
        session.send(message, tasks: context, webSearchMode: webSearchMode)
        draft = ""
        attachment = nil
        attachmentError = nil
        editorFocusToken += 1
    }

    private func bubble(_ message: AIChatMessage) -> some View {
        let userBubbleShape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return HStack(alignment: .top, spacing: 8) {
            if message.role == .user { Spacer(minLength: 28) }
            if message.role == .assistant {
                Image(systemName: "sparkles").foregroundStyle(.tint).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 8) {
                AIReplyContent(message: message)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, message.role == .user ? 13 : 0)
                    .padding(.vertical, message.role == .user ? 8 : 0)
                    .background(
                        message.role == .user
                            ? (isEffectiveDark ? Color.white.opacity(0.12) : Color.accentColor.opacity(0.12))
                            : .clear,
                        in: userBubbleShape
                    )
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

    // MARK: - Floating Slide-Over Codex-Style Obsidian Glass Sidebar

    private var drawerQuery: String {
        drawerSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredDrawerThreads: [AIChatThread] {
        guard !drawerQuery.isEmpty else { return session.threads }
        return session.threads.filter { thread in
            if (thread.title ?? "").lowercased().contains(drawerQuery) { return true }
            return thread.messages.contains { $0.text.lowercased().contains(drawerQuery) }
        }
    }

    private var groupedDrawerSubjects: [(subject: String, items: [AIPlanningTask])] {
        var order: [String] = []
        var map: [String: [AIPlanningTask]] = [:]
        for task in allIncompleteTasks {
            let label = PlanoraFormat.subjectDisplayName(task.subject)
            let subjectKey = label.isEmpty ? t("General", "通用任务") : label
            if !drawerQuery.isEmpty {
                let matchesSubject = subjectKey.lowercased().contains(drawerQuery)
                let matchesTitle = task.title.lowercased().contains(drawerQuery)
                if !matchesSubject && !matchesTitle { continue }
            }
            if map[subjectKey] == nil { order.append(subjectKey) }
            map[subjectKey, default: []].append(task)
        }
        return order.prefix(4).compactMap { key in
            guard let items = map[key], !items.isEmpty else { return nil }
            return (subject: key, items: Array(items.prefix(4)))
        }
    }

    private func dismissFloatingSidebar() {
        withAnimation(.snappy(duration: 0.24)) {
            showsFloatingSidebar = false
        }
    }

    private var floatingSidebarOverlay: some View {
        let drawerShape = RoundedRectangle(cornerRadius: 22, style: .continuous)

        return ZStack(alignment: .leading) {
            Color.black.opacity(0.42)
                .contentShape(Rectangle())
                .onTapGesture { dismissFloatingSidebar() }

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    ProfileAvatarView(name: userName, size: 24)
                    Text(userName.isEmpty ? "Planora" : userName)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button {
                        withAnimation(.snappy(duration: 0.18)) {
                            showsDrawerSearch.toggle()
                            if !showsDrawerSearch { drawerSearch = "" }
                        }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(showsDrawerSearch ? .white : Color.white.opacity(0.72))
                            .frame(width: 26, height: 26)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(t("Search", "搜索"))

                    Button {
                        dismissFloatingSidebar()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.72))
                            .frame(width: 26, height: 26)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(t("Close Sidebar", "关闭侧栏"))
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)

                if showsDrawerSearch {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.white.opacity(0.55))
                        TextField(t("Search subjects or chats…", "搜索学科或对话…"), text: $drawerSearch)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.white)
                        if !drawerSearch.isEmpty {
                            Button { drawerSearch = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color.white.opacity(0.55))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                }

                Button {
                    session.select(nil)
                    attachment = nil
                    editorFocusToken += 1
                    dismissFloatingSidebar()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 13.5, weight: .medium))
                        Text(t("New Chat", "新聊天"))
                            .font(.system(size: 13.5, weight: .medium))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(session.currentID == nil ? Color.white.opacity(0.11) : .clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 8)
                .padding(.bottom, 6)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        let subjects = groupedDrawerSubjects
                        if !subjects.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(t("Projects", "项目"))
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(Color.white.opacity(0.52))
                                    .padding(.horizontal, 12)

                                ForEach(subjects, id: \.subject) { group in
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 7) {
                                            Image(systemName: "folder")
                                                .font(.system(size: 12.5, weight: .medium))
                                                .foregroundStyle(Color.white.opacity(0.74))
                                            Text(group.subject)
                                                .font(.system(size: 13, weight: .medium))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 3)

                                        ForEach(group.items) { task in
                                            Button {
                                                session.researchTask(researchRequest(for: task))
                                                dismissFloatingSidebar()
                                            } label: {
                                                Text(task.title)
                                                    .font(.system(size: 12.5))
                                                    .foregroundStyle(Color.white.opacity(0.84))
                                                    .lineLimit(1)
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                                    .padding(.leading, 32)
                                                    .padding(.trailing, 10)
                                                    .padding(.vertical, 4)
                                                    .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(t("Recent", "最近"))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color.white.opacity(0.52))
                                .padding(.horizontal, 12)
                                .padding(.bottom, 2)

                            if filteredDrawerThreads.isEmpty {
                                Text(drawerQuery.isEmpty ? t("No conversations yet", "暂无历史对话") : t("No matching chats", "未找到相关对话"))
                                    .font(.caption)
                                    .foregroundStyle(Color.white.opacity(0.48))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                            } else {
                                ForEach(filteredDrawerThreads) { thread in
                                    drawerThreadItem(thread)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }

                Divider().overlay(Color.white.opacity(0.10))

                HStack(spacing: 8) {
                    Button {
                        dismissFloatingSidebar()
                        showsModels = true
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(activeBackendReady ? Color.green : Color.orange)
                                .frame(width: 7, height: 7)
                            Text(modelTitleParts.name)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: Capsule())

                    Spacer(minLength: 4)

                    if let onToggleExpand {
                        Button {
                            onToggleExpand()
                        } label: {
                            Image(systemName: isFloatingExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: Circle())
                        .help(isFloatingExpanded ? t("Restore Window Size", "恢复浮窗大小") : t("Expand Floating Window", "全屏展开浮窗"))
                        .accessibilityLabel(isFloatingExpanded ? t("Restore Window Size", "恢复浮窗大小") : t("Expand Floating Window", "全屏展开浮窗"))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
            .frame(width: 274)
            .frame(maxHeight: .infinity)
            .background {
                ZStack {
                    if !reduceTransparency {
                        PlanoraSiriGlassBackdrop(cornerRadius: 22)
                    }
                    PlanoraSiriObsidianVeil()
                }
            }
            .clipShape(drawerShape)
            .padding(8)
            .transition(.move(edge: .leading).combined(with: .opacity))
        }
    }

    private func drawerThreadItem(_ thread: AIChatThread) -> some View {
        let isSelected = session.currentID == thread.id
        let isHovered = hoveredDrawerThreadID == thread.id
        let isGenerating = session.replyingTo == thread.id

        return HStack(spacing: 6) {
            Button {
                session.select(thread.id)
                dismissFloatingSidebar()
            } label: {
                Text(thread.title ?? t("New Chat", "新聊天"))
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? .white : Color.white.opacity(0.84))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isGenerating {
                ProgressView()
                    .controlSize(.mini)
            } else if isHovered {
                Menu {
                    Button(t("Rename…", "重命名…"), systemImage: "pencil") {
                        renameDraft = thread.title ?? ""
                        renamingThread = thread
                    }
                    Divider()
                    Button(t("Delete Conversation", "删除对话"), systemImage: "trash", role: .destructive) {
                        session.delete(thread.id)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6.5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.white.opacity(0.11) : (isHovered ? Color.white.opacity(0.06) : .clear))
        )
        .padding(.horizontal, 6)
        .onHover { hovering in
            if hovering { hoveredDrawerThreadID = thread.id }
            else if hoveredDrawerThreadID == thread.id { hoveredDrawerThreadID = nil }
        }
        .contextMenu {
            Button(t("Rename…", "重命名…"), systemImage: "pencil") {
                renameDraft = thread.title ?? ""
                renamingThread = thread
            }
            Divider()
            Button(t("Delete Conversation", "删除对话"), systemImage: "trash", role: .destructive) {
                session.delete(thread.id)
            }
        }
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
    @State private var hasEditorContent = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty && !hasEditorContent {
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
                hasEditorContent: $hasEditorContent,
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
    @Binding var hasEditorContent: Bool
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
        textView.onContentPresenceChange = { hasContent in
            DispatchQueue.main.async {
                if context.coordinator.parent.hasEditorContent != hasContent {
                    context.coordinator.parent.hasEditorContent = hasContent
                }
            }
        }

        scrollView.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.scrollView = scrollView
        context.coordinator.lastFocusToken = focusToken
        DispatchQueue.main.async {
            let initialHasContent = textView.hasMarkedText() || !textView.string.isEmpty
            if context.coordinator.parent.hasEditorContent != initialHasContent {
                context.coordinator.parent.hasEditorContent = initialHasContent
            }
            context.coordinator.recalculateHeight()
        }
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
        let liveHasContent = textView.hasMarkedText() || !textView.string.isEmpty
        if hasEditorContent != liveHasContent {
            DispatchQueue.main.async {
                if context.coordinator.parent.hasEditorContent != liveHasContent {
                    context.coordinator.parent.hasEditorContent = liveHasContent
                }
            }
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
        var onContentPresenceChange: ((Bool) -> Void)?

        private func notifyContentPresence() {
            onContentPresenceChange?(hasMarkedText() || !string.isEmpty)
        }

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

        override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
            super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
            notifyContentPresence()
        }

        override func unmarkText() {
            super.unmarkText()
            notifyContentPresence()
        }

        override func insertText(_ string: Any, replacementRange: NSRange) {
            super.insertText(string, replacementRange: replacementRange)
            notifyContentPresence()
        }

        override func deleteBackward(_ sender: Any?) {
            super.deleteBackward(sender)
            notifyContentPresence()
        }

        override func didChangeText() {
            super.didChangeText()
            notifyContentPresence()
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
            let liveHasContent = textView.hasMarkedText() || !textView.string.isEmpty
            if parent.hasEditorContent != liveHasContent {
                parent.hasEditorContent = liveHasContent
            }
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
                    parent.hasEditorContent = false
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

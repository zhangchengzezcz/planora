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
    var showsSidebar = false
    var onClose: (() -> Void)?
    @Query private var tasks: [PlanoraTask]
    @State private var session: AIChatSession
    @State private var manager = LocalAIModelManager.shared
    @State private var draft = ""
    @State private var showsHistory = false
    @State private var isSidebarExpanded = true
    @State private var sidebarSearch = ""
    @State private var hoveredThreadID: UUID?
    @State private var renamingThread: AIChatThread?
    @State private var renameDraft = ""
    @State private var showsModels = false
    @State private var showsContextModePopover = false
    @AppStorage(AIChatContextMode.storageKey) private var contextModeRaw = AIChatContextMode.automatic.rawValue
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
    @FocusState private var inputFocused: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private let t = IntelligenceSettingsView.title
    private var messages: [AIChatMessage] { session.current?.messages ?? [] }
    private var replying: Bool { session.replyingTo != nil && session.replyingTo == session.currentID }
    private var activeModel: InstalledAIModel? { manager.modelForRequest(needsEnhancedUnderstanding: true) }
    private var upcomingTaskCount: Int {
        AIContextBuilder.upcoming(tasks: AIPlanningSnapshot.tasks(tasks), now: Date(), calendar: .current).count
    }

    init(userName: String = "", session: AIChatSession = .shared, showsSidebar: Bool = false, onClose: (() -> Void)? = nil) {
        self.userName = userName
        self.showsSidebar = showsSidebar
        self.onClose = onClose
        _session = State(initialValue: session)
    }

    var body: some View {
        HStack(spacing: 0) {
            if showsSidebar && isSidebarExpanded {
                conversationSidebar
                Divider()
            }
            chatMainPane
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .task {
            await session.load()
            if manager.installedModels.isEmpty { await manager.refreshModels() }
            if onClose != nil { inputFocused = true }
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

    // MARK: - Middle Layer: ChatGPT-style Conversation Sidebar

    private var filteredThreads: [AIChatThread] {
        let query = sidebarSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return session.threads }
        return session.threads.filter { thread in
            if (thread.title ?? "").lowercased().contains(query) { return true }
            return thread.messages.contains { $0.text.lowercased().contains(query) }
        }
    }

    private var groupedThreads: [(label: String, items: [AIChatThread])] {
        let cal = Calendar.current
        let now = Date()
        let weekAgo = cal.date(byAdding: .day, value: -7, to: now) ?? now
        var today: [AIChatThread] = []
        var recent: [AIChatThread] = []
        var earlier: [AIChatThread] = []
        for thread in filteredThreads {
            if cal.isDateInToday(thread.updatedAt) {
                today.append(thread)
            } else if thread.updatedAt >= weekAgo {
                recent.append(thread)
            } else {
                earlier.append(thread)
            }
        }
        var groups: [(String, [AIChatThread])] = []
        if !today.isEmpty { groups.append((t("Today", "今天"), today)) }
        if !recent.isEmpty { groups.append((t("Previous 7 Days", "最近 7 天"), recent)) }
        if !earlier.isEmpty { groups.append((t("Earlier", "更早"), earlier)) }
        return groups
    }

    private var conversationSidebar: some View {
        let isDark = colorScheme == .dark
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(t("Study Assistant", "学习助手"))
                    .font(.headline)
                Spacer()
                Button {
                    session.select(nil)
                    inputFocused = true
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(t("New Chat", "新聊天"))
                .accessibilityLabel(t("New Chat", "新聊天"))
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                TextField(t("Search chats…", "搜索对话…"), text: $sidebarSearch)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                if !sidebarSearch.isEmpty {
                    Button { sidebarSearch = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(isDark ? 0.08 : 0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.bottom, 10)

            Button {
                session.select(nil)
                inputFocused = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 13))
                    Text(t("New Chat", "新聊天"))
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(session.currentID == nil ? Color.accentColor.opacity(isDark ? 0.20 : 0.12) : .clear,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 8)
            .padding(.bottom, 6)

            Divider().padding(.horizontal, 12)

            if filteredThreads.isEmpty {
                VStack(spacing: 6) {
                    Text(sidebarSearch.isEmpty ? t("No conversations yet", "暂无历史对话") : t("No matching chats", "未找到相关对话"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(groupedThreads, id: \.label) { group in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.label)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.top, 4)
                                    .padding(.bottom, 2)
                                ForEach(group.items) { thread in
                                    sidebarThreadRow(thread)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                }
            }
        }
        .frame(width: 236)
        .background(Color.primary.opacity(isDark ? 0.03 : 0.018))
    }

    private func sidebarThreadRow(_ thread: AIChatThread) -> some View {
        let isSelected = session.currentID == thread.id
        let isHovered = hoveredThreadID == thread.id
        let isDark = colorScheme == .dark
        return HStack(spacing: 6) {
            Button {
                session.select(thread.id)
            } label: {
                Text(thread.title ?? t("New Chat", "新聊天"))
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isHovered || isSelected {
                Button {
                    session.delete(thread.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(t("Delete Conversation", "删除对话"))
                .accessibilityLabel(t("Delete Conversation", "删除对话"))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.primary.opacity(isDark ? 0.12 : 0.08)
                      : (isHovered ? Color.primary.opacity(isDark ? 0.06 : 0.04) : .clear))
        )
        .onHover { hovering in
            if hovering { hoveredThreadID = thread.id }
            else if hoveredThreadID == thread.id { hoveredThreadID = nil }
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

    // MARK: - Right Layer: Main Chat Canvas

    private var chatMainPane: some View {
        VStack(spacing: 0) {
            chatHeader
            Divider().opacity(0.45)

            Group {
                if messages.isEmpty && !replying {
                    VStack(spacing: 14) {
                        Image(systemName: "sparkles").font(.system(size: 34, weight: .medium))
                            .foregroundStyle(.tint).accessibilityHidden(true)
                        Text(userName.isEmpty ? t("Ask Planora", "问问 Planora") : t("Hi, \(userName)", "\(userName)，你好"))
                            .font(.title2.weight(.semibold)).multilineTextAlignment(.center)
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
                                            Text(t("Preparing reply…", "正在准备回复…")).foregroundStyle(.secondary)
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
            if showsSidebar {
                Button {
                    withAnimation(.snappy(duration: 0.2)) { isSidebarExpanded.toggle() }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(t("Toggle Conversations", "显示／隐藏聊天列表"))
                .accessibilityLabel(t("Toggle Conversations", "显示／隐藏聊天列表"))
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

            Text(session.current?.title ?? t("Study Assistant", "学习助手"))
                .font(.headline)
                .lineLimit(1)
            Spacer()

            if let current = session.current {
                Button {
                    session.delete(current.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(t("Delete Conversation", "删除当前对话"))
                .accessibilityLabel(t("Delete Conversation", "删除当前对话"))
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
        guard let manifest = activeModel?.manifest else {
            return (t("Local Model", "本地模型"), t("Not Ready", "未安装"))
        }
        if let open = manifest.displayName.firstIndex(of: "("),
           let close = manifest.displayName.lastIndex(of: ")"), open < close {
            let base = manifest.displayName[..<open].trimmingCharacters(in: .whitespaces)
            let detail = manifest.displayName[manifest.displayName.index(after: open)..<close].trimmingCharacters(in: .whitespaces)
            return (base, detail)
        }
        return (manifest.displayName, manifest.parameterCount)
    }

    private var composer: some View {
        let isDark = colorScheme == .dark
        let cardFill = isDark ? Color(nsColor: .controlBackgroundColor) : Color(nsColor: .textBackgroundColor)
        let outerRingFill = Color.primary.opacity(isDark ? 0.05 : 0.025)
        let outerRingStroke = Color.primary.opacity(isDark ? 0.14 : 0.085)
        let innerStroke = Color.primary.opacity(inputFocused ? (isDark ? 0.28 : 0.20) : (isDark ? 0.15 : 0.10))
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
        TextField(
            t("Ask anything about your tasks or study…", "问问 Planora，了解任务或学习问题…"),
            text: $draft,
            axis: .vertical
        )
        .textFieldStyle(.plain)
        .font(.system(size: 14))
        .lineLimit(1...6)
        .focused($inputFocused)
        .onKeyPress(keys: [.return]) { press in
            guard !press.modifiers.contains(.shift), canSend else { return .ignored }
            send()
            return .handled
        }
        .padding(.horizontal, 16)
        .padding(.top, attachment == nil && !isExtractingAttachment ? 14 : 4)
        .padding(.bottom, 6)
    }

    private var composerBottomBar: some View {
        HStack(spacing: 8) {
            attachOCRButton
            modelPickerButton
            Spacer(minLength: 4)
            if composerWidth >= 500 {
                telemetryPill
                Spacer(minLength: 4)
            }
            if composerWidth >= 400 {
                onDevicePrivacyBadge
            }
            sendStopButton
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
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
            if !showsSidebar {
                Divider()
                Button(t("New Conversation", "新建对话"), systemImage: "square.and.pencil") {
                    session.select(nil)
                    attachment = nil
                    inputFocused = true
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
        return Button { showsModels = true } label: {
            HStack(spacing: 5) {
                Text(parts.name)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if composerWidth >= 340 {
                    Text(parts.tag)
                        .font(.system(size: 12.5))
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
        .buttonStyle(.plain)
        .help(t("Local Model Settings", "本地模型设置"))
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
        let ready = activeModel != nil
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
                    Text(t("Tasks", "近期任务"))
                        .foregroundStyle(.secondary)
                    Text("\(upcomingTaskCount)")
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
                LabeledContent(t("Upcoming Tasks", "近期未完成任务")) {
                    Text("\(upcomingTaskCount) · \(contextModeTitle(contextMode))")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.callout)
        }
        .padding(14)
        .frame(width: 280)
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
                    inputFocused = true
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
                inputFocused = true
            } catch {
                attachmentError = t("No readable text was detected in the clipboard image.", "剪贴板图片中未识别到有效文字。")
            }
        }
    }

    private var combinedPayload: String {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let attachment else { return trimmed }
        let header = t("[Extracted text from \(attachment.name)]", "【从 \(attachment.name) 识别的文字】")
        if trimmed.isEmpty {
            return "\(header)\n\(attachment.text)"
        }
        return "\(trimmed)\n\n\(header)\n\(attachment.text)"
    }

    private var canSend: Bool {
        let payload = combinedPayload
        return session.ready && session.replyingTo == nil && !isExtractingAttachment
            && payload.utf8.count <= 4_000 && !payload.isEmpty
    }

    private func send() {
        guard canSend else { return }
        let payload = combinedPayload
        let snapshot = AIPlanningSnapshot.tasks(tasks, includeNotes: true)
        let includeTasks = AIChatContext.shouldIncludeTasks(
            for: payload,
            mode: contextMode,
            subjects: snapshot.map(\.subject),
            titles: snapshot.map(\.title)
        )
        let context = includeTasks ? AIContextBuilder.text(tasks: snapshot, now: Date(), calendar: .current) : ""
        session.send(payload, tasks: context)
        draft = ""
        attachment = nil
        attachmentError = nil
        inputFocused = true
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
            formattedMessageText(message)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, message.role == .user ? 12 : 0)
                .padding(.vertical, message.role == .user ? 8 : 0)
                .background(message.role == .user ? Color.accentColor.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 10))
            if message.role == .assistant { Spacer(minLength: 10) }
        }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(t("New Conversation", "新对话"), systemImage: "square.and.pencil") {
                session.select(nil); showsHistory = false; inputFocused = true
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
#endif

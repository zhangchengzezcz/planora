#if os(macOS)
import SwiftUI
import SwiftData

struct IntelligenceChatView: View {
    var userName: String
    var onClose: (() -> Void)?
    @Query private var tasks: [PlanoraTask]
    @State private var session: AIChatSession
    @State private var manager = LocalAIModelManager.shared
    @State private var draft = ""
    @State private var showsHistory = false
    @State private var showsModels = false
    @State private var composerWidth: CGFloat = 640
    @State private var lastSpeed: Double?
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

    init(userName: String = "", session: AIChatSession = .shared, onClose: (() -> Void)? = nil) {
        self.userName = userName
        self.onClose = onClose
        _session = State(initialValue: session)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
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

                Text(t("Study Assistant", "学习助手")).font(.headline)
                Spacer()
                if let onClose {
                    ProfileAvatarView(name: userName, size: 24).accessibilityHidden(true)
                    Button(action: onClose) { Image(systemName: "xmark").frame(width: 26, height: 30) }
                        .buttonStyle(.plain).help(t("Close", "关闭"))
                        .accessibilityLabel(t("Close", "关闭"))
                        .keyboardShortcut(.cancelAction)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 7)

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
            if draft.utf8.count > 4_000 {
                Text(t("Shorten this message before sending.", "请缩短消息后再发送。"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            composer
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { composerWidth = $0 }
                .frame(maxWidth: 740)
                .padding(.horizontal, 16).padding(.bottom, 14).padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .task {
            await session.load()
            if manager.installedModels.isEmpty { await manager.refreshModels() }
            await refreshTelemetry()
            if onClose != nil { inputFocused = true }
        }
        .onChange(of: replying) { _, isReplying in
            if !isReplying {
                Task { await refreshTelemetry() }
            }
        }
        .sheet(isPresented: $showsModels) { IntelligenceModelSheet() }
    }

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
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    private var composerBottomBar: some View {
        HStack(spacing: 8) {
            newChatButton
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

    private var newChatButton: some View {
        Button {
            session.select(nil)
            inputFocused = true
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(t("New Conversation", "新对话"))
        .accessibilityLabel(t("New Conversation", "新对话"))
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

    private var onDevicePrivacyBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark.shield")
                .font(.system(size: 12))
            Text(t("On-Device", "本机隐私模式"))
                .font(.system(size: 12))
                .lineLimit(1)
        }
        .foregroundStyle(.secondary)
        .padding(.trailing, 4)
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

    private var telemetryPill: some View {
        let isDark = colorScheme == .dark
        let ready = activeModel != nil
        return HStack(spacing: 8) {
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
                if replying {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Circle()
                        .trim(from: 0.12, to: 0.92)
                        .stroke(Color.primary.opacity(0.55), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                        .frame(width: 11, height: 11)
                        .rotationEffect(.degrees(-90))
                }
                if let lastSpeed {
                    Text(String(format: "%.1f tok/s", lastSpeed))
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.accentColor)
                        .monospacedDigit()
                } else {
                    Text(replying ? t("Generating…", "生成中…") : t("Local MLX", "本地加速"))
                        .fontWeight(.medium)
                        .foregroundStyle(Color.accentColor)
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

    private func refreshTelemetry() async {
        #if arch(arm64)
        if let tps = await MLXLocalAIRuntime.shared.diagnostics?.tokensPerSecond, tps > 0 {
            lastSpeed = tps
        }
        #endif
    }

    private var canSend: Bool {
        session.ready && session.replyingTo == nil && draft.utf8.count <= 4_000
            && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send() {
        guard canSend else { return }
        let context = AIContextBuilder.text(tasks: AIPlanningSnapshot.tasks(tasks, includeNotes: true), now: Date(), calendar: .current)
        session.send(draft, tasks: context)
        draft = ""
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
                            Button { session.select(thread.id); showsHistory = false } label: {
                                Label(thread.title ?? t("Conversation", "聊天"), systemImage: "bubble.left")
                                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(6)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(t("Delete Conversation", "删除对话"), role: .destructive) { session.delete(thread.id) }
                            }
                        }
                    }
                }.frame(maxHeight: 300)
            }
        }.padding(12).frame(width: 240)
    }
}
#endif

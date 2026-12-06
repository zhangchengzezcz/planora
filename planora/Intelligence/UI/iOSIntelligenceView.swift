#if os(iOS)
import SwiftData
import SwiftUI

struct iOSIntelligenceView: View {
    @Bindable var store: PlanoraStore
    @Query private var tasks: [PlanoraTask]
    @State private var session = AIChatSession.shared
    @State private var backendStore = AIBackendStore.shared
    @State private var modelManager = LocalAIModelManager.shared
    @State private var draft = ""
    @State private var showsHistory = false
    @State private var showsRegularSidebar = true
    @State private var showsSettings = false
    @State private var showsOpenTasksSheet = false
    @AppStorage(AIChatContextMode.storageKey) private var contextModeRaw = AIChatContextMode.automatic.rawValue
    @AppStorage(AIWebSearchMode.storageKey) private var webSearchModeRaw = AIWebSearchMode.automatic.rawValue
    @FocusState private var isInputFocused: Bool
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private let t = AILocalized.text

    private var messages: [AIChatMessage] { session.current?.messages ?? [] }
    private var replying: Bool { session.replyingTo != nil && session.replyingTo == session.currentID }
    private var contextMode: AIChatContextMode { AIChatContextMode(rawValue: contextModeRaw) ?? .automatic }
    private var webSearchMode: AIWebSearchMode { AIWebSearchMode(rawValue: webSearchModeRaw) ?? .automatic }
    private var streamingStatusLabel: String {
        if session.searchingWeb {
            if let q = session.activeSearchQuery, !q.isEmpty {
                return t("Searching \"\(q)\"…", "正在联网搜索「\(q)」…")
            }
            return t("Searching public study sources…", "正在联网检索公开资料…")
        }
        return t("Thinking…", "正在思考回复…")
    }
    private var activeLocal: InstalledAIModel? {
        guard let model = modelManager.modelForRequest(needsEnhancedUnderstanding: true),
              LocalAIRuntimeFactory.supports(model.manifest) else { return nil }
        return model
    }

    private var allIncompleteTasks: [AIPlanningTask] {
        AIPlanningSnapshot.tasks(tasks, includeNotes: true)
            .sorted { ($0.deadline ?? $0.plannedDate ?? .distantFuture) < ($1.deadline ?? $1.plannedDate ?? .distantFuture) }
    }

    private var canSend: Bool {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return session.ready && session.replyingTo == nil && !trimmed.isEmpty
            && backendStore.activeTitleParts(installedLocal: activeLocal).isReady
            && trimmed.utf8.count <= backendStore.chatBudget.inputBytes
    }

    var body: some View {
        HStack(spacing: 0) {
            if horizontalSizeClass == .regular && showsRegularSidebar {
                iOSConversationSidebarDrawer(session: session)
                    .frame(width: 264)
                    .transition(.move(edge: .leading).combined(with: .opacity))
                Divider()
            }

            VStack(spacing: 0) {
                chatCanvas
                    .contentShape(Rectangle())
                    .simultaneousGesture(historySwipe)
                if let notice = session.webSearchNotice {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(notice)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
                }
                if let error = session.error ?? session.storageError {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(.red)
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .lineLimit(3)
                        Spacer(minLength: 4)
                        Button(t("Settings", "设置")) { showsSettings = true }
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
                }
                if draft.utf8.count > backendStore.chatBudget.inputBytes {
                    Text(t("Shorten this message before sending.", "请缩短消息后再发送。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                composerBar
            }
            .safeAreaBar(edge: .top, spacing: 0) {
                headerBar
            }
        }
        .background(PlanoraBackground())
        .planoraHiddenNavigationBar()
        .task {
            backendStore.refreshAppleAvailability()
            await session.load()
            if LocalAIRuntimeFactory.supports(LocalAIModelCatalog.miniCPM5) {
                await modelManager.restoreDownloads()
            }
            acceptPendingResearch()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { backendStore.refreshAppleAvailability() }
        }
        .onReceive(NotificationCenter.default.publisher(for: PlanoraAIResearchRoute.notification)) { _ in
            acceptPendingResearch()
        }
        .sheet(isPresented: $showsHistory) {
            iOSConversationHistorySheet(session: session) {
                showsHistory = false
            }
        }
        .sheet(isPresented: $showsSettings) {
            NavigationStack {
                iOSIntelligenceSettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(String(localized: "Done")) { showsSettings = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $showsOpenTasksSheet) {
            iOSOpenTasksQuickSheet(tasks: allIncompleteTasks) { item in
                showsOpenTasksSheet = false
                session.researchTask(researchRequest(for: item))
            } onClose: {
                showsOpenTasksSheet = false
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var historySwipe: some Gesture {
        DragGesture(minimumDistance: 20)
            .onEnded { drag in
                guard drag.startLocation.x < PlanoraTheme.pageHorizontalPadding,
                      drag.translation.width >= 72,
                      drag.translation.width > abs(drag.translation.height) * 1.8,
                      !showsSettings, !showsOpenTasksSheet else { return }
                isInputFocused = false
                showsHistory = true
            }
    }

    // MARK: - Top Header

    private var headerBar: some View {
        let info = backendStore.activeTitleParts(installedLocal: activeLocal)
        let modelTitle = backendStore.activeBackend == .appleSiriLocal
            ? t("Apple Local", "Apple 端侧模型") : info.name
        return HStack(spacing: 10) {
            Button {
                if horizontalSizeClass == .regular {
                    withAnimation(.snappy(duration: 0.24)) {
                        showsRegularSidebar.toggle()
                    }
                } else {
                    showsHistory = true
                }
            } label: {
                Image(systemName: horizontalSizeClass == .regular ? "sidebar.left" : "line.3.horizontal")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(t("Conversations", "历史对话"))

            Menu {
                Button {
                    backendStore.refreshAppleAvailability()
                    backendStore.select(.appleSiriLocal)
                } label: {
                    Label(
                        AppleFoundationModelEngine.displayName,
                        systemImage: backendStore.activeBackend == .appleSiriLocal ? "checkmark" : "apple.intelligence"
                    )
                }
                if let activeLocal {
                    Button {
                        backendStore.select(.localMLX)
                    } label: {
                        Label(activeLocal.manifest.displayName,
                              systemImage: backendStore.activeBackend == .localMLX ? "checkmark" : "cpu")
                    }
                }
                if !backendStore.profiles.isEmpty {
                    Divider()
                    ForEach(backendStore.profiles) { profile in
                        let isSelected = backendStore.activeBackend == .externalAPI(profile.id)
                        let models = profile.preset.suggestedModels
                        if !models.isEmpty || profile.supportsThinking {
                            Menu {
                                if !isSelected {
                                    Button(t("Use This API", "切换到此 API"), systemImage: "checkmark.circle") {
                                        backendStore.select(.externalAPI(profile.id))
                                    }
                                    Divider()
                                }
                                if !models.isEmpty {
                                    Section(t("Model", "切换模型")) {
                                        ForEach(models, id: \.self) { modelID in
                                            let isModel = isSelected && profile.requestModelID == modelID
                                            Button {
                                                backendStore.updateProfileModel(id: profile.id, modelName: modelID)
                                            } label: {
                                                Label(
                                                    profile.preset.modelTitle(modelID),
                                                    systemImage: isModel ? "checkmark" : "cpu"
                                                )
                                            }
                                        }
                                    }
                                }
                                if profile.supportsThinking {
                                    Divider()
                                    Section(t("Thinking Mode", "思考模式")) {
                                        ForEach(AIExternalThinking.allCases) { effort in
                                            let isThinking = isSelected && profile.effectiveThinking == effort
                                            Button {
                                                backendStore.updateProfileThinking(id: profile.id, thinking: effort)
                                            } label: {
                                                Label(
                                                    effort.title,
                                                    systemImage: isThinking ? "checkmark" : "brain.head.profile"
                                                )
                                            }
                                        }
                                    }
                                }
                            } label: {
                                let thinkBadge = profile.supportsThinking && profile.effectiveThinking != .off
                                    ? " · \(t("Thinking", "思考"))" : ""
                                Label(
                                    "\(profile.name) · \(profile.preset.modelTitle(profile.requestModelID))\(thinkBadge)",
                                    systemImage: isSelected ? "checkmark" : "cloud"
                                )
                            }
                        } else {
                            Button {
                                backendStore.select(.externalAPI(profile.id))
                            } label: {
                                Label(
                                    "\(profile.name) · \(profile.preset.modelTitle(profile.requestModelID))",
                                    systemImage: isSelected ? "checkmark" : "cloud"
                                )
                            }
                        }
                    }
                }
                Divider()
                Button(t("Model & API Settings…", "模型与 API 设置…"), systemImage: "slider.horizontal.3") {
                    showsSettings = true
                }
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(info.isReady ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(modelTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(info.tag)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .glassEffect(.regular.interactive(), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(info.name)
            .accessibilityValue(info.tag)

            Spacer(minLength: 4)

            Button {
                session.select(nil)
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(t("New Chat", "新聊天"))

            Button {
                showsSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(t("AI Settings", "AI 设置"))
        }
        .padding(.horizontal, PlanoraTheme.pageHorizontalPadding)
        .padding(.top, 10)
        .padding(.bottom, 10)
    }

    // MARK: - Chat Canvas

    @ViewBuilder
    private var chatCanvas: some View {
        if messages.isEmpty && !replying {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    Spacer(minLength: 48)
                    Image(systemName: "sparkles")
                        .font(.system(size: 38, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                    Text(store.userName.isEmpty
                         ? t("Ask Planora AI", "问问 Planora AI")
                         : t("Hi, \(store.userName)", "\(store.userName)，你好"))
                        .font(.title2.weight(.bold))
                        .foregroundStyle(Color.planoraInk)

                    let info = backendStore.activeTitleParts(installedLocal: activeLocal)
                    if !info.isReady {
                        if backendStore.activeBackend == .appleSiriLocal {
                            Text(AppleFoundationModelEngine.availabilityDescription(backendStore.appleAvailability))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        Button {
                            showsSettings = true
                        } label: {
                            Label(
                                t("Model Settings", "模型设置"),
                                systemImage: "gearshape"
                            )
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .glassEffect(.regular.tint(Color.accentColor.opacity(0.18)).interactive(), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    if !allIncompleteTasks.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(t("Research study materials for open tasks", "按未完成任务一键联网查找资料"))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)
                            ForEach(allIncompleteTasks.prefix(3)) { item in
                                Button {
                                    session.researchTask(researchRequest(for: item))
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "globe")
                                            .foregroundStyle(Color.accentColor)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.title)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            if !item.subject.isEmpty {
                                                Text(item.subject)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                        Spacer()
                                        Image(systemName: "arrow.up.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 11)
                                    .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .disabled(!session.ready || replying)
                            }
                        }
                        .padding(.top, 10)
                    }
                }
                .padding(.horizontal, PlanoraTheme.pageHorizontalPadding)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(messages) { message in
                            messageBubble(message)
                        }
                        if replying {
                            if session.partial.isEmpty && session.partialReasoning.isEmpty {
                                HStack(spacing: 8) {
                                    ProgressView().controlSize(.small)
                                    Text(streamingStatusLabel)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.top, 4)
                            } else {
                                messageBubble(.init(
                                    role: .assistant,
                                    text: session.partial,
                                    reasoning: session.partialReasoning.isEmpty ? nil : session.partialReasoning
                                ))
                            }
                        }
                        Color.clear.frame(height: 1).id("ios-chat-bottom")
                    }
                    .padding(.horizontal, PlanoraTheme.pageHorizontalPadding)
                    .padding(.vertical, 12)
                }
                .scrollDismissesKeyboard(.interactively)
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                .onChange(of: messages.count) { proxy.scrollTo("ios-chat-bottom", anchor: .bottom) }
                .onChange(of: session.partial) { if replying { proxy.scrollTo("ios-chat-bottom", anchor: .bottom) } }
                .onChange(of: session.partialReasoning) { if replying { proxy.scrollTo("ios-chat-bottom", anchor: .bottom) } }
                .onChange(of: session.currentID) { proxy.scrollTo("ios-chat-bottom", anchor: .bottom) }
            }
        }
    }

    private func messageBubble(_ message: AIChatMessage) -> some View {
        HStack(alignment: .top, spacing: 8) {
            if message.role == .user { Spacer(minLength: 36) }
            if message.role == .assistant {
                Image(systemName: "sparkles")
                    .font(.subheadline)
                    .foregroundStyle(Color.accentColor)
                    .padding(.top, 2)
            }
            VStack(alignment: .leading, spacing: 8) {
                AIReplyContent(message: message)
                    .font(.body)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, message.role == .user ? 14 : 0)
                    .padding(.vertical, message.role == .user ? 10 : 0)
                    .background(
                        message.role == .user ? Color.accentColor.opacity(0.15) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                if message.role == .assistant, let sources = message.sources, !sources.isEmpty {
                    sourcesRow(sources)
                }
            }
            if message.role == .assistant { Spacer(minLength: 8) }
        }
    }

    private func sourcesRow(_ sources: [AIWebSource]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(t("Sources", "参考来源"))
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(sources) { source in
                        Button {
                            if let url = URL(string: source.url) { openURL(url) }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "globe")
                                    .font(.caption2)
                                    .foregroundStyle(Color.accentColor)
                                Text(source.title)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(source.provider)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Composer Bar

    private var composerBar: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Menu {
                        ForEach(AIWebSearchMode.allCases) { mode in
                            Button {
                                webSearchModeRaw = mode.rawValue
                            } label: {
                                Label(mode.title, systemImage: webSearchMode == mode ? "checkmark" : "globe")
                            }
                        }
                    } label: {
                        let active = webSearchMode != .off
                        HStack(spacing: 4) {
                            Image(systemName: webSearchMode == .automatic ? "sparkle.magnifyingglass" : "globe")
                                .font(.caption.weight(.semibold))
                            Text(webSearchMode.title)
                                .font(.caption.weight(.medium))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        .foregroundStyle(active ? Color.accentColor : Color.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            active ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.06),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        showsOpenTasksSheet = true
                    } label: {
                        HStack(spacing: 5) {
                            Circle().fill(Color.indigo.opacity(0.8)).frame(width: 6, height: 6)
                            Text(t("Open Tasks", "未完成任务"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("\(allIncompleteTasks.count)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.planoraDeepGreen)
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Menu {
                        ForEach(AIChatContextMode.allCases) { mode in
                            Button {
                                contextModeRaw = mode.rawValue
                            } label: {
                                Label(contextModeTitle(mode), systemImage: contextMode == mode ? "checkmark" : contextModeIcon(mode))
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: contextModeIcon(contextMode))
                                .font(.caption)
                            Text(contextModeTitle(contextMode))
                                .font(.caption.weight(.medium))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    #if !targetEnvironment(simulator) && arch(arm64) && canImport(MLXLLM)
                    let telemetry = MLXLiveTelemetry.shared
                    if telemetry.isGenerating || (telemetry.tokensPerSecond ?? 0) > 0 {
                        HStack(spacing: 5) {
                            Image(systemName: telemetry.isGenerating ? "bolt.horizontal.fill" : "speedometer")
                                .font(.caption2.weight(.semibold))
                            if let tps = telemetry.tokensPerSecond {
                                Text(String(format: "%.1f tok/s", tps))
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                            } else {
                                Text(t("Warming up…", "预热中…"))
                                    .font(.caption)
                            }
                            if telemetry.outputTokens > 0 {
                                Text("· \(telemetry.outputTokens) tok")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        .foregroundStyle(telemetry.isGenerating ? Color.accentColor : Color.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                    }
                    #endif
                }
                .padding(.horizontal, PlanoraTheme.pageHorizontalPadding)
            }

            HStack(alignment: .bottom, spacing: 10) {
                TextField(
                    t("Ask Planora AI…", "问问 Planora AI…"),
                    text: $draft,
                    axis: .vertical
                )
                .lineLimit(1...5)
                .focused($isInputFocused)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .textFieldStyle(.plain)

                Button {
                    if replying {
                        session.stop()
                    } else {
                        send()
                    }
                } label: {
                    ZStack {
                        if replying {
                            Circle().fill(Color.red.opacity(0.16))
                            RoundedRectangle(cornerRadius: 3).fill(Color.red).frame(width: 12, height: 12)
                        } else {
                            Circle().fill(canSend ? Color.accentColor : Color.primary.opacity(0.10))
                            Image(systemName: "arrow.up")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(canSend ? Color.white : Color.secondary)
                        }
                    }
                    .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .disabled(!replying && !canSend)
                .accessibilityLabel(replying ? t("Stop", "停止") : t("Send", "发送"))
            }
            .padding(.leading, 3)
            .padding(.trailing, 4)
            .padding(.vertical, 4)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .padding(.horizontal, PlanoraTheme.pageHorizontalPadding)
            .padding(.bottom, 10)
        }
        .padding(.top, 6)
    }

    private func contextModeTitle(_ mode: AIChatContextMode) -> String {
        switch mode {
        case .pureChat: t("Pure Chat", "纯净对话")
        case .automatic: t("Smart Context", "智能按需")
        case .alwaysTasks: t("Always Tasks", "始终带任务")
        }
    }

    private func contextModeIcon(_ mode: AIChatContextMode) -> String {
        switch mode {
        case .pureChat: "lock"
        case .automatic: "shield"
        case .alwaysTasks: "checkmark.shield"
        }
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

    private func send() {
        guard canSend else { return }
        let payload = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let snapshot = allIncompleteTasks
        let includeTasks = AIChatContext.shouldIncludeTasks(
            for: payload,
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
        session.send(payload, tasks: context, webSearchMode: webSearchMode)
        draft = ""
        isInputFocused = false
    }

    private func acceptPendingResearch() {
        guard let request = PlanoraAIResearchRoute.takePending() else { return }
        Task { @MainActor in
            if !session.ready { await session.load() }
            session.researchTask(request)
        }
    }
}

// MARK: - iPad Sidebar & iOS Conversation History Sheet

private struct iOSConversationSidebarDrawer: View {
    var session: AIChatSession
    @State private var query = ""
    private let t = AILocalized.text

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(t("Conversations", "历史对话"))
                    .font(.headline)
                    .foregroundStyle(Color.planoraInk)
                Spacer(minLength: 4)
                Button {
                    session.select(nil)
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 32, height: 32)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t("New Chat", "新聊天"))
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 8)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField(t("Search chats…", "搜索对话…"), text: $query)
                    .font(.subheadline)
                    .textFieldStyle(.plain)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.bottom, 6)

            List {
                iOSConversationListRows(session: session, query: query, onSelect: {})
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .background(.ultraThinMaterial)
    }
}

private struct iOSConversationHistorySheet: View {
    var session: AIChatSession
    let onClose: () -> Void
    @State private var query = ""
    private let t = AILocalized.text

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        session.select(nil)
                        onClose()
                    } label: {
                        Label(t("New Chat", "新聊天"), systemImage: "square.and.pencil")
                            .font(.body.weight(.medium))
                    }
                }

                iOSConversationListRows(session: session, query: query, onSelect: onClose)
            }
            .searchable(text: $query, prompt: t("Search chats…", "搜索对话…"))
            .navigationTitle(t("Conversations", "历史对话"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Done"), action: onClose)
                }
            }
        }
    }
}

private struct iOSConversationListRows: View {
    var session: AIChatSession
    let query: String
    let onSelect: () -> Void
    @State private var renamingThread: AIChatThread?
    @State private var renameDraft = ""
    private let t = AILocalized.text

    private var filtered: [AIChatThread] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return session.threads }
        return session.threads.filter { thread in
            (thread.title ?? "").lowercased().contains(q)
                || thread.messages.contains { $0.text.lowercased().contains(q) }
        }
    }

    var body: some View {
        Group {
            if filtered.isEmpty {
                Section {
                    Text(query.isEmpty ? t("No conversations yet", "暂无历史对话") : t("No matching chats", "未找到相关对话"))
                        .foregroundStyle(.secondary)
                }
            } else {
                Section(t("Conversations", "历史对话")) {
                    ForEach(filtered) { thread in
                        Button {
                            session.select(thread.id)
                            onSelect()
                        } label: {
                            HStack {
                                Text(thread.title ?? t("New Chat", "新聊天"))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer()
                                if session.currentID == thread.id {
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button(t("Delete", "删除"), role: .destructive) {
                                session.delete(thread.id)
                            }
                            Button(t("Rename", "重命名")) {
                                renameDraft = thread.title ?? ""
                                renamingThread = thread
                            }
                            .tint(.blue)
                        }
                    }
                }
            }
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
}

// MARK: - iOS Open Tasks Quick Research Sheet

private struct iOSOpenTasksQuickSheet: View {
    let tasks: [AIPlanningTask]
    let onResearch: (AIPlanningTask) -> Void
    let onClose: () -> Void
    private let t = AILocalized.text

    var body: some View {
        NavigationStack {
            List {
                if tasks.isEmpty {
                    Text(t("No open tasks right now.", "当前没有未完成任务。"))
                        .foregroundStyle(.secondary)
                } else {
                    Section {
                        ForEach(tasks) { item in
                            Button {
                                onResearch(item)
                            } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.title)
                                            .font(.body.weight(.medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(2)
                                        HStack(spacing: 8) {
                                            if !item.subject.isEmpty {
                                                Text(item.subject)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            if let due = item.deadline ?? item.plannedDate {
                                                Text(due.formatted(date: .abbreviated, time: .omitted))
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                    Spacer()
                                    Label(t("Research", "查资料"), systemImage: "globe")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    } header: {
                        Text(t("Open Tasks (\(tasks.count)) — Tap to Find Study Resources", "全部未完成任务（\(tasks.count)）· 点击一键查找资料"))
                    }
                }
            }
            .navigationTitle(t("Open Tasks", "未完成任务"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Done"), action: onClose)
                }
            }
        }
    }
}

// MARK: - iOS AI Model & API Settings

struct iOSIntelligenceSettingsView: View {
    @State private var backendStore = AIBackendStore.shared
    @State private var modelManager = LocalAIModelManager.shared
    @State private var modelConfirmation: ModelConfirmation?
    @State private var targetVersion = LocalAIModelCatalog.miniCPM5.version
    @State private var showsDownloadActivity = false
    @State private var confirmClearCache = false
    @AppStorage(AIWebSearchSettings.googleAPIKey) private var googleAPIKey = ""
    @AppStorage(AIWebSearchSettings.googleCX) private var googleCX = ""
    @AppStorage(AIWebSearchSettings.tavilyAPIKey) private var tavilyAPIKey = ""
    @AppStorage(AIWebSearchSettings.braveAPIKey) private var braveAPIKey = ""
    @State private var editingProfile: EditorState?
    @State private var testingProfileID: UUID?
    @State private var testResults: [UUID: String] = [:]
    private let t = AILocalized.text
    private let model = LocalAIModelCatalog.miniCPM5

    private enum ModelConfirmation: String, Identifiable {
        case discard, delete, replace
        var id: Self { self }
    }

    private struct EditorState: Identifiable {
        let id = UUID()
        let existing: AIExternalAPIProfile?
    }

    var body: some View {
        Form {
            Section {
                backendStatusRow(
                    title: AppleFoundationModelEngine.displayName,
                    subtitle: AppleFoundationModelEngine.availabilityDescription(backendStore.appleAvailability),
                    symbol: "apple.intelligence",
                    isReady: backendStore.appleAvailability.isAvailable,
                    isActive: backendStore.activeBackend == .appleSiriLocal
                ) {
                    backendStore.select(.appleSiriLocal)
                }

            } header: {
                Text(t("Apple Intelligence", "Apple 智能"))
            } footer: {
                Text(t(
                    "The Apple model runs on this device and needs no key. Availability is managed by iOS.",
                    "Apple 端侧模型在本机运行，无需密钥，可用性由 iOS 决定。"
                ))
            }

            localModelSection

            Section {
                if backendStore.profiles.isEmpty {
                    Text(t(
                        "Import DeepSeek, OpenAI (GPT), Qwen, Kimi, Z.AI GLM, or any OpenAI-compatible API. Keys are saved securely in Keychain.",
                        "支持导入 DeepSeek、OpenAI (GPT)、通义千问、Kimi、智谱 GLM 或任意 OpenAI 兼容接口；密钥安全存于系统钥匙串。"
                    ))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                } else {
                    ForEach(backendStore.profiles) { profile in
                        externalRow(profile)
                    }
                }
                Button(t("Import Model API…", "导入外部模型 API…"), systemImage: "plus.circle") {
                    editingProfile = EditorState(existing: nil)
                }
            } header: {
                Text(t("External Model APIs", "外部模型 API 导入（DeepSeek · GPT 等）"))
            } footer: {
                Text(t("When an external model is selected, your messages and included task context are sent to that provider.",
                       "选择外部模型后，消息及随附的任务上下文将发送给该服务商。"))
            }

            Section {
                LabeledContent(t("Built-in Sources", "内置免密钥检索源")) {
                    Text(t("Bing · Baidu Baike · Google · Wikipedia · OpenAlex",
                           "必应 · 百度百科 · Google · 维基百科 · OpenAlex"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
                SecureField(t("Google Search API Key (Optional)", "Google 搜索 API Key（可选）"), text: $googleAPIKey)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField(t("Google Search Engine ID / CX (Optional)", "Google 搜索引擎 ID / CX（可选）"), text: $googleCX)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField(t("Tavily API Key (Optional)", "Tavily API 密钥（可选）"), text: $tavilyAPIKey)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField(t("Brave Search API Key (Optional)", "Brave Search API 密钥（可选）"), text: $braveAPIKey)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            } header: {
                Text(t("Web Search (Optional)", "联网搜索（可选）"))
            } footer: {
                Text(t(
                    "Web search is off by default. Only sanitized search keywords are sent — never your notes or profile.",
                    "联网搜索默认关闭，仅发送脱敏查询词，不会上传任务笔记或个人资料。"
                ))
            }
        }
        .navigationTitle("Planora AI")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            backendStore.refreshAppleAvailability()
            if LocalAIRuntimeFactory.supports(model) { await modelManager.restoreDownloads() }
        }
        .alert(item: $modelConfirmation) { request in
            let title: String
            let detail: String
            let action: String
            switch request {
            case .discard:
                title = t("Cancel download?", "取消下载？")
                detail = t("Downloaded parts will be deleted.", "已下载的部分将被删除。")
                action = t("Delete Download", "删除下载")
            case .delete:
                title = t("Delete local model?", "删除本地模型？")
                detail = t("The model can be downloaded again. Your chats and tasks will stay.", "以后可以重新下载模型，对话和任务不受影响。")
                action = t("Delete Model", "删除模型")
            case .replace:
                title = t("Switch model versions?", "更换模型版本？")
                detail = t("The installed version is replaced only after the new download is verified.", "新版下载并验证后才会替换已安装的版本。")
                action = t("Download and Replace", "下载并替换")
            }
            return Alert(title: Text(title), message: Text(detail), primaryButton: .destructive(Text(action)) {
                switch request {
                case .discard: Task { await modelManager.cancelDownload(model.id) }
                case .delete: Task { await modelManager.delete(model.id) }
                case .replace: modelManager.download(downloadTarget)
                }
            }, secondaryButton: .cancel())
        }
        .confirmationDialog(
            t("Clear Download Cache", "清理下载缓存"),
            isPresented: $confirmClearCache,
            titleVisibility: .visible
        ) {
            Button(t("Clear Cache", "清理缓存"), role: .destructive) {
                Task { await modelManager.clearCache() }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(t("Removes incomplete partial download files. Installed models stay intact.",
                   "移除未完成的断点缓存文件，已安装模型不受影响。"))
        }
        .sheet(isPresented: $showsDownloadActivity) {
            NavigationStack {
                if let monitor = modelManager.downloadMonitors[model.id] {
                    DownloadActivityView(monitor: monitor)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(String(localized: "Done")) { showsDownloadActivity = false }
                            }
                        }
                }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $editingProfile) { state in
            iOSExternalAPIEditorSheet(
                existing: state.existing,
                initialKey: state.existing.flatMap { backendStore.apiKey(for: $0.id) } ?? ""
            ) { profile, key, activate in
                backendStore.upsert(profile, apiKey: key)
                if activate { backendStore.select(.externalAPI(profile.id)) }
                editingProfile = nil
            } onCancel: {
                editingProfile = nil
            }
        }
    }

    private var downloadTarget: LocalAIModelManifest {
        modelManager.variants(for: model).first { $0.version == targetVersion } ?? model
    }

    private var localModelSection: some View {
        let supportStatus = LocalAIDeviceSupport.mlxStatus(minimumMemoryGB: model.minimumMemoryGB)
        let supported = LocalAIRuntimeFactory.supports(model)
        let installed = modelManager.installedModels[model.id]
        let state = modelManager.states[model.id] ?? .notInstalled
        return Section {
            backendStatusRow(
                title: installed?.manifest.displayName ?? "Planora Mini",
                subtitle: supported
                    ? (installed == nil ? t("Not installed", "未安装") : t("On device · No key required", "设备端运行 · 无需密钥"))
                    : t("Requires a supported iPhone or iPad with 8 GB of memory.", "需要配备 8 GB 内存的兼容 iPhone 或 iPad。"),
                symbol: "cpu",
                isReady: supported && installed != nil,
                isActive: backendStore.activeBackend == .localMLX
            ) { backendStore.select(.localMLX) }
            hardwareStatusBanner(supportStatus)
            if supported {
                switch state {
                case .downloading(let completed, let total):
                    ProgressView(value: Double(completed), total: Double(max(1, total))) {
                        Text(t("Downloading model", "正在下载模型"))
                    }
                    Button(t("Pause", "暂停"), systemImage: "pause.circle") {
                        Task { await modelManager.pauseDownload(model.id) }
                    }
                    modelDiscardButton
                case .verifying:
                    ProgressView(t("Verifying download…", "正在验证下载…"))
                case .paused:
                    Button(t("Resume Download", "继续下载"), systemImage: "arrow.down.circle") {
                        modelManager.resumeDownload(model.id)
                    }
                    modelDiscardButton
                case .notInstalled, .installed, .updateAvailable, .failed:
                    if case .failed(let error) = state {
                        Text(error).font(.caption).foregroundStyle(.red)
                        Button(t("Retry Download", "重试下载"), systemImage: "arrow.clockwise") {
                            modelManager.resumeDownload(model.id)
                        }
                        modelDiscardButton
                    } else {
                        Picker(t("Version to Download", "下载版本"), selection: $targetVersion) {
                            ForEach(modelManager.variants(for: model), id: \.version) { candidate in
                                Text(candidate.displayName).tag(candidate.version)
                            }
                        }
                        if installed?.manifest.version != downloadTarget.version {
                            let size = ByteCountFormatter.string(fromByteCount: downloadTarget.downloadSize, countStyle: .file)
                            Button(t("Download Model (\(size))", "下载模型（\(size)）"), systemImage: "arrow.down.circle") {
                                if installed == nil { modelManager.download(downloadTarget) }
                                else { modelConfirmation = .replace }
                            }
                        }
                    }
                    if installed != nil {
                        Button(t("Delete Local Model", "删除本地模型"), systemImage: "trash", role: .destructive) {
                            modelConfirmation = .delete
                        }
                    }
                }
                if let error = modelManager.errorMessage {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
                if let monitor = modelManager.downloadMonitors[model.id],
                   monitor.running || !monitor.samples.isEmpty {
                    DownloadRateLabel(monitor: monitor).foregroundStyle(.secondary)
                    Button(t("Download Activity", "下载活动"), systemImage: "chart.xyaxis.line") {
                        showsDownloadActivity = true
                    }
                }
            }
            HStack {
                Text(t("Local Storage", "本地模型占用"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: modelManager.storageUsage.total, countStyle: .file))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                if modelManager.storageUsage.cache > 0 {
                    Button(t("Clear Cache", "清理缓存")) {
                        confirmClearCache = true
                    }
                    .font(.caption)
                    .disabled(modelManager.isRemoving || modelManager.isRefreshing)
                }
            }
        } header: {
            Text(t("Planora On-device Model", "Planora 端侧模型"))
        }
        .disabled(modelManager.isRemoving || modelManager.isRefreshing)
    }

    @ViewBuilder
    private func hardwareStatusBanner(_ status: LocalAIDeviceSupportStatus) -> some View {
        switch status {
        case .supported:
            Label(
                t("Memory: \(String(format: "%.1f", LocalAIDeviceSupport.physicalMemoryGB)) GB · Metal GPU Ready",
                  "设备内存约 \(String(format: "%.1f", LocalAIDeviceSupport.physicalMemoryGB)) GB · 支持端侧 Metal 推理"),
                systemImage: "checkmark.shield.fill"
            )
            .font(.caption)
            .foregroundStyle(.green)
        case .simulator:
            Label(
                t("iOS Simulator detected. Metal MLX requires a physical 8 GB+ iPhone or iPad; Siri AI & APIs work here.",
                  "检测到 iOS 模拟器。Metal MLX 需在 8 GB+ 内存真机运行；模拟器可正常使用 Siri AI 与外部 API。"),
                systemImage: "iphone.slash"
            )
            .font(.caption)
            .foregroundStyle(.orange)
        case .insufficientMemory(let requiredGB, let availableGB):
            Label(
                t("Device has \(String(format: "%.1f", availableGB)) GB RAM; Planora Mini requires \(requiredGB) GB+ (iPhone 15 Pro / 16+ or M-series iPad).",
                  "当前设备内存约 \(String(format: "%.1f", availableGB)) GB，本地运行需 \(requiredGB) GB 及以上内存（如 iPhone 15 Pro / 16 及以上或 M 系列 iPad）。"),
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(.caption)
            .foregroundStyle(.orange)
        }
    }

    private var modelDiscardButton: some View {
        Button(t("Cancel Download…", "取消下载…"), systemImage: "xmark.circle", role: .destructive) {
            modelConfirmation = .discard
        }
    }

    private func backendStatusRow(title: String, subtitle: String, symbol: String, isReady: Bool, isActive: Bool, action: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(isReady ? Color.accentColor : Color.secondary)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Circle().fill(isReady ? Color.green : Color.orange).frame(width: 7, height: 7)
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            if isActive {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.accentColor)
            } else {
                Button(t("Use", "使用"), action: action)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!isReady)
            }
        }
    }

    private func externalRow(_ profile: AIExternalAPIProfile) -> some View {
        let isActive = backendStore.activeBackend == .externalAPI(profile.id)
        let isTesting = testingProfileID == profile.id
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.name).font(.subheadline.weight(.semibold))
                    Text("\(profile.preset.modelTitle(profile.requestModelID)) · \(profile.baseURL)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                if isActive {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.accentColor)
                } else {
                    Button(t("Use", "使用")) {
                        backendStore.select(.externalAPI(profile.id))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            HStack(spacing: 12) {
                Button {
                    testingProfileID = profile.id
                    testResults[profile.id] = nil
                    let key = backendStore.apiKey(for: profile.id)
                    Task {
                        let res = await OpenAICompatibleClient.testConnection(profile: profile, apiKey: key)
                        await MainActor.run {
                            testingProfileID = nil
                            switch res {
                            case .success(let ms): testResults[profile.id] = "✓ \(t("Connected", "连接成功")) (\(ms))"
                            case .failure(let err): testResults[profile.id] = "✕ \(err.localizedDescription)"
                            }
                        }
                    }
                } label: {
                    if isTesting { ProgressView().controlSize(.mini) }
                    else { Text(t("Test", "测试连接")).font(.caption) }
                }
                .disabled(isTesting)

                Button(t("Edit", "编辑")) {
                    editingProfile = EditorState(existing: profile)
                }
                .font(.caption)

                Button(t("Delete", "删除"), role: .destructive) {
                    backendStore.delete(profile.id)
                }
                .font(.caption)
            }
            .buttonStyle(.borderless)
            if let status = testResults[profile.id] {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(status.hasPrefix("✓") ? Color.green : Color.red)
            }
        }
        .padding(.vertical, 2)
    }

}

private struct iOSExternalAPIEditorSheet: View {
    let existing: AIExternalAPIProfile?
    let onSave: (AIExternalAPIProfile, String, Bool) -> Void
    let onCancel: () -> Void

    @State private var preset: AIExternalAPIPreset
    @State private var name: String
    @State private var baseURL: String
    @State private var modelName: String
    @State private var thinking: AIExternalThinking
    @State private var contextWindow: Int?
    @State private var apiKey: String
    @State private var activateOnSave = true
    @State private var testing = false
    @State private var testStatus: String?
    private let t = AILocalized.text

    init(existing: AIExternalAPIProfile?, initialKey: String,
         onSave: @escaping (AIExternalAPIProfile, String, Bool) -> Void,
         onCancel: @escaping () -> Void) {
        self.existing = existing
        self.onSave = onSave
        self.onCancel = onCancel
        let p = existing?.preset ?? .deepSeek
        _preset = State(initialValue: p)
        _name = State(initialValue: existing?.name ?? p.displayName)
        _baseURL = State(initialValue: existing?.baseURL ?? p.defaultBaseURL)
        _modelName = State(initialValue: existing?.requestModelID ?? p.defaultModel)
        _thinking = State(initialValue: existing?.effectiveThinking ?? .off)
        _contextWindow = State(initialValue: existing?.contextWindow)
        _apiKey = State(initialValue: initialKey)
    }

    private var draftProfile: AIExternalAPIProfile {
        AIExternalAPIProfile(
            id: existing?.id ?? UUID(),
            preset: preset,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? preset.displayName : name.trimmingCharacters(in: .whitespacesAndNewlines),
            baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            modelName: modelName.trimmingCharacters(in: .whitespacesAndNewlines),
            usesProxy: false,
            thinking: thinking,
            contextWindow: contextWindow
        )
    }

    private var canSave: Bool {
        OpenAICompatibleClient.endpointURL(baseURL: baseURL) != nil
            && !modelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (!preset.requiresAPIKey || !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(t("Provider Preset", "模型服务预设")) {
                    Picker(t("Provider", "服务商"), selection: $preset) {
                        ForEach(AIExternalAPIPreset.allCases.filter { $0 != .ollama }) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    .onChange(of: preset) { _, newValue in
                        if existing == nil {
                            name = newValue.displayName
                            baseURL = newValue.defaultBaseURL
                            modelName = newValue.defaultModel
                            thinking = .off
                            contextWindow = nil
                        }
                    }
                }
                Section(t("Connection", "接口配置")) {
                    TextField(t("Display Name", "显示名称"), text: $name)
                    TextField(t("Base URL (OpenAI-compatible)", "接口 Base URL"), text: $baseURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    AIExternalModelOptions(profile: draftProfile, modelName: $modelName,
                                           thinking: $thinking, contextWindow: $contextWindow)
                    TextField(t("Model ID", "模型名称 (Model ID)"), text: $modelName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField(t("API Key (stored in Keychain)", "API Key（安全保存至钥匙串）"), text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle(t("Switch to this model after saving", "保存后立即设为当前模型"), isOn: $activateOnSave)
                }
                Section {
                    Button {
                        testing = true
                        testStatus = nil
                        let profile = draftProfile
                        let key = apiKey
                        Task {
                            let res = await OpenAICompatibleClient.testConnection(profile: profile, apiKey: key)
                            await MainActor.run {
                                testing = false
                                switch res {
                                case .success(let ms): testStatus = "✓ \(t("Connection succeeded", "连接测试通过")) (\(ms))"
                                case .failure(let err): testStatus = "✕ \(err.localizedDescription)"
                                }
                            }
                        }
                    } label: {
                        HStack {
                            Text(t("Test Connection", "测试连接"))
                            Spacer()
                            if testing { ProgressView().controlSize(.small) }
                        }
                    }
                    .disabled(!canSave || testing)
                    if let testStatus {
                        Text(testStatus)
                            .font(.caption)
                            .foregroundStyle(testStatus.hasPrefix("✓") ? Color.green : Color.red)
                    }
                }
            }
            .navigationTitle(existing == nil ? t("Import Model API", "导入外部模型 API") : t("Edit Model API", "编辑外部模型 API"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel"), action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(t("Save", "保存")) {
                        onSave(draftProfile, apiKey, activateOnSave)
                    }
                    .disabled(!canSave)
                }
            }
        }
    }
}
#endif

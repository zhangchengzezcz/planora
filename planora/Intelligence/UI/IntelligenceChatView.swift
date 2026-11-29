#if os(macOS)
import SwiftUI
import SwiftData

struct IntelligenceChatView: View {
    var userName: String
    var onClose: (() -> Void)?
    @Query private var tasks: [PlanoraTask]
    @State private var session: AIChatSession
    @State private var draft = ""
    @State private var showsHistory = false
    @State private var showsModels = false
    @FocusState private var inputFocused: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private let t = IntelligenceSettingsView.title
    private var messages: [AIChatMessage] { session.current?.messages ?? [] }
    private var replying: Bool { session.replyingTo != nil && session.replyingTo == session.currentID }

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
                            .frame(maxWidth: 680).padding(20).frame(maxWidth: .infinity)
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
            composer.frame(maxWidth: 680).padding(.horizontal, 14).padding(.bottom, 14).padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .task { await session.load(); if onClose != nil { inputFocused = true } }
        .sheet(isPresented: $showsModels) { IntelligenceModelSheet() }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField(t("Ask Planora", "问问 Planora"), text: $draft, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(1...5).focused($inputFocused)
                .onKeyPress(.return) {
                    guard canSend else { return .ignored }
                    send()
                    return .handled
                }
                .padding(.vertical, 7)
            Button { if replying { session.stop() } else { send() } } label: {
                Image(systemName: replying ? "stop.fill" : "arrow.up")
                    .font(.system(size: 13, weight: .semibold)).frame(width: 28, height: 27)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.circle)
            .disabled(!replying && !canSend)
            .opacity(replying || canSend ? 1 : 0.55)
            .accessibilityLabel(replying ? t("Stop", "停止") : t("Send", "发送"))
        }
        .padding(.leading, 15).padding(.trailing, 7).padding(.vertical, 7)
        .background {
            RoundedRectangle(cornerRadius: 22)
                .fill(reduceTransparency ? Color(nsColor: .controlBackgroundColor) : Color(nsColor: .systemGray).opacity(0.20))
        }
        .glassEffect(reduceTransparency ? .identity : .regular, in: .rect(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(Color.primary.opacity(inputFocused ? 0.30 : 0.18), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var canSend: Bool {
        session.ready && session.replyingTo == nil && draft.utf8.count <= 4_000
            && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send() {
        guard canSend else { return }
        let context = AIContextBuilder.text(tasks: AIPlanningSnapshot.tasks(tasks), now: Date(), calendar: .current)
        session.send(draft, tasks: context)
        draft = ""
        inputFocused = true
    }

    private func bubble(_ message: AIChatMessage) -> some View {
        HStack(alignment: .top, spacing: 8) {
            if message.role == .user { Spacer(minLength: 28) }
            if message.role == .assistant {
                Image(systemName: "sparkles").foregroundStyle(.tint).accessibilityHidden(true)
            }
            Text(message.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, message.role == .user ? 12 : 0)
                .padding(.vertical, message.role == .user ? 8 : 0)
                .background(message.role == .user ? Color.accentColor.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 8))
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

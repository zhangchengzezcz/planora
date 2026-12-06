#if os(macOS)
import AppKit
import Foundation
import ImageIO
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

enum WritingFrameFilter: String, CaseIterable, Identifiable {
    case all
    case selected
    case excluded

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: WritingProcessController.localized("All", "全部")
        case .selected: WritingProcessController.localized("Selected", "已选")
        case .excluded: WritingProcessController.localized("Excluded", "未选")
        }
    }
}

private final class WritingThumbnailCache: @unchecked Sendable {
    static let shared = WritingThumbnailCache()
    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 400
    }

    func thumbnail(for url: URL, maxPixelSize: Int = 560) async -> NSImage? {
        let key = "\(url.path)#\(maxPixelSize)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let image: NSImage? = await Task.detached(priority: .utility) {
            let options: [CFString: Any] = [
                kCGImageSourceShouldCache: false
            ]
            guard let source = CGImageSourceCreateWithURL(url as CFURL, options as CFDictionary) else {
                return nil
            }
            let thumbOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]
            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
                return nil
            }
            return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        }.value

        if let image {
            cache.setObject(image, forKey: key)
        }
        return image
    }

    func fullImage(for url: URL) async -> NSImage? {
        await Task.detached(priority: .userInitiated) {
            NSImage(contentsOf: url)
        }.value
    }
}

struct MacWritingProcessView: View {
    @Environment(\.planoraAppearance) private var appearance
    @Bindable private var controller = WritingProcessController.shared
    @Query(
        filter: #Predicate<PlanoraTask> { $0.deletedDate == nil && $0.archivedDate == nil },
        sort: \PlanoraTask.createdDate,
        order: .reverse
    ) private var activeTasks: [PlanoraTask]

    @State private var filter: WritingFrameFilter = .all
    @State private var isShowingNewProject = false
    @State private var renamingProject: WritingProject?
    @State private var projectToDelete: WritingProject?
    @State private var previewFrameID: UUID?
    @State private var isShowingVideoExport = false
    @State private var isShowingStoryboardExport = false
    @State private var frameToDelete: WritingFrame?
    @State private var isConfirmingDeleteExcluded = false
    @State private var pendingConsentProjectID: UUID?
    @State private var appUsageDecisionMadeProjectIDs: Set<UUID> = []

    private let gridColumns = [
        GridItem(.adaptive(minimum: 205, maximum: 260), spacing: 14, alignment: .top)
    ]

    private func t(_ en: String, _ zh: String) -> String {
        WritingProcessController.localized(en, zh)
    }

    var body: some View {
        HStack(spacing: 0) {
            projectsSidebar
                .frame(width: 256)

            Divider()

            detailWorkspace
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(appearance.rainyGlass.isActiveToday ? Color.clear : Color(nsColor: .windowBackgroundColor))
        .task {
            await controller.refreshDisplays()
        }
        .sheet(isPresented: $isShowingNewProject) {
            NewWritingProjectSheet(tasks: activeTasks) { title, task, interval in
                _ = controller.createProject(
                    title: title,
                    linkedTaskID: task?.id,
                    linkedTaskTitle: task?.title,
                    intervalSeconds: interval
                )
            }
        }
        .sheet(item: $renamingProject) { project in
            RenameWritingProjectSheet(project: project) { newTitle in
                controller.renameProject(id: project.id, newTitle: newTitle)
            }
        }
        .sheet(isPresented: Binding(
            get: { previewFrameID != nil },
            set: { if !$0 { previewFrameID = nil } }
        )) {
            if let project = controller.activeProject, let frameID = previewFrameID {
                WritingFrameLightboxSheet(
                    project: project,
                    selectedFrameID: $previewFrameID,
                    storage: controller.storage,
                    onToggleInclude: { id in controller.toggleFrameIncluded(projectID: project.id, frameID: id) },
                    onSaveNote: { id, note in controller.updateFrameNote(projectID: project.id, frameID: id, note: note) },
                    onDelete: { id in controller.deleteFrame(projectID: project.id, frameID: id) }
                )
            }
        }
        .sheet(isPresented: $isShowingVideoExport) {
            if let project = controller.activeProject {
                WritingVideoExportSheet(project: project, storage: controller.storage)
            }
        }
        .sheet(isPresented: $isShowingStoryboardExport) {
            if let project = controller.activeProject {
                WritingStoryboardExportSheet(project: project, storage: controller.storage)
            }
        }
        .alert(
            t("Delete Writing Project?", "删除写作项目？"),
            isPresented: Binding(
                get: { projectToDelete != nil },
                set: { if !$0 { projectToDelete = nil } }
            ),
            presenting: projectToDelete
        ) { project in
            Button(t("Delete", "删除"), role: .destructive) {
                controller.deleteProject(id: project.id)
                projectToDelete = nil
            }
            Button(t("Cancel", "取消"), role: .cancel) {
                projectToDelete = nil
            }
        } message: { project in
            Text(t(
                "This will permanently delete \"\(project.title)\" and all \(project.frames.count) captured screenshots.",
                "将永久删除「\(project.title)」及其全部 \(project.frames.count) 张写作截图。"
            ))
        }
        .alert(
            t("Delete Screenshot?", "确认删除截图？"),
            isPresented: Binding(
                get: { frameToDelete != nil },
                set: { if !$0 { frameToDelete = nil } }
            ),
            presenting: frameToDelete
        ) { frame in
            Button(t("Delete", "删除"), role: .destructive) {
                if let projectID = controller.activeProject?.id {
                    controller.deleteFrame(projectID: projectID, frameID: frame.id)
                }
                frameToDelete = nil
            }
            Button(t("Cancel", "取消"), role: .cancel) {
                frameToDelete = nil
            }
        } message: { _ in
            Text(t(
                "The image file will be permanently removed, but its timestamp will remain recorded in the exported Storyboard audit trail.",
                "删除后图片文件将从本地移除，但该截图的拍摄时间点仍会被保留并记录在导出的 Storyboard 审计说明中。"
            ))
        }
        .alert(
            t("Delete All Excluded Screenshots?", "删除全部未选截图？"),
            isPresented: $isConfirmingDeleteExcluded
        ) {
            Button(t("Delete Excluded", "确认删除"), role: .destructive) {
                if let projectID = controller.activeProject?.id {
                    _ = controller.deleteExcludedFrames(projectID: projectID)
                }
            }
            Button(t("Cancel", "取消"), role: .cancel) {}
        } message: {
            Text(t(
                "Excluded image files will be permanently removed, but their timestamps will remain recorded in the exported Storyboard audit trail.",
                "删除后这些未选图片文件将从本地移除，但它们的拍摄时间点仍会被保留并记录在导出的 Storyboard 审计说明中。"
            ))
        }
        .alert(
            t("Track Foreground App Usage & Time?", "开启应用使用时长统计？"),
            isPresented: Binding(
                get: { pendingConsentProjectID != nil },
                set: { if !$0 { pendingConsentProjectID = nil } }
            ),
            presenting: pendingConsentProjectID
        ) { projectID in
            Button(t("Agree & Start Recording", "同意并开始录屏")) {
                appUsageDecisionMadeProjectIDs.insert(projectID)
                controller.setAppUsageConsent(projectID: projectID, authorized: true)
                pendingConsentProjectID = nil
                Task { await controller.startRecording(projectID: projectID) }
            }
            Button(t("Record Without App Tracking", "仅录屏（不记录应用时长）")) {
                appUsageDecisionMadeProjectIDs.insert(projectID)
                controller.setAppUsageConsent(projectID: projectID, authorized: false)
                pendingConsentProjectID = nil
                Task { await controller.startRecording(projectID: projectID) }
            }
            Button(t("Cancel", "取消"), role: .cancel) {
                pendingConsentProjectID = nil
            }
        } message: { _ in
            Text(t(
                "When enabled, Planora records only the active foreground application name and duration while EE recording is running (never window text or typed characters), and prints the breakdown on page 1 of your Storyboard. Keyboard and mouse counts stay recorded.",
                "开启后，EE 录屏期间将记录前台使用的应用名称与停留时长（不读取窗口文本或输入内容），并在导出的 Storyboard 开头自动统计展示；键盘与鼠标统计也会同步保留。请确认是否同意开启？"
            ))
        }
    }

    // MARK: - Left Pane: Projects List

    private var projectsSidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t("Writing Projects", "写作项目"))
                        .font(.headline)
                    Text(t("EE & Essay Process Proof", "EE / 论文创作过程留痕"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    isShowingNewProject = true
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .help(t("New Writing Project", "新建写作项目"))
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)

            if controller.projects.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "doc.text.image")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                    Text(t("No projects yet", "暂无写作项目"))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Button(t("New Project", "新建项目")) {
                        isShowingNewProject = true
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .padding()
            } else {
                List(selection: Binding(
                    get: { controller.activeProject?.id },
                    set: { id in
                        if let id { controller.activeProjectID = id }
                    }
                )) {
                    ForEach(controller.projects) { project in
                        projectRow(project)
                            .tag(project.id)
                            .contextMenu {
                                Button(t("Rename", "重命名")) { renamingProject = project }
                                Divider()
                                Button(t("Delete", "删除"), role: .destructive) { projectToDelete = project }
                            }
                    }
                }
                .listStyle(.sidebar)
                .scrollContentBackground(appearance.rainyGlass.isActiveToday ? .hidden : .automatic)
            }
        }
        .background {
            if appearance.rainyGlass.isActiveToday {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .opacity(0.44)
            }
        }
    }

    private func projectRow(_ project: WritingProject) -> some View {
        let isRecordingThis = controller.recordingState == .recording(projectID: project.id)
        let isPausedThis = controller.recordingState == .paused(projectID: project.id)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if isRecordingThis {
                    Circle().fill(.red).frame(width: 8, height: 8)
                } else if isPausedThis {
                    Circle().fill(.orange).frame(width: 8, height: 8)
                }
                Text(project.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            if let taskTitle = project.linkedTaskTitle, !taskTitle.isEmpty {
                Text(taskTitle)
                    .font(.caption2)
                    .foregroundStyle(Color.accentColor)
                    .lineLimit(1)
            }
            HStack(spacing: 8) {
                Text(t("\(project.frames.count) shots", "\(project.frames.count) 张"))
                Text("·")
                Text("\(project.intervalSeconds)s")
                if project.totalActiveSeconds > 0 {
                    Text("·")
                    Text(formatCompactDuration(project.totalActiveSeconds))
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
    }

    // MARK: - Right Pane: Project Detail

    @ViewBuilder
    private var detailWorkspace: some View {
        if let project = controller.activeProject {
            let sorted = project.sortedFrames
            let indexMap = Dictionary(uniqueKeysWithValues: sorted.enumerated().map { ($0.element.id, $0.offset + 1) })
            let visibleFrames: [WritingFrame] = switch filter {
            case .all: sorted
            case .selected: sorted.filter(\.isIncluded)
            case .excluded: sorted.filter { !$0.isIncluded }
            }

            VStack(spacing: 0) {
                recordingControlHeader(for: project)
                Divider()
                selectionActionBar(for: project)
                Divider()

                if visibleFrames.isEmpty {
                    emptyFramesView(project: project)
                } else {
                    ScrollView {
                        LazyVGrid(columns: gridColumns, spacing: 14) {
                            ForEach(visibleFrames) { frame in
                                WritingFrameCard(
                                    frame: frame,
                                    sequenceNumber: indexMap[frame.id] ?? 1,
                                    imageURL: controller.storage.frameURL(projectID: project.id, fileName: frame.fileName),
                                    onOpenPreview: { previewFrameID = frame.id },
                                    onToggleInclude: {
                                        controller.toggleFrameIncluded(projectID: project.id, frameID: frame.id)
                                    },
                                    onDelete: {
                                        frameToDelete = frame
                                    }
                                )
                            }
                        }
                        .padding(18)
                    }
                }
            }
        } else {
            VStack(spacing: 14) {
                Image(systemName: "record.circle")
                    .font(.system(size: 40))
                    .foregroundStyle(Color.accentColor)
                Text(t("EE Writing Process Recorder", "EE 写作过程录屏取证"))
                    .font(.title2.weight(.bold))
                Text(t(
                    "Capture full-screen snapshots automatically every minute, select the clearest frames, and export an H.265 timelapse video or A4 Storyboard for school review.",
                    "全自动定时采集完整屏幕画面（不仅限于 Word），支持筛选截图并导出小体积高清 H.265 过程视频或 A4 Storyboard，用于 IB EE 等写作真实性核查。"
                ))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
                Button(t("Create First Writing Project", "创建第一个写作项目")) {
                    isShowingNewProject = true
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
        }
    }

    private func recordingControlHeader(for project: WritingProject) -> some View {
        let isRecordingThis = controller.recordingState == .recording(projectID: project.id)
        let isPausedThis = controller.recordingState == .paused(projectID: project.id)
        let isOtherActive = controller.recordingState.isActive && controller.recordingState.projectID != project.id

        return VStack(alignment: .leading, spacing: 12) {
            if !controller.hasScreenPermission {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t("Screen Recording Permission Required", "需要授予「屏幕录制」权限"))
                            .font(.subheadline.weight(.semibold))
                        Text(t(
                            "Grant access to capture Word, browsers, and PDFs. Upgrading from older builds? Tap Reset Legacy Entry once; future updates keep permission.",
                            "授权后可录制全屏（含 Word、浏览器、PDF）。从旧版升级若开关无效请点「重置旧授权」一次，此后更新不再重置。"
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(t("Authorize", "请求授权")) {
                        Task {
                            _ = controller.requestPermission()
                            await controller.refreshPermissionLive()
                            if !controller.hasScreenPermission {
                                controller.openScreenRecordingSettings()
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    Button(t("Reset Legacy Entry", "重置旧授权")) {
                        controller.resetStaleScreenPermissionAndRequest()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button(t("Refresh", "刷新状态")) {
                        Task { await controller.refreshPermissionLive() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(10)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            if !controller.hasInputPermission {
                HStack(spacing: 12) {
                    Image(systemName: "keyboard")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t("Input Monitoring Permission Recommended", "建议授予「输入监控」权限"))
                            .font(.subheadline.weight(.semibold))
                        Text(t(
                            "Allow global keystroke counting across Word and browsers (counts only, never logs typed text). Mouse activity is always recorded.",
                            "授权后可统计 Word 与浏览器内键盘敲击次数（仅计数）；如旧版授权失效可点「重置旧授权」。"
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(t("Authorize", "请求授权")) {
                        if !controller.requestInputPermission() {
                            controller.openInputMonitoringSettings()
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button(t("Reset Legacy Entry", "重置旧授权")) {
                        controller.resetStaleInputPermissionAndRequest()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(10)
                .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            if let error = controller.lastError, !error.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill").foregroundStyle(.red)
                    Text(error).font(.caption).foregroundStyle(.red)
                    Spacer()
                    Button(t("Dismiss", "关闭")) { controller.lastError = nil }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(project.title)
                            .font(.title2.weight(.bold))
                            .lineLimit(1)
                        if let taskTitle = project.linkedTaskTitle, !taskTitle.isEmpty {
                            Label(taskTitle, systemImage: "link")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.12), in: Capsule())
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    HStack(spacing: 10) {
                        Text(t(
                            "Active time: \(formatCompactDuration(project.totalActiveSeconds + (isRecordingThis ? controller.sessionElapsedSeconds : 0)))",
                            "累计写作时长：\(formatCompactDuration(project.totalActiveSeconds + (isRecordingThis ? controller.sessionElapsedSeconds : 0)))"
                        ))
                        Text("·")
                        Text(t(
                            "Disk size: \(ByteCountFormatter.string(fromByteCount: project.totalBytes, countStyle: .file))",
                            "占用空间：\(ByteCountFormatter.string(fromByteCount: project.totalBytes, countStyle: .file))"
                        ))
                        if let last = controller.lastCaptureDate, isRecordingThis || isPausedThis {
                            Text("·")
                            Text(t("Last shot: ", "最近采集：") + last.formatted(date: .omitted, time: .standard))
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    let isChinese = WritingProcessController.localized("en", "zh") == "zh"
                    let appUsageText = project.formattedAppUsageSummary(
                        isChinese: isChinese,
                        extraAppUsage: isRecordingThis ? controller.sessionAppUsageSeconds : [:],
                        includePrefix: true
                    )
                    if !appUsageText.isEmpty || (isRecordingThis && project.appUsageTrackingAuthorized) {
                        Text(appUsageText.isEmpty
                            ? t("App Usage & Time: Recording active window…", "应用使用时长：正在统计前台应用时长…")
                            : appUsageText)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.primary.opacity(0.85))
                            .lineLimit(1)
                    }

                    if project.hasInputStats || isRecordingThis || isPausedThis {
                        let telemetryText = project.formattedInputStats(
                            isChinese: isChinese,
                            extraKeyPresses: isRecordingThis ? controller.sessionKeyPresses : 0,
                            extraMouseClicks: isRecordingThis ? controller.sessionMouseClicks : 0,
                            extraMouseScrolls: isRecordingThis ? controller.sessionMouseScrolls : 0,
                            extraMouseDistancePx: isRecordingThis ? controller.sessionMouseDistancePx : 0,
                            extraTrackedSeconds: isRecordingThis ? controller.sessionElapsedSeconds : 0,
                            keyboardAuthorizedOverride: isRecordingThis ? (controller.hasInputPermission || project.keyboardTelemetryAuthorized || project.inputKeyPresses > 0 || controller.sessionKeyPresses > 0) : nil,
                            includePrefix: false
                        )
                        Text(telemetryText)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                if isRecordingThis {
                    HStack(spacing: 6) {
                        Circle().fill(.red).frame(width: 8, height: 8)
                        Text(controller.isScreenLockedOrAsleep
                            ? t("Screen locked — waiting", "锁屏中 — 暂停抓拍")
                            : t("Next shot in \(controller.secondsUntilNextCapture)s", "距下次截屏 \(controller.secondsUntilNextCapture)s"))
                            .font(.caption.monospacedDigit().weight(.semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.red.opacity(0.12), in: Capsule())
                } else if isPausedThis {
                    HStack(spacing: 6) {
                        Circle().fill(.orange).frame(width: 8, height: 8)
                        Text(t("Paused", "已暂停"))
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.orange.opacity(0.14), in: Capsule())
                }
            }

            HStack(spacing: 10) {
                if !controller.availableDisplays.isEmpty {
                    Picker(t("Display", "显示器"), selection: Binding(
                        get: { controller.selectedDisplayID ?? controller.availableDisplays.first?.id ?? 0 },
                        set: { controller.selectedDisplayID = $0 }
                    )) {
                        ForEach(controller.availableDisplays) { display in
                            Text("\(display.name) (\(display.pixelWidth)×\(display.pixelHeight))")
                                .tag(display.id)
                        }
                    }
                    .frame(maxWidth: 250)
                }

                Picker(t("Interval", "间隔"), selection: Binding(
                    get: { project.intervalSeconds },
                    set: { controller.updateInterval(projectID: project.id, intervalSeconds: $0) }
                )) {
                    ForEach(WritingProject.allowedIntervals, id: \.self) { sec in
                        Text(intervalLabel(sec)).tag(sec)
                    }
                }
                .frame(maxWidth: 165)

                Spacer()

                Button {
                    Task { await controller.captureNow(projectID: project.id) }
                } label: {
                    Label(t("Capture Now", "立即补拍"), systemImage: "camera")
                }
                .buttonStyle(.bordered)
                .disabled(controller.isCapturingFrame)

                if isRecordingThis {
                    Button {
                        controller.pauseRecording()
                    } label: {
                        Label(t("Pause", "暂停"), systemImage: "pause.fill")
                    }
                    .buttonStyle(.bordered)

                    Button {
                        controller.stopRecording()
                    } label: {
                        Label(t("Stop", "结束录制"), systemImage: "stop.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                } else if isPausedThis {
                    Button {
                        controller.resumeRecording()
                    } label: {
                        Label(t("Resume", "继续录制"), systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        controller.stopRecording()
                    } label: {
                        Label(t("Stop", "结束录制"), systemImage: "stop.fill")
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        if project.appUsageTrackingAuthorized || appUsageDecisionMadeProjectIDs.contains(project.id) {
                            Task { await controller.startRecording(projectID: project.id) }
                        } else {
                            pendingConsentProjectID = project.id
                        }
                    } label: {
                        Label(
                            isOtherActive ? t("Switch & Record", "切换并开始录制") : t("Start Recording", "开始录屏采集"),
                            systemImage: "record.circle"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private func selectionActionBar(for project: WritingProject) -> some View {
        let selectedCount = project.selectedFrames.count
        let totalCount = project.frames.count
        let excludedCount = totalCount - selectedCount

        return HStack(spacing: 10) {
            Picker("", selection: $filter) {
                ForEach(WritingFrameFilter.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 210)

            Text(t("Selected \(selectedCount) / \(totalCount)", "已选 \(selectedCount) / 共 \(totalCount) 张"))
                .font(.caption.monospacedDigit().weight(.medium))
                .foregroundStyle(.secondary)

            Button(t("Select All", "全选")) { controller.selectAllFrames(projectID: project.id) }
                .buttonStyle(.borderless)
                .disabled(selectedCount == totalCount)

            Button(t("Deselect", "全不选")) { controller.deselectAllFrames(projectID: project.id) }
                .buttonStyle(.borderless)
                .disabled(selectedCount == 0)

            Button(t("Invert", "反选")) { controller.invertFrameSelection(projectID: project.id) }
                .buttonStyle(.borderless)
                .disabled(totalCount == 0)

            if excludedCount > 0 {
                Button(t("Delete Excluded (\(excludedCount))", "删除未选 (\(excludedCount))")) {
                    isConfirmingDeleteExcluded = true
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.red)
            }

            Spacer()

            Button {
                controller.flushActiveSessionMetrics()
                isShowingStoryboardExport = true
            } label: {
                Label(t("Generate Storyboard", "生成 Storyboard"), systemImage: "rectangle.grid.3x2")
            }
            .buttonStyle(.bordered)
            .disabled(selectedCount == 0)

            Button {
                isShowingVideoExport = true
            } label: {
                Label(t("Generate H.265 Video", "生成 H.265 视频"), systemImage: "film")
            }
            .buttonStyle(.borderedProminent)
            .disabled(selectedCount == 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }

    private func emptyFramesView(project: WritingProject) -> some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 32))
                .foregroundStyle(.secondary)
            Text(
                project.frames.isEmpty
                    ? t("No screenshots captured yet", "还没有采集到截图")
                    : t("No screenshots match this filter", "当前筛选条件下没有截图")
            )
            .font(.headline)
            .foregroundStyle(.secondary)
            if project.frames.isEmpty {
                Text(t(
                    "Click \"Start Recording\" to automatically capture your entire display every \(project.intervalSeconds) seconds while writing.",
                    "点击上方「开始录屏采集」，将在后台每 \(project.intervalSeconds) 秒自动截取完整屏幕（默认 1 分钟 1 张）。"
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func intervalLabel(_ seconds: Int) -> String {
        if seconds < 60 {
            return t("Every \(seconds)s", "每 \(seconds) 秒")
        }
        let mins = seconds / 60
        return t("Every \(mins) min", "每 \(mins) 分钟")
    }

    private func formatCompactDuration(_ seconds: Int) -> String {
        let mins = seconds / 60
        let hrs = mins / 60
        let remMins = mins % 60
        let remSecs = seconds % 60
        if hrs > 0 { return "\(hrs)h \(remMins)m" }
        if mins > 0 { return "\(mins)m \(remSecs)s" }
        return "\(remSecs)s"
    }
}

private struct WritingFrameCard: View {
    let frame: WritingFrame
    let sequenceNumber: Int
    let imageURL: URL
    let onOpenPreview: () -> Void
    let onToggleInclude: () -> Void
    let onDelete: () -> Void

    @State private var thumbnail: NSImage?

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(Color.black.opacity(0.08))
                    .aspectRatio(16.0 / 10.0, contentMode: .fit)
                    .overlay {
                        if let thumbnail {
                            Image(nsImage: thumbnail)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                        } else {
                            ProgressView().controlSize(.small)
                        }
                    }
                    .opacity(frame.isIncluded ? 1.0 : 0.45)
                    .onTapGesture(perform: onOpenPreview)

                HStack(spacing: 6) {
                    Text(String(format: "#%02d", sequenceNumber))
                        .font(.caption2.monospacedDigit().weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.68), in: Capsule())

                    if !frame.isIncluded {
                        Text(WritingProcessController.localized("Excluded", "未选"))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.72), in: Capsule())
                    }

                    Spacer()

                    Button(action: onToggleInclude) {
                        ZStack {
                            if frame.isIncluded {
                                Circle()
                                    .fill(Color.accentColor)
                                Circle()
                                    .strokeBorder(Color.white, lineWidth: 1.5)
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                            } else {
                                Circle()
                                    .fill(Color.black.opacity(0.45))
                                Circle()
                                    .strokeBorder(Color.white.opacity(0.95), lineWidth: 2)
                            }
                        }
                        .frame(width: 22, height: 22)
                        .shadow(color: Color.black.opacity(0.28), radius: 2, y: 1)
                    }
                    .buttonStyle(.plain)
                }
                .padding(7)
            }

            HStack(spacing: 6) {
                Text(Self.timeFormatter.string(from: frame.capturedAt))
                    .font(.caption.monospacedDigit().weight(.medium))
                Spacer()
                Text("\(frame.width)×\(frame.height)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                .help(WritingProcessController.localized("Delete Frame", "删除此截图"))
            }

            if !frame.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(frame.note)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(frame.isIncluded ? Color.accentColor.opacity(0.7) : Color.secondary.opacity(0.18), lineWidth: frame.isIncluded ? 1.5 : 1)
        )
        .contextMenu {
            Button(WritingProcessController.localized("Inspect Full Size", "查看大图")) { onOpenPreview() }
            Button(frame.isIncluded
                ? WritingProcessController.localized("Exclude from Export", "取消选中")
                : WritingProcessController.localized("Include in Export", "选入导出")) {
                onToggleInclude()
            }
            Divider()
            Button(WritingProcessController.localized("Delete Frame", "删除此截图"), role: .destructive, action: onDelete)
        }
        .task(id: frame.id) {
            thumbnail = await WritingThumbnailCache.shared.thumbnail(for: imageURL)
        }
    }
}

private struct WritingFrameLightboxSheet: View {
    let project: WritingProject
    @Binding var selectedFrameID: UUID?
    let storage: WritingProcessStorage
    let onToggleInclude: (UUID) -> Void
    let onSaveNote: (UUID, String) -> Void
    let onDelete: (UUID) -> Void

    @State private var fullImage: NSImage?
    @State private var noteDraft: String = ""
    @State private var isConfirmingDelete = false

    private var frames: [WritingFrame] { project.sortedFrames }
    private var currentIndex: Int? { frames.firstIndex { $0.id == selectedFrameID } }
    private var currentFrame: WritingFrame? { currentIndex.map { frames[$0] } }

    var body: some View {
        VStack(spacing: 12) {
            if let frame = currentFrame, let index = currentIndex {
                HStack {
                    Text(String(format: "#%02d / %d", index + 1, frames.count))
                        .font(.headline.monospacedDigit())
                    Text("·")
                    Text(frame.capturedAt.formatted(date: .abbreviated, time: .standard))
                        .foregroundStyle(.secondary)
                    Text("(\(frame.width)×\(frame.height), \(ByteCountFormatter.string(fromByteCount: frame.byteSize, countStyle: .file)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()

                    Button {
                        if index > 0 { selectedFrameID = frames[index - 1].id }
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .disabled(index == 0)

                    Button {
                        if index + 1 < frames.count { selectedFrameID = frames[index + 1].id }
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .disabled(index + 1 >= frames.count)

                    Button(WritingProcessController.localized("Done", "完成")) {
                        selectedFrameID = nil
                    }
                    .buttonStyle(.borderedProminent)
                }

                Rectangle()
                    .fill(Color.black.opacity(0.9))
                    .overlay {
                        if let fullImage {
                            Image(nsImage: fullImage)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .padding(6)
                        } else {
                            ProgressView()
                        }
                    }
                    .frame(minHeight: 420)

                HStack(spacing: 12) {
                    Toggle(WritingProcessController.localized("Include in Video & Storyboard", "加入导出清单"), isOn: Binding(
                        get: { frame.isIncluded },
                        set: { _ in onToggleInclude(frame.id) }
                    ))

                    TextField(WritingProcessController.localized("Optional milestone note (e.g. Outline, Draft Ch.2)...", "可选备注（如：列大纲、正文第二段、添加引用）..."), text: $noteDraft)
                        .textFieldStyle(.roundedBorder)

                    Button(WritingProcessController.localized("Save Note", "保存备注")) {
                        onSaveNote(frame.id, noteDraft)
                    }
                    .buttonStyle(.bordered)

                    Button(WritingProcessController.localized("Delete", "删除"), role: .destructive) {
                        isConfirmingDelete = true
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                }
            }
        }
        .padding(18)
        .frame(minWidth: 820, minHeight: 580)
        .alert(
            WritingProcessController.localized("Delete Screenshot?", "确认删除截图？"),
            isPresented: $isConfirmingDelete
        ) {
            Button(WritingProcessController.localized("Delete", "删除"), role: .destructive) {
                if let frame = currentFrame, let index = currentIndex {
                    let nextID: UUID? = index + 1 < frames.count
                        ? frames[index + 1].id
                        : (index > 0 ? frames[index - 1].id : nil)
                    onDelete(frame.id)
                    selectedFrameID = nextID
                }
            }
            Button(WritingProcessController.localized("Cancel", "取消"), role: .cancel) {}
        } message: {
            Text(WritingProcessController.localized(
                "The image file will be permanently removed, but its timestamp will remain recorded in the exported Storyboard audit trail.",
                "删除后图片文件将从本地移除，但该截图的拍摄时间点仍会被保留并记录在导出的 Storyboard 审计说明中。"
            ))
        }
        .onAppear {
            noteDraft = currentFrame?.note ?? ""
        }
        .task(id: selectedFrameID) {
            fullImage = nil
            guard let frame = currentFrame else { return }
            noteDraft = frame.note
            let url = storage.frameURL(projectID: project.id, fileName: frame.fileName)
            fullImage = await WritingThumbnailCache.shared.fullImage(for: url)
        }
    }
}

private struct NewWritingProjectSheet: View {
    let tasks: [PlanoraTask]
    let onCreate: (String, PlanoraTask?, Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String = ""
    @State private var selectedTaskID: UUID?
    @State private var intervalSeconds: Int = 60

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(WritingProcessController.localized("New Writing Project", "新建写作项目"))
                .font(.title3.weight(.bold))

            TextField(WritingProcessController.localized("Project Title (e.g. IB Extended Essay — Physics)", "项目名称（例如：IB EE 物理论文过程记录）"), text: $title)
                .textFieldStyle(.roundedBorder)

            Picker(WritingProcessController.localized("Link to Task (Optional)", "关联任务（可选）"), selection: $selectedTaskID) {
                Text(WritingProcessController.localized("None", "不关联任务")).tag(UUID?.none)
                ForEach(tasks.prefix(40)) { task in
                    Text(task.subject.isEmpty ? task.title : "[\(task.subject)] \(task.title)")
                        .tag(UUID?.some(task.id))
                }
            }

            Picker(WritingProcessController.localized("Capture Interval", "截屏频率"), selection: $intervalSeconds) {
                Text(WritingProcessController.localized("Every 30 seconds", "每 30 秒")).tag(30)
                Text(WritingProcessController.localized("Every 1 minute (Recommended)", "每 1 分钟（推荐）")).tag(60)
                Text(WritingProcessController.localized("Every 2 minutes", "每 2 分钟")).tag(120)
                Text(WritingProcessController.localized("Every 5 minutes", "每 5 分钟")).tag(300)
            }

            HStack {
                Spacer()
                Button(WritingProcessController.localized("Cancel", "取消")) { dismiss() }
                Button(WritingProcessController.localized("Create", "创建")) {
                    let task = tasks.first { $0.id == selectedTaskID }
                    onCreate(title, task, intervalSeconds)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}

private struct RenameWritingProjectSheet: View {
    let project: WritingProject
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(WritingProcessController.localized("Rename Project", "重命名写作项目"))
                .font(.headline)
            TextField("", text: $title)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button(WritingProcessController.localized("Cancel", "取消")) { dismiss() }
                Button(WritingProcessController.localized("Save", "保存")) {
                    onSave(title)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear { title = project.title }
    }
}

private struct WritingVideoExportSheet: View {
    let project: WritingProject
    let storage: WritingProcessStorage

    @Environment(\.dismiss) private var dismiss
    @State private var options = WritingVideoExportOptions()
    @State private var isExporting = false
    @State private var progress: Double = 0
    @State private var result: WritingVideoExportResult?
    @State private var errorMessage: String?

    private var selectedFrames: [WritingFrame] { project.selectedFrames }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(WritingProcessController.localized("Export H.265 Writing Video", "导出 H.265 写作过程视频"))
                .font(.title3.weight(.bold))

            Text(WritingProcessController.localized(
                "Using HEVC (H.265) keeps file size compact while preserving crisp, readable text across \(selectedFrames.count) selected screenshots.",
                "使用 H.265 (HEVC) 编码在大幅压缩体积的同时保持屏幕文字清晰可读，本次将导出已勾选的 \(selectedFrames.count) 张截图。"
            ))
            .font(.callout)
            .foregroundStyle(.secondary)

            Picker(WritingProcessController.localized("Duration per frame", "每张持续时长"), selection: $options.secondsPerFrame) {
                ForEach(WritingVideoExportOptions.allowedSecondsPerFrame, id: \.self) { sec in
                    Text("\(sec, specifier: "%.1f")s").tag(sec)
                }
            }

            Picker(WritingProcessController.localized("Resolution", "输出分辨率"), selection: $options.resolution) {
                ForEach(WritingVideoResolution.allCases) { res in
                    Text(res.label).tag(res)
                }
            }

            Toggle(
                WritingProcessController.localized("Show timestamp & frame index watermark", "在右下角显示时间戳与序号水印"),
                isOn: $options.showTimestampWatermark
            )

            let estimatedDuration = Double(selectedFrames.count) * options.secondsPerFrame
            Text(WritingProcessController.localized(
                "Estimated duration: \(estimatedDuration.formatted(.number.precision(.fractionLength(1)))) seconds",
                "预计成片时长：\(estimatedDuration.formatted(.number.precision(.fractionLength(1)))) 秒"
            ))
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)

            if isExporting {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: progress)
                    Text(WritingProcessController.localized(
                        "Encoding H.265 video… \(Int((progress * 100).rounded()))%",
                        "正在编码 H.265 视频… \(Int((progress * 100).rounded()))%"
                    ))
                    .font(.caption.monospacedDigit())
                }
            }

            if let errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(.red)
            }

            if let result {
                VStack(alignment: .leading, spacing: 6) {
                    Label(WritingProcessController.localized("H.265 Video Exported", "H.265 视频导出成功"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.subheadline.weight(.semibold))
                    Text("\(result.url.lastPathComponent) · \(ByteCountFormatter.string(fromByteCount: result.byteSize, countStyle: .file)) · \(result.codec)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack {
                        Button(WritingProcessController.localized("Reveal in Finder", "在访达中显示")) {
                            NSWorkspace.shared.activateFileViewerSelecting([result.url])
                        }
                        Button(WritingProcessController.localized("Open Video", "打开视频")) {
                            NSWorkspace.shared.open(result.url)
                        }
                    }
                    .padding(.top, 2)
                }
                .padding(10)
                .background(Color.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            HStack {
                Spacer()
                Button(WritingProcessController.localized("Close", "关闭")) { dismiss() }
                    .disabled(isExporting)
                Button(WritingProcessController.localized("Choose Save Location & Export", "选择保存位置并导出")) {
                    chooseAndExport()
                }
                .buttonStyle(.borderedProminent)
                .disabled(isExporting || selectedFrames.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func chooseAndExport() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = "\(sanitizedFileStem(project.title))-H265.mp4"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        isExporting = true
        progress = 0
        errorMessage = nil
        result = nil
        let framesSnapshot = selectedFrames
        let projectSnapshot = project
        let optionsSnapshot = options
        let storageSnapshot = storage

        Task {
            do {
                let exported = try await Task.detached(priority: .userInitiated) {
                    try await WritingProcessExporter.exportHEVCVideo(
                        project: projectSnapshot,
                        frames: framesSnapshot,
                        storage: storageSnapshot,
                        options: optionsSnapshot,
                        outputURL: url
                    ) { fraction in
                        Task { @MainActor in
                            progress = fraction
                        }
                    }
                }.value
                result = exported
            } catch {
                errorMessage = error.localizedDescription
            }
            isExporting = false
        }
    }
}

private struct WritingStoryboardExportSheet: View {
    let project: WritingProject
    let storage: WritingProcessStorage

    @Environment(\.dismiss) private var dismiss
    @State private var options = WritingStoryboardExportOptions()
    @State private var isExporting = false
    @State private var progress: Double = 0
    @State private var result: WritingStoryboardExportResult?
    @State private var errorMessage: String?

    private var selectedFrames: [WritingFrame] { project.selectedFrames }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(WritingProcessController.localized("Generate Writing Storyboard", "生成写作过程 Storyboard"))
                .font(.title3.weight(.bold))

            Picker(WritingProcessController.localized("Output Format", "输出格式"), selection: $options.format) {
                ForEach(WritingStoryboardFormat.allCases) { fmt in
                    Text(fmt.label).tag(fmt)
                }
            }
            .pickerStyle(.segmented)

            Picker(WritingProcessController.localized("Grid Layout", "每页排版网格"), selection: $options.layout) {
                ForEach(WritingStoryboardLayout.allCases) { layout in
                    Text(layout.label).tag(layout)
                }
            }
            .pickerStyle(.segmented)

            Picker(WritingProcessController.localized("Export Language", "导出语言"), selection: $options.language) {
                ForEach(WritingExportLanguage.allCases) { lang in
                    Text(lang.label).tag(lang)
                }
            }
            .pickerStyle(.segmented)

            let pages = max(1, Int(ceil(Double(selectedFrames.count) / Double(options.layout.framesPerPage))))
            Text(WritingProcessController.localized(
                "\(selectedFrames.count) selected screenshots across \(pages) portrait A4 page(s) with project header, input activity stats, timestamps, and notes.",
                "共 \(selectedFrames.count) 张已选截图，将排成 \(pages) 页 A4 竖版页面，包含项目标题、时间范围、累计时长、工作期间键鼠操作统计、逐帧时间戳与备注。"
            ))
            .font(.caption)
            .foregroundStyle(.secondary)

            if selectedFrames.count < project.totalCapturedCount {
                Text(WritingProcessController.localized(
                    "Note: Selected \(selectedFrames.count) of \(project.totalCapturedCount) captured frames. Unselected and deleted timestamps will be clearly listed in the Storyboard audit section.",
                    "提示：当前已选 \(selectedFrames.count) / 共采集 \(project.totalCapturedCount) 张。未选与已删除截图的时间点将在 Storyboard 顶部审计说明中明确标注。"
                ))
                .font(.caption)
                .foregroundStyle(.orange)
            }

            if isExporting {
                ProgressView(value: progress)
            }

            if let errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(.red)
            }

            if let result {
                VStack(alignment: .leading, spacing: 6) {
                    Label(WritingProcessController.localized("Storyboard Ready", "Storyboard 生成成功"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.subheadline.weight(.semibold))
                    Text("\(result.primaryURL.lastPathComponent) · \(result.pageCount)p · \(ByteCountFormatter.string(fromByteCount: result.byteSize, countStyle: .file))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack {
                        Button(WritingProcessController.localized("Reveal in Finder", "在访达中显示")) {
                            NSWorkspace.shared.activateFileViewerSelecting(result.outputURLs)
                        }
                        Button(WritingProcessController.localized("Open Storyboard", "打开文件")) {
                            NSWorkspace.shared.open(result.primaryURL)
                        }
                    }
                    .padding(.top, 2)
                }
                .padding(10)
                .background(Color.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            HStack {
                Spacer()
                Button(WritingProcessController.localized("Close", "关闭")) { dismiss() }
                    .disabled(isExporting)
                Button(WritingProcessController.localized("Choose Save Location & Generate", "选择保存位置并生成")) {
                    chooseAndExport()
                }
                .buttonStyle(.borderedProminent)
                .disabled(isExporting || selectedFrames.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func chooseAndExport() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [options.format == .pdf ? .pdf : .png]
        panel.nameFieldStringValue = "\(sanitizedFileStem(project.title))-Storyboard.\(options.format.fileExtension)"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        isExporting = true
        progress = 0
        errorMessage = nil
        result = nil
        let framesSnapshot = selectedFrames
        let projectSnapshot = project
        let optionsSnapshot = options
        let storageSnapshot = storage

        Task {
            do {
                let exported = try await Task.detached(priority: .userInitiated) {
                    try await WritingProcessExporter.exportStoryboard(
                        project: projectSnapshot,
                        frames: framesSnapshot,
                        storage: storageSnapshot,
                        options: optionsSnapshot,
                        outputURL: url
                    ) { fraction in
                        Task { @MainActor in
                            progress = fraction
                        }
                    }
                }.value
                result = exported
            } catch {
                errorMessage = error.localizedDescription
            }
            isExporting = false
        }
    }
}

private func sanitizedFileStem(_ title: String) -> String {
    let invalid = CharacterSet(charactersIn: "/\\:?*\"<>|")
    let cleaned = title.components(separatedBy: invalid).joined(separator: "-").trimmingCharacters(in: .whitespacesAndNewlines)
    return cleaned.isEmpty ? "Planora-Writing-Process" : cleaned
}
#endif

#if os(macOS)
import AppKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct MacAccountMenu: View {
    let store: PlanoraStore
    let openProfile: () -> Void
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(action: openProfile) {
                HStack(spacing: 10) {
                    ProfileAvatarView(name: store.userName, size: 34)
                    Text(store.userName.isEmpty ? String(localized: "Profile") : store.userName)
                        .font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .macMenuHoverStyle()

            Divider().padding(.horizontal, 8)

            Button(action: openSettings) {
                HStack {
                    Label(String(localized: "Settings"), systemImage: "gearshape")
                    Spacer()
                    Text("⌘,")
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(",", modifiers: .command)
            .macMenuHoverStyle()
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.separator.opacity(0.7), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.14), radius: 18, y: 8)
    }
}

struct MacHelpMenu: View {
    @Environment(\.locale) private var locale
    @State private var selectedCategory: HelpMenuDestination?

    var body: some View {
        VStack(spacing: 0) {
            helpButton(zh: "帮助中心", en: "Help Center", symbol: "questionmark.circle", category: nil)
            Divider().padding(.horizontal, 8)
            helpButton(zh: "开始使用", en: "Get Started", symbol: "sparkles", category: "start")
            helpButton(zh: "ManageBac 同步", en: "ManageBac Sync", symbol: "arrow.triangle.2.circlepath", category: "managebac")
            helpButton(zh: "故障排查", en: "Troubleshooting", symbol: "wrench.and.screwdriver", category: "trouble")
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.separator.opacity(0.7), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.14), radius: 18, y: 8)
        .sheet(item: $selectedCategory) { destination in
            HelpCenterView(initialCategory: destination.category, standalone: true)
        }
    }

    private func helpButton(zh: String, en: String, symbol: String, category: String?) -> some View {
        Button {
            selectedCategory = HelpMenuDestination(category: category)
        } label: {
            HStack {
                Label(locale.language.languageCode?.identifier == "zh" ? zh : en, systemImage: symbol)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .macMenuHoverStyle()
    }
}

private struct HelpMenuDestination: Identifiable {
    let id = UUID()
    let category: String?
}

private struct MacMenuHoverModifier: ViewModifier {
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.07) : .clear)
                    .shadow(color: .black.opacity(isHovered ? 0.08 : 0), radius: 7, y: 2)
            }
            .onHover { isHovered = $0 }
    }
}

private extension View {
    func macMenuHoverStyle() -> some View {
        modifier(MacMenuHoverModifier())
    }
}

struct MacProfileView: View {
    @Bindable var store: PlanoraStore
    @Environment(\.openSettings) private var openSettings
    @State private var isShowingPhotosPicker = false
    @State private var isChoosingAvatarFile = false
    @State private var selectedAvatarItem: PhotosPickerItem?
    @State private var avatarError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 18) {
                    Menu {
                        Button(String(localized: "Choose from Photos"), systemImage: "photo.on.rectangle") {
                            DispatchQueue.main.async {
                                isShowingPhotosPicker = true
                            }
                        }
                        Button(String(localized: "Choose Image File"), systemImage: "folder") {
                            DispatchQueue.main.async {
                                isChoosingAvatarFile = true
                            }
                        }
                        if ProfileAvatarStorage.hasCustomAvatar {
                            Divider()
                            Button(String(localized: "Use Initials"), systemImage: "person.crop.circle") {
                                removeAvatar()
                            }
                        }
                    } label: {
                        ProfileAvatarView(name: store.userName, size: 72)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "pencil")
                                    .font(.caption.weight(.semibold))
                                    .frame(width: 24, height: 24)
                                    .background(.regularMaterial, in: Circle())
                            }
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(String(localized: "Change Profile Photo"))
                    .contextMenu {
                        if ProfileAvatarStorage.hasCustomAvatar {
                            Button(String(localized: "Use Initials"), systemImage: "person.crop.circle") {
                                removeAvatar()
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text(store.userName.isEmpty ? String(localized: "Profile") : store.userName)
                            .font(.largeTitle.bold())
                        Text(verbatim: "\(store.curriculum.badge) · \(String(localized: "Learning Space"))")
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button(String(localized: "Settings"), systemImage: "gearshape") {
                        openSettings()
                    }
                    .buttonStyle(.glass)
                }

                GroupBox(String(localized: "Profile")) {
                    VStack(spacing: 0) {
                        HStack(spacing: 18) {
                            Text(String(localized: "Name"))
                            Spacer()
                            TextField(String(localized: "Name"), text: Binding(
                                get: { store.userName },
                                set: { store.updateUserName($0) }
                            ))
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 260)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 12)

                        Divider()

                        HStack(spacing: 18) {
                            Text(String(localized: "Curriculum"))
                            Spacer()
                            Picker(String(localized: "Curriculum"), selection: Binding(
                                get: { store.curriculum },
                                set: { store.selectCurriculum($0) }
                            )) {
                                ForEach(Curriculum.allCases) { curriculum in
                                    Text(curriculum.title).tag(curriculum)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 300)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 12)
                    }
                }

                Text(String(localized: "Your profile stays on this device."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(28)
        }
        .background(store.appearanceSettings.rainyGlass.isActiveToday ? Color.clear : Color(nsColor: .windowBackgroundColor))
        .photosPicker(
            isPresented: $isShowingPhotosPicker,
            selection: $selectedAvatarItem,
            matching: .images,
            preferredItemEncoding: .compatible
        )
        .fileImporter(
            isPresented: $isChoosingAvatarFile,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false
        ) { result in
            do {
                guard let url = try result.get().first else { return }
                try ProfileAvatarStorage.save(from: url)
            } catch {
                avatarError = error.localizedDescription
            }
        }
        .onChange(of: selectedAvatarItem) { _, item in
            guard let item else { return }
            Task { await updateAvatar(from: item) }
        }
        .alert(String(localized: "Avatar Update Failed"), isPresented: Binding(
            get: { avatarError != nil },
            set: { if !$0 { avatarError = nil } }
        )) {
            Button(String(localized: "OK"), role: .cancel) { avatarError = nil }
        } message: {
            Text(avatarError ?? "")
        }
    }

    private func removeAvatar() {
        do {
            try ProfileAvatarStorage.remove()
        } catch {
            avatarError = error.localizedDescription
        }
    }

    private func updateAvatar(from item: PhotosPickerItem) async {
        do {
            let data: Data?
            if let raw = try await item.loadTransferable(type: Data.self) {
                data = raw
            } else {
                data = try await item.loadTransferable(type: MacPickedAvatarFile.self)?.data
            }
            guard let data else {
                throw CocoaError(.fileReadCorruptFile)
            }
            try ProfileAvatarStorage.save(data: data)
        } catch {
            avatarError = error.localizedDescription
        }
        selectedAvatarItem = nil
    }
}

private struct MacPickedAvatarFile: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            Self(data: try Data(contentsOf: received.file))
        }
    }
}

struct MacDeletedTaskUndoBanner: View {
    let count: Int
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "trash")
            Text(PlanoraLocalization.format(String(localized: "tasks_deleted_format"), count))
            Button(String(localized: "Undo"), action: undo)
                .buttonStyle(.borderedProminent)
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .shadow(radius: 8, y: 3)
    }
}
#endif

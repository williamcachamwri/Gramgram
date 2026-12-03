import SwiftUI

// MARK: - Models

/// A chat listed inside a shared folder invite (`tdesktop` `ChatFilterLinkBox`).
public struct FolderInviteChat: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let title: String
    public let avatarFileId: Int32?
    public let isAlreadyJoined: Bool
}

/// Result of `checkChatFolderInviteLink` shown before the user accepts a `t.me/addlist/...` link.
public struct FolderInvitePreview: Identifiable, Equatable, Sendable {
    public let link: String
    public let folderTitle: String
    public let chats: [FolderInviteChat]

    public var id: String { link }
}

public struct SharedFolderLink: Identifiable, Equatable, Sendable {
    public let link: String
    public let name: String
    public let chatCount: Int

    public var id: String { link }
}

// MARK: - Store

extension GramgramStore {
    public func fetchSharedFolderLinks(folderId: Int32) async -> [SharedFolderLink] {
        guard let resp = try? await engine.send([
            "@type": "getChatFolderInviteLinks",
            "chat_folder_id": .int(Int64(folderId))
        ]) else {
            return []
        }
        return (resp["invite_links"].arrayValue ?? []).compactMap { node in
            guard let link = node["invite_link"].stringValue, !link.isEmpty else { return nil }
            return SharedFolderLink(
                link: link,
                name: node["name"].stringValue ?? "",
                chatCount: node["chat_ids"].arrayValue?.count ?? 0
            )
        }
    }

    public func createSharedFolderLink(folderId: Int32, name: String, chatIds: [Int64]) async throws -> SharedFolderLink {
        let resp = try await engine.send([
            "@type": "createChatFolderInviteLink",
            "chat_folder_id": .int(Int64(folderId)),
            "name": .string(name),
            "chat_ids": .array(chatIds.map { .int($0) })
        ])
        return SharedFolderLink(
            link: resp["invite_link"].stringValue ?? "",
            name: resp["name"].stringValue ?? name,
            chatCount: resp["chat_ids"].arrayValue?.count ?? chatIds.count
        )
    }

    public func deleteSharedFolderLink(folderId: Int32, link: String) async {
        _ = try? await engine.send([
            "@type": "deleteChatFolderInviteLink",
            "chat_folder_id": .int(Int64(folderId)),
            "invite_link": .string(link)
        ])
    }

    /// Opens the accept sheet for `t.me/addlist/<slug>`.
    public func presentFolderInvite(link: String) async {
        guard let info = try? await engine.send([
            "@type": "checkChatFolderInviteLink",
            "invite_link": .string(link)
        ]) else {
            presentToast("This folder link is invalid or expired", kind: .error)
            return
        }
        let folderInfo = info["chat_folder_info"]
        let title = folderInfo["name"]["text"]["text"].stringValue
            ?? folderInfo["name"].stringValue
            ?? folderInfo["title"].stringValue
            ?? "Shared Folder"

        let missing = (info["missing_chat_ids"].arrayValue ?? []).compactMap(\.int64Value)
        let added = (info["added_chat_ids"].arrayValue ?? []).compactMap(\.int64Value)

        var rows: [FolderInviteChat] = []
        for (ids, joined) in [(missing, false), (added, true)] {
            for id in ids {
                if dialogsById[id] == nil,
                   let json = try? await engine.send(["@type": "getChat", "chat_id": .int(id)]) {
                    ingestChat(json)
                }
                let dialog = dialogsById[id]
                if let avatar = dialog?.avatarFileId, localFileURLs[avatar] == nil {
                    downloadFile(fileId: avatar, priority: 24)
                }
                rows.append(FolderInviteChat(
                    id: id,
                    title: dialog?.title ?? "Chat",
                    avatarFileId: dialog?.avatarFileId,
                    isAlreadyJoined: joined
                ))
            }
        }
        pendingFolderInvite = FolderInvitePreview(link: link, folderTitle: title, chats: rows)
    }

    public func acceptFolderInvite(_ preview: FolderInvitePreview, chatIds: [Int64]) async throws {
        _ = try await engine.send([
            "@type": "addChatFolderByInviteLink",
            "invite_link": .string(preview.link),
            "chat_ids": .array(chatIds.map { .int($0) })
        ])
        showTransientStatus("Added folder \(preview.folderTitle)")
    }
}

// MARK: - Folder Editor Section

/// Share links for an existing folder, shown inside the folder editor.
struct FolderShareLinksSection: View {
    @Bindable var store: GramgramStore
    let folderId: Int32
    let includedChatIds: [Int64]

    @State private var links: [SharedFolderLink] = []
    @State private var isBusy = false
    @State private var errorMessage: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Share Folder")
                .font(GramgramTypography.sectionLabel)
                .foregroundStyle(GramgramPalette.secondaryLabel)

            VStack(spacing: 0) {
                ForEach(links) { item in
                    HStack(spacing: 10) {
                        Image(systemName: "link")
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name.isEmpty ? item.link : item.name)
                                .font(GramgramTypography.rowTitle)
                                .lineLimit(1)
                            Text("\(item.chatCount) chats")
                                .font(GramgramTypography.captionMeta)
                                .foregroundStyle(GramgramPalette.secondaryLabel)
                        }
                        Spacer()
                        Button("Copy") {
                            store.copyToPasteboard(item.link)
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        Button {
                            Task {
                                await store.deleteSharedFolderLink(folderId: folderId, link: item.link)
                                withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                                    links.removeAll { $0.id == item.id }
                                }
                            }
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(GramgramPalette.destructive)
                        }
                        .buttonStyle(.plain)
                        .help("Revoke Link")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)

                    Divider().opacity(0.4)
                }

                Button {
                    createLink()
                } label: {
                    Label(isBusy ? "Creating…" : "Create Invite Link", systemImage: "plus.circle.fill")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.iMessageBlue)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isBusy || includedChatIds.isEmpty)
            }
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )

            Text(includedChatIds.isEmpty
                 ? "Add chats to the folder to share it."
                 : "Anyone with the link can add this folder and its public chats.")
                .font(GramgramTypography.captionMeta)
                .foregroundStyle(GramgramPalette.secondaryLabel)

            if let errorMessage {
                Text(errorMessage)
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.destructive)
            }
        }
        .task { links = await store.fetchSharedFolderLinks(folderId: folderId) }
    }

    private func createLink() {
        isBusy = true
        errorMessage = nil
        Task {
            do {
                let created = try await store.createSharedFolderLink(
                    folderId: folderId,
                    name: "",
                    chatIds: includedChatIds
                )
                links.append(created)
                store.copyToPasteboard(created.link)
            } catch {
                errorMessage = (error as? TDLibError)?.message ?? error.localizedDescription
            }
            isBusy = false
        }
    }
}

// MARK: - Accept Sheet

public struct FolderInviteSheetView: View {
    @Bindable public var store: GramgramStore
    public let preview: FolderInvitePreview

    @State private var selected: Set<Int64>
    @State private var isWorking = false
    @State private var errorMessage: String?

    @Environment(\.dismiss) private var dismiss

    public init(store: GramgramStore, preview: FolderInvitePreview) {
        self.store = store
        self.preview = preview
        self._selected = State(initialValue: Set(preview.chats.filter { !$0.isAlreadyJoined }.map(\.id)))
    }

    private var joinable: [FolderInviteChat] { preview.chats.filter { !$0.isAlreadyJoined } }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") { dismiss() }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                VStack(spacing: 1) {
                    Text(preview.folderTitle)
                        .font(.system(size: 16, weight: .bold))
                    Text("Shared Folder")
                        .font(.system(size: 11.5))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                }
                Spacer()
                Button(joinable.isEmpty ? "Done" : "Add") { accept() }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .tint(GramgramPalette.iMessageBlue)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isWorking || (!joinable.isEmpty && selected.isEmpty))
            }
            .padding(GramgramSpacing.lg)

            Divider().opacity(0.45)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(preview.chats) { chat in
                        Button {
                            guard !chat.isAlreadyJoined else { return }
                            if selected.contains(chat.id) { selected.remove(chat.id) } else { selected.insert(chat.id) }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: chat.isAlreadyJoined
                                      ? "checkmark.circle.fill"
                                      : (selected.contains(chat.id) ? "checkmark.circle.fill" : "circle"))
                                    .foregroundStyle(
                                        chat.isAlreadyJoined
                                            ? GramgramPalette.tertiaryLabel
                                            : (selected.contains(chat.id) ? GramgramPalette.iMessageBlue : GramgramPalette.tertiaryLabel)
                                    )
                                PeerAvatarView(
                                    peerID: chat.id,
                                    title: chat.title,
                                    avatarURL: store.fileURL(for: chat.avatarFileId),
                                    size: 34,
                                    isDecorative: true
                                )
                                Text(chat.title)
                                    .font(GramgramTypography.rowTitle)
                                    .foregroundStyle(GramgramPalette.primaryLabel)
                                    .lineLimit(1)
                                Spacer()
                                if chat.isAlreadyJoined {
                                    Text("Joined")
                                        .font(GramgramTypography.captionMeta)
                                        .foregroundStyle(GramgramPalette.secondaryLabel)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(GramgramTypography.captionMeta)
                    .foregroundStyle(GramgramPalette.destructive)
                    .padding(.bottom, 10)
            }
        }
        .frame(width: 400, height: 460)
    }

    private func accept() {
        guard !joinable.isEmpty else {
            dismiss()
            return
        }
        isWorking = true
        errorMessage = nil
        let ids = Array(selected)
        Task {
            do {
                try await store.acceptFolderInvite(preview, chatIds: ids)
                dismiss()
            } catch {
                errorMessage = (error as? TDLibError)?.message ?? error.localizedDescription
                isWorking = false
            }
        }
    }
}

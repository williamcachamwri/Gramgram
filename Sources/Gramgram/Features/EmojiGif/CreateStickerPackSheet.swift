import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Create a sticker pack or a custom emoji pack from images on disk.
public struct CreateStickerPackSheet: View {
    @Bindable public var store: GramgramStore
    @Environment(\.dismiss) private var dismiss

    private struct Item: Identifiable {
        let id = UUID()
        let url: URL
        var emoji = "😀"
        var image: NSImage?
    }

    private enum PackKind: String, CaseIterable, Identifiable {
        case stickers = "Stickers"
        case customEmoji = "Custom Emoji"
        var id: String { rawValue }
        var side: CGFloat { self == .stickers ? 512 : 100 }
        var tdType: String { self == .stickers ? "stickerTypeRegular" : "stickerTypeCustomEmoji" }
    }

    @State private var kind: PackKind = .stickers
    @State private var title = ""
    @State private var shortName = ""
    @State private var items: [Item] = []
    @State private var isCreating = false
    @State private var errorMessage: String?

    public init(store: GramgramStore) {
        self.store = store
    }

    private var sanitizedName: String {
        String(shortName.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }.prefix(64))
    }

    private var canCreate: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty && !sanitizedName.isEmpty && !items.isEmpty && !isCreating
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") { dismiss() }
                    .buttonStyle(.glass).buttonBorderShape(.capsule)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Text("New Pack").font(.system(size: 14, weight: .semibold))
                Spacer()
                Button {
                    create()
                } label: {
                    HStack(spacing: 6) {
                        if isCreating { ProgressView().controlSize(.small) }
                        Text("Create").font(.system(size: 13, weight: .semibold))
                    }
                }
                .buttonStyle(.glassProminent).buttonBorderShape(.capsule)
                .tint(SubsystemTahoeStyle.messagesBlue)
                .disabled(!canCreate)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Divider().opacity(0.4)

            Form {
                Section {
                    Picker("Type", selection: $kind) {
                        ForEach(PackKind.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    TextField("Title", text: $title)
                    TextField("Link name", text: $shortName, prompt: Text("my_pack"))
                    Text("t.me/addstickers/\(sanitizedName.isEmpty ? "my_pack" : sanitizedName)")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section {
                    ForEach($items) { $item in
                        HStack(spacing: 12) {
                            if let image = item.image {
                                Image(nsImage: image).resizable().scaledToFit().frame(width: 44, height: 44)
                            }
                            Text(item.url.lastPathComponent).lineLimit(1)
                            Spacer()
                            TextField("Emoji", text: $item.emoji).frame(width: 60).multilineTextAlignment(.center)
                            Button(role: .destructive) {
                                items.removeAll { $0.id == item.id }
                            } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                        }
                    }
                    Button("Add Images…", systemImage: "plus") { pickImages() }
                } header: {
                    Text("\(kind.rawValue) (\(items.count))")
                } footer: {
                    Text(kind == .stickers
                         ? "Images are resized to 512 px. Transparent PNG or WebP works best."
                         : "Images are resized to 100 px for custom emoji.")
                }

                if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red).font(.footnote)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .frame(minWidth: 480, idealWidth: 520, minHeight: 520, idealHeight: 640)
    }

    // MARK: Actions

    private func pickImages() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .webP, .jpeg, .heic]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where items.count < 120 {
            items.append(Item(url: url, image: NSImage(contentsOf: url)))
        }
    }

    private func create() {
        guard let userId = store.currentUser?.id else { return }
        isCreating = true
        errorMessage = nil
        let side = kind.side
        let type = kind.tdType
        let name = sanitizedName
        let packTitle = title.trimmingCharacters(in: .whitespaces)
        let snapshot = items

        Task {
            do {
                var stickers: [TDJSON] = []
                for item in snapshot {
                    guard let path = Self.preparedFile(from: item.url, side: side) else {
                        throw TDLibError(code: 400, message: "Could not read \(item.url.lastPathComponent).")
                    }
                    stickers.append(.object([
                        "@type": "inputSticker",
                        "sticker": .object(["@type": "inputFileLocal", "path": .string(path)]),
                        "format": .object(["@type": "stickerFormatWebp"]),
                        "emojis": .string(item.emoji.isEmpty ? "😀" : item.emoji),
                        "keywords": .array([])
                    ]))
                }
                _ = try await store.engine.send([
                    "@type": "createNewStickerSet",
                    "user_id": .int(userId),
                    "title": .string(packTitle),
                    "name": .string(name),
                    "sticker_type": .object(["@type": .string(type)]),
                    "needs_repainting": .bool(false),
                    "stickers": .array(stickers),
                    "source": ""
                ])
                _ = await store.getInstalledStickerSets()
                store.presentToast("Pack created", subtitle: packTitle, kind: .success)
                isCreating = false
                dismiss()
            } catch let e as TDLibError {
                isCreating = false
                errorMessage = e.message
            } catch {
                isCreating = false
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Resizes so the longer side is `side` points and writes a PNG to a temporary file.
    private static func preparedFile(from url: URL, side: CGFloat) -> String? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        guard w > 0, h > 0 else { return nil }
        let scale = side / max(w, h)
        let outW = max(1, Int((w * scale).rounded())), outH = max(1, Int((h * scale).rounded()))
        guard let ctx = CGContext(
            data: nil, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: outW, height: outH))
        guard let out = ctx.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: out)
        guard let data = rep.representation(using: .png, properties: [:]) else { return nil }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("sticker-\(UUID().uuidString).png")
        do { try data.write(to: file) } catch { return nil }
        return file.path
    }
}

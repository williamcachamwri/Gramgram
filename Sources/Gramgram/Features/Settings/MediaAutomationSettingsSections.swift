import SwiftUI

/// Auto-download and auto-save settings, synced to the account through TDLib.
struct MediaAutomationSettingsSections: View {
    @Bindable var store: GramgramStore

    private enum Network: String, CaseIterable, Identifiable {
        case wifi = "Wi-Fi"
        case mobile = "Mobile Data"
        var id: String { rawValue }
        var tdType: String { self == .wifi ? "networkTypeWiFi" : "networkTypeMobile" }
    }

    private enum Preset: String, CaseIterable, Identifiable {
        case low = "Low", medium = "Medium", high = "High", custom = "Custom"
        var id: String { rawValue }
    }

    private enum Scope: String, CaseIterable, Identifiable {
        case privateChats = "Private Chats"
        case groups = "Groups"
        case channels = "Channels"
        var id: String { rawValue }
        var tdScope: String {
            switch self {
            case .privateChats: "autosaveSettingsScopePrivateChats"
            case .groups: "autosaveSettingsScopeGroupChats"
            case .channels: "autosaveSettingsScopeChannelChats"
            }
        }
        var key: String {
            switch self {
            case .privateChats: "private_chat_settings"
            case .groups: "group_settings"
            case .channels: "channel_settings"
            }
        }
    }

    private struct AutoSave: Equatable {
        var photos = false
        var videos = false
        var maxVideoMB = 10.0
    }

    @State private var network: Network = .wifi
    @AppStorage("gramgram.autodownload.preset.wifi") private var wifiPreset = Preset.medium.rawValue
    @AppStorage("gramgram.autodownload.preset.mobile") private var mobilePreset = Preset.low.rawValue
    @AppStorage("gramgram.autodownload.enabled") private var enabled = true
    @AppStorage("gramgram.autodownload.photoMB") private var photoMB = 10.0
    @AppStorage("gramgram.autodownload.videoMB") private var videoMB = 10.0
    @AppStorage("gramgram.autodownload.fileMB") private var fileMB = 3.0
    @AppStorage("gramgram.autodownload.preloadLargeVideos") private var preloadLarge = false
    @AppStorage("gramgram.autodownload.preloadAudio") private var preloadAudio = false
    @AppStorage("gramgram.autodownload.preloadStories") private var preloadStories = true

    @State private var autosave: [Scope: AutoSave] = [:]
    @State private var statusMessage: String?
    @State private var isApplyingPreset = false

    private var activePreset: Binding<String> {
        network == .wifi ? $wifiPreset : $mobilePreset
    }

    var body: some View {
        Group {
            Section("Auto-Download Media") {
                Picker("Network", selection: $network) {
                    ForEach(Network.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                Picker("Preset", selection: activePreset) {
                    ForEach(Preset.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                .onChange(of: activePreset.wrappedValue) { _, new in applyPreset(new) }

                Toggle("Download Media Automatically", isOn: $enabled)
                    .onChange(of: enabled) { _, _ in markCustomAndPush() }

                sizeRow("Photos up to", value: $photoMB, range: 1...50)
                sizeRow("Videos up to", value: $videoMB, range: 1...2000)
                sizeRow("Files up to", value: $fileMB, range: 1...2000)

                Toggle("Preload Large Videos", isOn: $preloadLarge)
                    .onChange(of: preloadLarge) { _, _ in markCustomAndPush() }
                Toggle("Preload Next Audio Track", isOn: $preloadAudio)
                    .onChange(of: preloadAudio) { _, _ in markCustomAndPush() }
                Toggle("Preload Stories", isOn: $preloadStories)
                    .onChange(of: preloadStories) { _, _ in markCustomAndPush() }
            }

            Section("Save to Downloads Automatically") {
                ForEach(Scope.allCases) { scope in
                    let binding = autosaveBinding(scope)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(scope.rawValue).font(.system(size: 13, weight: .semibold))
                        Toggle("Photos", isOn: binding.photos)
                        Toggle("Videos", isOn: binding.videos)
                        if binding.wrappedValue.videos {
                            sizeRow("Videos up to", value: binding.maxVideoMB, range: 1...2000)
                        }
                    }
                    .padding(.vertical, 2)
                }
                if let statusMessage {
                    Text(statusMessage).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .task { await loadAutosave() }
    }

    // MARK: Rows

    private func sizeRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title)
            Slider(value: value, in: range, onEditingChanged: { editing in
                if !editing { markCustomAndPush() }
            })
            Text("\(Int(value.wrappedValue)) MB")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 70, alignment: .trailing)
        }
    }

    // MARK: Auto-download

    private func markCustomAndPush() {
        guard !isApplyingPreset else { return }
        if activePreset.wrappedValue != Preset.custom.rawValue { activePreset.wrappedValue = Preset.custom.rawValue }
        pushAutoDownload()
    }

    private func applyPreset(_ name: String) {
        guard let preset = Preset(rawValue: name), preset != .custom else { return }
        Task {
            guard let resp = try? await store.engine.send(["@type": "getAutoDownloadSettingsPresets"]) else { return }
            let key = preset == .low ? "low" : (preset == .medium ? "medium" : "high")
            let node = resp[key]
            guard node != .null else { return }
            isApplyingPreset = true
            enabled = node["is_auto_download_enabled"].boolValue ?? true
            photoMB = Double(max(1, (node["max_photo_file_size"].int64Value ?? 10_485_760) / 1_048_576))
            videoMB = Double(max(1, (node["max_video_file_size"].int64Value ?? 10_485_760) / 1_048_576))
            fileMB = Double(max(1, (node["max_other_file_size"].int64Value ?? 3_145_728) / 1_048_576))
            preloadLarge = node["preload_large_videos"].boolValue ?? false
            preloadAudio = node["preload_next_audio"].boolValue ?? false
            preloadStories = node["preload_stories"].boolValue ?? true
            pushAutoDownload()
            try? await Task.sleep(for: .milliseconds(200))
            isApplyingPreset = false
        }
    }

    private func pushAutoDownload() {
        let settings: TDJSON = .object([
            "@type": "autoDownloadSettings",
            "is_auto_download_enabled": .bool(enabled),
            "max_photo_file_size": .int(Int64(photoMB) * 1_048_576),
            "max_video_file_size": .int(Int64(videoMB) * 1_048_576),
            "max_other_file_size": .int(Int64(fileMB) * 1_048_576),
            "video_upload_bitrate": .int(0),
            "preload_large_videos": .bool(preloadLarge),
            "preload_next_audio": .bool(preloadAudio),
            "preload_stories": .bool(preloadStories),
            "use_less_data_for_calls": .bool(false)
        ])
        let type = network.tdType
        Task {
            _ = try? await store.engine.send([
                "@type": "setAutoDownloadSettings",
                "settings": settings,
                "type": .object(["@type": .string(type)])
            ])
        }
    }

    // MARK: Auto-save

    private func autosaveBinding(_ scope: Scope) -> Binding<AutoSave> {
        Binding(
            get: { autosave[scope] ?? AutoSave() },
            set: { new in
                autosave[scope] = new
                pushAutosave(scope, new)
            }
        )
    }

    private func loadAutosave() async {
        guard let resp = try? await store.engine.send(["@type": "getAutosaveSettings"]) else { return }
        var loaded: [Scope: AutoSave] = [:]
        for scope in Scope.allCases {
            let node = resp[scope.key]
            guard node != .null else { continue }
            loaded[scope] = AutoSave(
                photos: node["autosave_photos"].boolValue ?? false,
                videos: node["autosave_videos"].boolValue ?? false,
                maxVideoMB: Double(max(1, (node["max_video_file_size"].int64Value ?? 10_485_760) / 1_048_576))
            )
        }
        autosave = loaded
    }

    private func pushAutosave(_ scope: Scope, _ value: AutoSave) {
        Task {
            do {
                _ = try await store.engine.send([
                    "@type": "setAutosaveSettings",
                    "scope": .object(["@type": .string(scope.tdScope)]),
                    "settings": .object([
                        "@type": "scopeAutosaveSettings",
                        "autosave_photos": .bool(value.photos),
                        "autosave_videos": .bool(value.videos),
                        "max_video_file_size": .int(Int64(value.maxVideoMB) * 1_048_576)
                    ])
                ])
                statusMessage = nil
            } catch let err as TDLibError {
                statusMessage = err.message
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }
}

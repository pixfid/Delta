import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(SettingsStore.self) private var settings
    @Environment(LibrarySession.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var cacheSize: Int?
    @State private var confirmsSignOut = false
    @State private var confirmsRemoval = false
    @State private var check: Result<Void, any Error>?
    @State private var isChecking = false

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            List {
                Group {
                    server
                    SwiftUI.Section("Appearance") {
                        Picker("Theme", selection: $settings.appearance) {
                            Text("System").tag(Appearance.system)
                            Text("Light").tag(Appearance.light)
                            Text("Dark").tag(Appearance.dark)
                        }
                        NavigationLink("App icon") { AppIconView() }
                    }
                    SwiftUI.Section("Library") {
                        NavigationLink("Library sections") { LibrarySectionsView() }
                    }
                    SwiftUI.Section {
                        quality("Wi-Fi", $settings.wifiQuality)
                        quality("Cellular", $settings.cellularQuality)
                    } header: { Text("Sound quality") } footer: {
                        Text("Applies from the next song. The server converts to MP3, so the first song may start a little later.")
                    }
                    SwiftUI.Section {
                        Picker("Volume leveling", selection: $settings.leveling) {
                            Text("Leveling off").tag(Leveling.off)
                            Text("By song").tag(Leveling.track)
                            Text("By album").tag(Leveling.album)
                        }
                    } footer: {
                        Text("Songs play equally loud (ReplayGain). “By album” keeps the difference between the songs of an album.")
                    }
                    downloads
                    SwiftUI.Section("Covers on this iPhone") {
                        LabeledContent("Used") {
                            Text(cacheSize.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? "…")
                        }
                        Picker("Limit", selection: $settings.artworkLimit) {
                            ForEach(SettingsStore.artworkLimits, id: \.self) { megabytes in
                                Text(ByteCountFormatter.string(fromByteCount: Int64(megabytes) << 20, countStyle: .memory)).tag(megabytes)
                            }
                        }
                        Button("Clear covers") { Task { await library.artwork.clear(); await measure() } }.foregroundStyle(.lamp)
                    }
                    SwiftUI.Section("About") {
                        LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                    }
                }
                .listRowBackground(Color.plate)
                .foregroundStyle(.ink)
            }
            .listStyle(.grouped) // edge to edge, without rounded cards
            .scrollContentBackground(.hidden)
            .background(.ground)
            .swipesBack()
            .topBar("Settings") { Button("Done") { dismiss() } }
        }
        .presentationCornerRadius(0)
        .presentationBackground(.ground)
        .preferredColorScheme(settings.appearance.colorScheme)
        .task { await measure() }
        .onChange(of: settings.artworkLimit) { _, limit in
            Task { await library.artwork.setDiskLimit(limit << 20); await measure() }
        }
        .onChange(of: settings.downloadsOnCellular) { library.downloads.cellularChanged() }
        .onChange(of: settings.leveling) { library.playback.levelingChanged() }
        .onChange(of: [settings.wifiQuality, settings.cellularQuality]) { library.playback.qualityChanged() }
    }

    private var downloads: some View {
        @Bindable var settings = settings
        return SwiftUI.Section {
            LabeledContent("Used", value: ByteCountFormatter.string(fromByteCount: Int64(library.downloads.size), countStyle: .file))
            quality("Quality", $settings.downloadQuality)
            Toggle("Over cellular", isOn: $settings.downloadsOnCellular)
            if confirmsRemoval {
                HStack {
                    Button("Cancel") { confirmsRemoval = false }.foregroundStyle(.lamp)
                    Spacer()
                    Button("Remove all", role: .destructive) { confirmsRemoval = false; library.downloads.removeAll() }.foregroundStyle(.alarm)
                }
                .buttonStyle(.borderless)
            } else if !library.downloads.isEmpty {
                Button("Remove all downloads", role: .destructive) { withAnimation(.panel) { confirmsRemoval = true } }.foregroundStyle(.alarm)
            }
        } header: { Text("Downloads") } footer: { Text("Another quality applies to the next downloads.") }
    }

    private var server: some View {
        SwiftUI.Section("Server") {
            if let session = app.sessions.session {
                LabeledContent("Address", value: session.baseURL.absoluteString)
                LabeledContent("User", value: session.username)
                if session.apiKey != nil { LabeledContent("Sign-in") { Text("API key") } }
                if ServerAddress.isExposed(session.baseURL) { ExposedWarning() }
            }
            Button { Task { await checkConnection() } } label: {
                LabeledContent {
                    if isChecking { ProgressView() } else {
                        switch check {
                        case .success: Text("Works")
                        case .failure(let error): Text(error.localizedDescription).foregroundStyle(.alarm)
                        case nil: EmptyView()
                        }
                    }
                } label: { Text("Check the connection").foregroundStyle(.lamp) }
            }
            .disabled(isChecking)
            .accessibilityAddTraits(.isButton)
            if confirmsSignOut {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Sign out of this server?")
                    Text("The queue, history, covers and downloads on this iPhone are deleted. Music and playlists on the server stay.")
                        .font(.detail).foregroundStyle(.inkSoft)
                }
                HStack {
                    Button("Cancel") { confirmsSignOut = false }.foregroundStyle(.lamp)
                    Spacer()
                    Button("Sign out", role: .destructive) { dismiss(); app.sessions.signOut() }.foregroundStyle(.alarm)
                }
                .buttonStyle(.borderless) // two buttons in one row, each on its own
            } else {
                Button("Sign out", role: .destructive) { withAnimation(.panel) { confirmsSignOut = true } }.foregroundStyle(.alarm)
            }
        }
    }

    private func quality(_ title: LocalizedStringKey, _ selection: Binding<AudioQuality>) -> some View {
        Picker(title, selection: selection) {
            ForEach(AudioQuality.allCases) { quality in
                if let bitRate = quality.bitRate { Text("MP3, \(bitRate) kbps").tag(quality) } else { Text("Original").tag(quality) }
            }
        }
    }

    private func checkConnection() async {
        isChecking = true
        defer { isChecking = false }
        do { try await library.repository.ping(); check = .success(()) } catch { check = .failure(error) }
    }

    private func measure() async { cacheSize = await library.artwork.diskUsage() }
}

struct ExposedWarning: View {
    var body: some View {
        Text("This address uses plain HTTP over the internet: others on the way can read your sign-in and what you play.")
            .font(.detail).foregroundStyle(.alarm)
    }
}

#if DEBUG
#Preview("Settings") { PreviewLibrary { SettingsView() } }
#endif

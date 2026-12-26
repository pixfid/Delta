import SwiftUI

/// What a screen shows instead of content.
struct EmptyState: View {
    let title: LocalizedStringKey
    var message: LocalizedStringKey?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title).font(.heading).foregroundStyle(.ink)
            if let message { Text(message).font(.detail).foregroundStyle(.inkSoft) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.l)
        .accessibilityElement(children: .combine)
    }
}

struct FailureState: View {
    let error: any Error
    let retry: () -> Void
    @Environment(LibrarySession.self) private var library: LibrarySession?
    @Environment(Router.self) private var router: Router?
    @Environment(SettingsStore.self) private var settings: SettingsStore?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Couldn’t load").font(.heading).foregroundStyle(.ink)
            Text(error.localizedDescription).font(.detail).foregroundStyle(.inkSoft)
            Button(action: retry) {
                Text("Try again").font(.label).padding(.horizontal, Space.l).frame(minHeight: 48)
            }
            .buttonStyle(KeyStyle())
            if let library, let router, let settings, !library.downloads.isEmpty, (error as? APIError)?.isConnectivity == true {
                Button { router.show(.downloads, isListed: settings.librarySections.contains(.downloads)) } label: {
                    Text("Open downloads").font(.label).padding(.horizontal, Space.l).frame(minHeight: 48)
                }
                .buttonStyle(KeyStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.l)
    }
}

struct LoadingState: View {
    var body: some View {
        ProgressView().tint(.inkSoft).frame(maxWidth: .infinity, minHeight: 160).accessibilityLabel("Loading")
    }
}

/// Runs an async load and shows its three outcomes.
struct Loadable<Value: Sendable, Content: View>: View {
    let id: AnyHashable
    let refreshes: Bool
    /// What can be shown before the server answers, and instead of its answer.
    let kept: () -> Value?
    let load: () async throws -> Value
    @ViewBuilder let content: (Value) -> Content

    @State private var result: Result<Value, any Error>?
    @State private var attempt = 0

    init(id: some Hashable, refreshes: Bool = true, kept: @escaping () -> Value? = { nil }, load: @escaping () async throws -> Value, @ViewBuilder content: @escaping (Value) -> Content) {
        self.id = AnyHashable(id)
        self.refreshes = refreshes
        self.kept = kept
        self.load = load
        self.content = content
    }

    var body: some View {
        if refreshes { states.refreshable { await run() } } else { states }
    }

    private var states: some View {
        Group {
            switch result {
            case .success(let value): content(value)
            case .failure(let error): ScrollView { FailureState(error: error) { result = nil; attempt += 1 } }
            case nil: LoadingState().frame(maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ground)
        .task(id: [id, AnyHashable(attempt)]) { await run() }
    }

    private func run() async {
        if result == nil, let kept = kept() { result = .success(kept) }
        do {
            let value = try await load()
            if !Task.isCancelled { result = .success(value) }
        } catch is CancellationError {
        } catch {
            // A failed refresh keeps what is already on screen.
            if case .success = result { return }
            result = .failure(error)
        }
    }
}

struct SectionTitle: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        Text(text)
            .font(.heading)
            .foregroundStyle(.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.l)
            .padding(.top, Space.xl)
            .padding(.bottom, Space.s)
            .accessibilityAddTraits(.isHeader)
    }
}

#if DEBUG
#Preview("States") {
    VStack(spacing: Space.xl) {
        LoadingState()
        EmptyState(title: "No playlists yet", message: "Playlists made on the server appear here.")
        FailureState(error: APIError.unreachable) {}
    }
    .background(.ground)
}
#endif

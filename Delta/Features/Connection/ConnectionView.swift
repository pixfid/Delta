import SwiftUI

struct ConnectionView: View {
    private enum Field { case address, username, password, key }

    @Environment(AppModel.self) private var app
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var key = ""
    @State private var usesKey = false
    @State private var failure: String?
    @State private var connecting: Task<Void, Never>?
    @FocusState private var focus: Field?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                DeltaMark().fill(.ink).frame(width: 64, height: 80).padding(.top, 56).padding(.leading, Space.l).accessibilityHidden(true)
                Text("Connect to your music").font(.display).foregroundStyle(.ink)
                    .padding(Space.l).padding(.bottom, Space.s).accessibilityAddTraits(.isHeader)
                VStack(spacing: 1) {
                    field("Server address", prompt: "192.168.1.10:4533", .address) {
                        TextField("", text: $address, prompt: prompt("192.168.1.10:4533")).keyboardType(.asciiCapable).textContentType(.URL).submitLabel(.next)
                    }
                    if usesKey {
                        field("API key", prompt: "", .key) { SecureField("", text: $key).keyboardType(.asciiCapable).submitLabel(.go) }
                    } else {
                        field("User", prompt: "", .username) {
                            TextField("", text: $username).textContentType(.username).submitLabel(.next)
                        }
                        field("Password", prompt: "", .password) {
                            SecureField("", text: $password).textContentType(.password).submitLabel(.go)
                        }
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit(advance)
                .disabled(connecting != nil)
                messages
                button
                Button(usesKey ? "Sign in with a password" : "Sign in with an API key") { usesKey.toggle(); failure = nil }
                    .font(.label).foregroundStyle(.lamp).buttonStyle(.plain)
                    .frame(minHeight: 52)
                    .padding(.horizontal, Space.l)
                    .disabled(connecting != nil)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .background(.ground)
        .onAppear {
            address = app.sessions.lastAddress
            username = app.sessions.lastUsername
            usesKey = app.sessions.lastUsedKey
            if app.sessions.notice != nil {
                failure = usesKey ? String(localized: "The server no longer accepts the saved key. Enter another one.")
                    : String(localized: "The server no longer accepts the saved sign-in. Enter the password again.")
            }
        }
    }

    private func prompt(_ text: String) -> Text { Text(verbatim: text).foregroundStyle(.inkSoft.opacity(0.7)) }

    private func field(_ title: LocalizedStringKey, prompt: String, _ field: Field, @ViewBuilder input: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(.footnote).foregroundStyle(.inkSoft).accessibilityHidden(true)
            input().font(.row).foregroundStyle(.ink).focused($focus, equals: field).accessibilityLabel(title)
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .background(.plate)
        .overlay(alignment: .leading) { Rectangle().fill(.lamp).frame(width: 3).opacity(focus == field ? 1 : 0) }
        .contentShape(Rectangle())
        .onTapGesture { focus = field }
    }

    @ViewBuilder private var messages: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let failure { Text(failure).font(.detail).foregroundStyle(.alarm) }
            if let url = try? ServerAddress.candidates(for: address).first, ServerAddress.isExposed(url) { ExposedWarning() }
        }
        .padding(.horizontal, Space.l)
        .padding(.top, Space.m)
    }

    private var button: some View {
        Button { connecting == nil ? connect() : cancel() } label: {
            HStack(spacing: Space.m) {
                if connecting != nil { ProgressView().tint(.ground) }
                Text(connecting == nil ? "Connect" : "Cancel").font(.label)
            }
            .frame(maxWidth: .infinity, minHeight: 60)
        }
        .buttonStyle(KeyStyle(kind: .solid))
        .disabled(!isReady)
        .padding(.top, Space.l)
    }

    private var isReady: Bool { !address.isEmpty && (usesKey ? !key.isEmpty : !username.isEmpty && !password.isEmpty) }

    private func advance() {
        switch focus {
        case .address: focus = usesKey ? .key : .username
        case .username: focus = .password
        default: if isReady { connect() }
        }
    }

    private func connect() {
        guard connecting == nil else { return }
        focus = nil
        failure = nil
        let signIn: SignIn = usesKey ? .apiKey(key.trimmingCharacters(in: .whitespacesAndNewlines))
            : .password(username: username.trimmingCharacters(in: .whitespaces), password: password)
        connecting = Task {
            do {
                try await app.sessions.connect(address: address, with: signIn)
            } catch is CancellationError {
            } catch {
                failure = error.localizedDescription
                AccessibilityNotification.Announcement(error.localizedDescription).post()
            }
            connecting = nil
        }
    }

    private func cancel() {
        connecting?.cancel()
        connecting = nil
    }
}

#if DEBUG
#Preview("Connection") { ConnectionView().environment(AppModel.preview()).tint(.lamp) }
#endif

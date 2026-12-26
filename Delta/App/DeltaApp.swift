import SwiftUI

@main
struct DeltaApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            Group {
                if let library = model.library {
                    ShellView()
                        .environment(library)
                        .id(ObjectIdentifier(library))
                        .task { await library.restore() }
                } else {
                    ConnectionView()
                }
            }
            .environment(model)
            .environment(model.settings)
            .tint(.lamp)
            .preferredColorScheme(model.settings.appearance.colorScheme)
            .onChange(of: model.sessions.session) { model.openLibrary() }
        }
    }
}

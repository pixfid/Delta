import BackgroundTasks
import OSLog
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
                        .task { await FallbackFonts.warm() }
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
        .backgroundTask(.appRefresh(PodcastRefresh.id)) { await model.refreshPodcasts() }
    }
}

/// Looks for new episodes while the app isn't used. The system decides when, and whether at all.
enum PodcastRefresh {
    static let id = "app.projectdelta.player.podcasts"

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: id)
        request.earliestBeginDate = .now + 3 * 3600
        do { try BGTaskScheduler.shared.submit(request) } catch { Logger.storage.notice("no background refresh: \(error.localizedDescription)") }
    }
}

import SwiftUI

@main
struct KleanApp: App {
    @StateObject private var settings: AppSettings
    @StateObject private var library: PhotoLibrary
    @StateObject private var engine: AnalysisEngine

    init() {
        WhatsNew.noteLaunch()
        let settings = AppSettings()
        let library = PhotoLibrary()
        _settings = StateObject(wrappedValue: settings)
        _library = StateObject(wrappedValue: library)
        _engine = StateObject(wrappedValue: AnalysisEngine(library: library, settings: settings))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .announcements(app: "Klean", style: AnnouncementStyle(
                    card: Color(uiColor: .secondarySystemGroupedBackground), ink: .primary, ink2: .secondary,
                    accent: .accentColor, onAccent: .white
                ))
                .environmentObject(settings)
                .environmentObject(library)
                .environmentObject(engine)
        }
    }
}

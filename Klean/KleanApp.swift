import SwiftUI

@main
struct KleanApp: App {
    @StateObject private var settings: AppSettings
    @StateObject private var library: PhotoLibrary
    @StateObject private var engine: AnalysisEngine

    init() {
        let settings = AppSettings()
        let library = PhotoLibrary()
        _settings = StateObject(wrappedValue: settings)
        _library = StateObject(wrappedValue: library)
        _engine = StateObject(wrappedValue: AnalysisEngine(library: library, settings: settings))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(library)
                .environmentObject(engine)
        }
    }
}

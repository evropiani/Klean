import Photos
import SwiftUI

/// Decides what to show based on whether Klean may use the photo library.
struct RootView: View {
    @EnvironmentObject private var library: PhotoLibrary
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsWhatsNew = false

    var body: some View {
        Group {
            switch library.status {
            case .authorized:
                MainTabs()
            case .notDetermined:
                WelcomeView()
            default:
                AccessNeededView(isLimited: library.status == .limited)
            }
        }
        .onAppear {
            showsWhatsNew = WhatsNew.isDue()
            #if DEBUG
            // For the simulator check's picture of this page.
            if UserDefaults.standard.string(forKey: "KleanTab") == "whatsnew" { showsWhatsNew = true }
            #endif
        }
        .sheet(isPresented: $showsWhatsNew, onDismiss: { WhatsNew.markSeen() }) {
            WhatsNewView { showsWhatsNew = false }
        }
        .onChange(of: scenePhase) { _, phase in
            // The person may have just changed the permission in Settings.
            if phase == .active { library.refreshStatus() }
        }
        #if DEBUG
        .task {
            // The self-check runs with nobody there to tap "Allow". The
            // simulator grants access beforehand, but iOS only reports that
            // once the app has asked.
            if SelfCheck.isRequested && library.status == .notDetermined {
                await library.requestAccess()
            }
        }
        #endif
    }
}

struct MainTabs: View {
    enum Screen: String {
        case library
        case cleanup
        case settings
    }

    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var engine: AnalysisEngine
    @State private var tab = MainTabs.initialTab

    var body: some View {
        TabView(selection: $tab) {
            LibraryView()
                .tabItem { Label("Library", systemImage: "photo.on.rectangle") }
                .tag(Screen.library)
            CleanupView()
                .tabItem { Label("Clean Up", systemImage: "sparkles") }
                .tag(Screen.cleanup)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(Screen.settings)
        }
        .task {
            await engine.load()
            #if DEBUG
            if SelfCheck.isRequested {
                await SelfCheck.run(library: library, engine: engine)
            }
            #endif
        }
        .task(id: library.changeCount) {
            // Let a burst of library changes settle before recalculating.
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled {
                await engine.refreshSuggestions()
            }
        }
    }
}

extension MainTabs {
    /// Debug builds can open on a given tab (`-KleanTab cleanup`), which the
    /// simulator check uses to take a picture of each screen.
    private static var initialTab: Screen {
        #if DEBUG
        if let name = UserDefaults.standard.string(forKey: "KleanTab") {
            if let tab = Screen(rawValue: name) { return tab }
            if name.hasPrefix("cleanup-") { return .cleanup }
        }
        #endif
        return .library
    }
}

struct WelcomeView: View {
    @EnvironmentObject private var library: PhotoLibrary
    @State private var isRequesting = false

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            Image(systemName: "sparkles.rectangle.stack")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(spacing: 8) {
                Text("Klean")
                    .font(.largeTitle.bold())
                Text("Sort your photos and videos into albums, and clear out the screenshots and memes.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 18) {
                WelcomePoint(
                    symbol: "rectangle.stack.badge.plus",
                    title: "Albums made for you",
                    detail: "Pick a few items or the whole library. Missing albums are created; nothing is moved or removed."
                )
                WelcomePoint(
                    symbol: "trash",
                    title: "Suggestions, not surprises",
                    detail: "Klean points out screenshots, memes and duplicates. You choose what goes, and iOS asks you to confirm."
                )
                WelcomePoint(
                    symbol: "lock.shield",
                    title: "Stays on your iPhone",
                    detail: "All analysis runs on this device. Nothing is uploaded."
                )
            }
            Spacer()
            Button {
                isRequesting = true
                Task {
                    await library.requestAccess()
                    isRequesting = false
                }
            } label: {
                Text("Allow Access to Photos")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isRequesting)
            Text("Choose Full Access so Klean can see your albums and create new ones.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
    }
}

private struct WelcomePoint: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 34)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Shown when photo access was refused, or limited to a handful of photos.
struct AccessNeededView: View {
    let isLimited: Bool
    @Environment(\.openURL) private var openURL

    var body: some View {
        ContentUnavailableView {
            Label("Full Access Needed", systemImage: "photo.on.rectangle.angled")
        } description: {
            Text(isLimited
                ? "Klean can only see the photos you picked, and cannot see or create albums. To sort your library, choose Full Access for Klean in Settings."
                : "Klean cannot see your photos. To sort your library, allow Full Access for Klean in Settings.")
        } actions: {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

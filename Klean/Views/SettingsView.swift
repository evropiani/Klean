import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var engine: AnalysisEngine

    @State private var availability = IntelligenceAnalyzer.availability
    @State private var isConfirmingReset = false
    @State private var showsWhatsNew = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Ask About", selection: $settings.intelligenceMode) {
                        ForEach(IntelligenceMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .disabled(!availability.isAvailable)
                    Toggle("File into My Own Albums", isOn: $settings.matchExistingAlbums)
                        .disabled(!availability.isAvailable || settings.intelligenceMode == .off)
                    Toggle("Suggest New Albums", isOn: $settings.suggestNewAlbums)
                        .disabled(!availability.isAvailable)
                } header: {
                    Text("Apple Intelligence")
                } footer: {
                    Text(intelligenceFooter)
                }

                Section {
                    ForEach(AlbumCategory.allCases) { category in
                        Toggle(isOn: Binding(
                            get: { settings.isEnabled(category) },
                            set: { settings.setEnabled($0, for: category) }
                        )) {
                            Label(category.albumName, systemImage: category.symbolName)
                        }
                    }
                } header: {
                    Text("Albums")
                } footer: {
                    Text("Klean only sorts into the albums switched on here. If you already have an album with a matching name, such as \u{201C}Food\u{201D} for \u{201C}Food & Drink\u{201D}, yours is used instead of creating a new one.")
                }

                Section {
                    LabeledContent("Items Analysed", value: engine.analyzedCount.formatted())
                    Button("Analyse Everything Again", role: .destructive) {
                        isConfirmingReset = true
                    }
                    .disabled(engine.isRunning || engine.analyzedCount == 0)
                    Button("Suggest Kept Items Again") {
                        Task { await engine.forgetKeptItems() }
                    }
                    .disabled(engine.keptCount == 0)
                } header: {
                    Text("Analysis")
                } footer: {
                    Text("Results are remembered so each item is only analysed once. Items you chose to keep are not suggested for deletion again.")
                }

                Section {
                    Text("Klean analyses your photos and videos on this iPhone using Apple\u{2019}s built-in image analysis and Apple Intelligence. Nothing is uploaded, and Klean has no account or server. What it works out stays on this iPhone and is left out of its backups.\n\nWhen it opens, Klean loads its announcements from evropiani.com, or from kultr.cc if that can\u{2019}t be reached. Nothing about you or your photos is sent; like any website, they see your IP address.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Privacy")
                }

                Section {
                    Button("What\u{2019}s New") { showsWhatsNew = true }
                    LabeledContent("Version", value: WhatsNew.version)
                } header: {
                    Text("About")
                }
            }
            .sheet(isPresented: $showsWhatsNew) {
                WhatsNewView { showsWhatsNew = false }
            }
            .navigationTitle("Settings")
            .onAppear {
                availability = IntelligenceAnalyzer.availability
            }
            .onChange(of: settings.disabledCategories) {
                Task { await engine.refreshSuggestions() }
            }
            .confirmationDialog(
                "Analyse everything again?",
                isPresented: $isConfirmingReset,
                titleVisibility: .visible
            ) {
                Button("Forget Results", role: .destructive) {
                    Task { await engine.clearCache() }
                }
            } message: {
                Text("Klean forgets what it worked out about your library. Your photos, videos and albums are not touched.")
            }
        }
    }

    private var intelligenceFooter: String {
        guard availability.isAvailable else { return availability.explanation }
        let modeText: String
        switch settings.intelligenceMode {
        case .off:
            modeText = "Off: only the fast analysis is used."
        case .smart:
            modeText = "Klean asks the on-device model only about items the fast analysis could not settle, such as possible memes."
        case .thorough:
            modeText = "Klean asks the on-device model about every item. Best results, but it takes a few seconds per item."
        }
        let ideasText = settings.suggestNewAlbums
            ? " When you sort, it also suggests new albums for what your photos show, beyond Klean's own albums and yours. You choose which to create."
            : ""
        return availability.explanation + " " + modeText + ideasText
    }
}

import Photos
import SwiftUI

/// Suggestions for what to delete, grouped by reason.
struct CleanupView: View {
    @EnvironmentObject private var engine: AnalysisEngine
    #if DEBUG
    /// For the screenshots: `-KleanTab cleanup-meme` opens that group.
    @State private var openGroup: CleanupReason? = {
        guard let tab = UserDefaults.standard.string(forKey: "KleanTab"), tab.hasPrefix("cleanup-") else { return nil }
        return CleanupReason(rawValue: String(tab.dropFirst("cleanup-".count)))
    }()
    #endif

    var body: some View {
        NavigationStack {
            List {
                Section {
                    scanCard
                }

                Section {
                    ForEach(engine.suggestions) { group in
                        NavigationLink {
                            CleanupGroupView(reason: group.reason)
                        } label: {
                            HStack {
                                Label(group.reason.title, systemImage: group.reason.symbolName)
                                Spacer()
                                Text(group.ids.count.formatted())
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        .disabled(group.ids.isEmpty)
                    }
                } header: {
                    Text("Suggested for Deletion")
                } footer: {
                    Text("Nothing is deleted until you choose it and confirm. Favorites are never suggested. Deleted items stay in Recently Deleted for 30 days.")
                }

                Section {
                    NavigationLink {
                        UnsortedItemsView(ids: engine.unsortedIDs)
                    } label: {
                        HStack {
                            Label("Unsorted", systemImage: "questionmark.folder")
                            Spacer()
                            Text(engine.unsortedIDs.count.formatted())
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    .disabled(engine.unsortedIDs.isEmpty)
                } header: {
                    Text("Not in Any Album")
                } footer: {
                    Text("Items Klean has looked at but could not place, and that are not in any of your albums. Go through them to delete the ones you don't want, or keep them so they stop showing here.")
                }
            }
            .navigationTitle("Clean Up")
            #if DEBUG
            .navigationDestination(item: $openGroup) { reason in
                CleanupGroupView(reason: reason)
            }
            #endif
        }
    }

    @ViewBuilder
    private var scanCard: some View {
        if engine.isRunning {
            VStack(alignment: .leading, spacing: 12) {
                AnalysisProgressView(progress: engine.progress) {
                    engine.skipIntelligence()
                }
                Button("Stop", role: .cancel) {
                    engine.cancel()
                }
                .font(.subheadline)
            }
            .padding(.vertical, 6)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("Find memes and duplicates")
                    .font(.headline)
                Text("Screenshots and screen recordings are listed straight away. To find memes and duplicates, Klean needs to look at each item once.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button {
                    Task {
                        let ids = await Task.detached(priority: .userInitiated) { () -> [String] in
                            var ids: [String] = []
                            PHAsset.fetchAssets(with: PhotoLibrary.fetchOptions(for: .all)).enumerateObjects { asset, _, _ in
                                ids.append(asset.localIdentifier)
                            }
                            return ids
                        }.value
                        await engine.analyze(ids: ids)
                    }
                } label: {
                    Text(engine.analyzedCount == 0 ? "Scan Library" : "Scan for New Items")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                if engine.analyzedCount > 0 {
                    Text("\(Format.count(engine.analyzedCount, "item")) analysed so far. Only new and edited items are looked at again.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 6)
        }
    }
}

/// The items suggested for one reason, ready to be deleted or kept.
struct CleanupGroupView: View {
    let reason: CleanupReason
    @EnvironmentObject private var engine: AnalysisEngine

    var body: some View {
        let group = engine.suggestions.first { $0.reason == reason }
            ?? CleanupGroup(reason: reason, ids: [], preselected: [])
        ReviewItemsView(
            title: reason.title,
            explanation: explanation,
            ids: group.ids,
            preselected: group.preselected,
            emptyDetail: "There is nothing left to suggest here.",
            recheck: { await engine.stillSuggested($0, for: reason) }
        )
    }

    private var explanation: String {
        switch reason {
        case .screenshot:
            return "Your own screenshots are ticked. Pictures that only look like screenshots (sent to you by others) come after them, unticked."
        case .screenRecording:
            return "Recordings of your screen. All are ticked; untick any you want to keep."
        case .meme:
            return "Pictures that look saved from chats or the web rather than taken with a camera. Only the ones Klean is sure about are ticked."
        case .duplicate:
            return "Extra copies of a picture or video you already have. The best copy of each is kept and not shown here. Exact copies are ticked. Ones that only look alike, such as a second shot or an edited version, come after them, unticked."
        }
    }
}

/// Items Klean could not file into an album, to delete or keep by hand.
struct UnsortedItemsView: View {
    let ids: [String]
    var title = "Unsorted"
    /// Told which items were deleted or kept, so a caller holding its own
    /// list can drop them.
    var onHandled: (([String]) -> Void)?

    var body: some View {
        ReviewItemsView(
            title: title,
            explanation: "Klean could not tell which album these belong in. Tick the ones you don't want and delete them, or tick ones to keep and they stop showing here. Nothing is ticked for you.",
            ids: ids,
            emptyDetail: "Nothing left to go through.",
            onHandled: onHandled
        )
    }
}

/// A grid of items to go through: tick some, then delete them or keep them.
/// "Keep" means the items stay where they are and are not listed again.
struct ReviewItemsView: View {
    let title: String
    let explanation: String
    let ids: [String]
    var preselected: Set<String> = []
    var emptyDetail: String
    var onHandled: (([String]) -> Void)?
    /// Asked right before deleting: which of the ticked items may still go.
    var recheck: (([String]) async -> [String])?

    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var engine: AnalysisEngine

    @State private var selection: Set<String> = []
    /// Items deleted or kept on this screen. They are hidden straight away,
    /// before the lists they came from are rebuilt.
    @State private var handled: Set<String> = []
    @State private var hasPreselected = false
    @State private var isWorking = false
    @State private var failure: String?

    private var shown: [String] {
        handled.isEmpty ? ids : ids.filter { !handled.contains($0) }
    }

    var body: some View {
        let shown = shown
        SelectableAssetGrid(
            ids: shown,
            selection: $selection,
            note: { engine.note(for: $0) },
            emptyTitle: "All Clear",
            emptyDetail: emptyDetail
        )
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if selection.count < shown.count {
                    Button("Select All") { selection = Set(shown) }
                } else if !shown.isEmpty {
                    Button("Deselect All") { selection = [] }
                }
            }
        }
        .safeAreaInset(edge: .top) {
            Text(explanation)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(.bar)
        }
        .safeAreaInset(edge: .bottom) {
            if !shown.isEmpty {
                actionBar
            }
        }
        .onAppear {
            if !hasPreselected {
                selection = preselected.intersection(shown)
                hasPreselected = true
            }
        }
        .onChange(of: shown) { _, now in
            // Items that have gone (deleted or kept) cannot stay ticked.
            selection.formIntersection(now)
        }
        .onChange(of: preselected) { before, now in
            // Klean is no longer sure about these: take its tick back.
            selection.subtract(before.subtracting(now))
        }
        .alert("Could Not Delete", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
    }

    private var actionBar: some View {
        HStack(spacing: 12) {
            Button {
                keepSelected()
            } label: {
                Text(selection.isEmpty ? "Keep" : "Keep \(selection.count.formatted())")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Button(role: .destructive) {
                deleteSelected()
            } label: {
                Group {
                    if isWorking {
                        ProgressView()
                    } else {
                        Text("Delete \(Format.count(selection.count, "Item"))")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .controlSize(.large)
        .disabled(selection.isEmpty || isWorking)
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }

    /// Leaves the ticked items where they are and stops listing them.
    private func keepSelected() {
        let ids = shown.filter { selection.contains($0) }
        selection = []
        handled.formUnion(ids)
        onHandled?(ids)
        Task {
            await engine.keep(ids: ids)
        }
    }

    private func deleteSelected() {
        // In list order, so nothing depends on set ordering.
        let ids = shown.filter { selection.contains($0) }
        isWorking = true
        Task {
            if let recheck {
                let fine = await recheck(ids)
                if fine.count < ids.count {
                    selection.formIntersection(fine)
                    failure = "\(Format.count(ids.count - fine.count, "item")) changed in your library since Klean listed them, so nothing was deleted. They are no longer ticked. Check the list and delete again."
                    isWorking = false
                    await engine.update()
                    return
                }
            }
            switch await library.delete(ids: ids) {
            case .deleted(let gone, let refused):
                selection = []
                handled.formUnion(gone)
                onHandled?(gone)
                if !refused.isEmpty {
                    failure = "iOS does not let Klean delete \(Format.count(refused.count, "item")). They were probably synced from a computer, or belong to somebody else in a shared library."
                }
                await engine.didDelete(ids: gone)
            case .declined:
                break
            case .failed(let reason):
                failure = reason
            }
            isWorking = false
        }
    }
}

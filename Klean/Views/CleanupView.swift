import Photos
import SwiftUI

/// Suggestions for what to delete, grouped by reason.
struct CleanupView: View {
    @EnvironmentObject private var engine: AnalysisEngine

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
            }
            .navigationTitle("Clean Up")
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
                    Text("\(Format.count(engine.analyzedCount, "item")) analysed so far. Only new items are looked at again.")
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

    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var engine: AnalysisEngine

    @State private var selection: Set<String> = []
    @State private var hasPreselected = false
    @State private var isWorking = false
    @State private var failure: String?

    private var group: CleanupGroup {
        engine.suggestions.first { $0.reason == reason } ?? CleanupGroup(reason: reason, ids: [], preselected: [])
    }

    var body: some View {
        let group = group
        SelectableAssetGrid(
            ids: group.ids,
            selection: $selection,
            note: { engine.note(for: $0) },
            emptyTitle: "All Clear",
            emptyDetail: "There is nothing left to suggest here."
        )
        .navigationTitle(reason.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if selection.count < group.ids.count {
                    Button("Select All") { selection = Set(group.ids) }
                } else {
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
            actionBar
        }
        .onAppear {
            if !hasPreselected {
                selection = group.preselected
                hasPreselected = true
            }
        }
        .onChange(of: group.ids) { _, ids in
            // Items that have gone (deleted or kept) cannot stay ticked.
            selection.formIntersection(ids)
        }
        .alert("Could Not Delete", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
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
            return "Extra copies of a picture or video you already have. The best copy of each is kept and not shown here."
        }
    }

    private var actionBar: some View {
        HStack(spacing: 12) {
            Button {
                keepSelected()
            } label: {
                Text("Keep")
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

    /// Removes the ticked items from the suggestions for good.
    private func keepSelected() {
        let ids = Array(selection)
        selection = []
        Task {
            await engine.keep(ids: ids)
        }
    }

    private func deleteSelected() {
        // In suggestion order, so nothing depends on set ordering.
        let ids = group.ids.filter { selection.contains($0) }
        isWorking = true
        Task {
            switch await library.delete(ids: ids) {
            case .deleted:
                selection = []
                await engine.didDelete(ids: ids)
            case .declined:
                break
            case .failed(let reason):
                failure = reason
            }
            isWorking = false
        }
    }
}

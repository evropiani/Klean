import Photos
import SwiftUI

/// The sort flow for a set of items: analyse them, show which albums they
/// would go into, and only then (on the person's say-so) add them.
struct OrganizeView: View {
    let ids: [String]

    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var engine: AnalysisEngine
    @Environment(\.dismiss) private var dismiss

    private enum Stage {
        case analyzing
        case review
        case applying
        case done
    }

    @State private var stage: Stage = .analyzing
    @State private var plan = OrganizePlan()
    /// Albums the person unticked, by `PlannedAlbum.id`.
    @State private var excludedAlbums: Set<String> = []
    /// Individual items the person unticked inside an album.
    @State private var excludedItems: Set<String> = []
    @State private var applyDone = 0
    @State private var applyTotal = 0
    @State private var result = PhotoLibrary.ApplyResult()

    var body: some View {
        NavigationStack {
            Group {
                switch stage {
                case .analyzing:
                    analyzingView
                case .review:
                    reviewView
                case .applying:
                    applyingView
                case .done:
                    doneView
                }
            }
            .navigationTitle("Sort into Albums")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if stage == .analyzing || stage == .review {
                        Button("Cancel") {
                            if stage == .analyzing { engine.cancel() }
                            dismiss()
                        }
                    }
                }
            }
        }
        .interactiveDismissDisabled(stage != .done)
        .task {
            await engine.analyze(ids: ids)
            plan = await engine.plan(for: ids)
            stage = .review
        }
    }

    // MARK: - Stages

    private var analyzingView: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "sparkle.magnifyingglass")
                .font(.system(size: 52))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            AnalysisProgressView(progress: engine.progress) {
                engine.skipIntelligence()
            }
            Text("Keep Klean open while it works. Everything is analysed on this iPhone, and items already analysed are remembered.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Spacer()
        }
        .padding(24)
    }

    private var reviewView: some View {
        List {
            if plan.albums.isEmpty {
                ContentUnavailableView(
                    "Nothing to Sort",
                    systemImage: "questionmark.folder",
                    description: Text("Klean could not tell which album \(ids.count == 1 ? "this item belongs" : "these items belong") in, so \(ids.count == 1 ? "it was" : "they were") left alone.")
                )
            } else {
                Section {
                    ForEach(plan.albums) { album in
                        albumRow(album)
                    }
                } header: {
                    Text("\(Format.count(plan.sortedItemCount, "item")) into \(Format.count(plan.albums.count, "album"))")
                } footer: {
                    Text("Items are added to albums. Nothing is moved, copied or deleted, and an item already in its album is left as it is. Untick an album to skip it, or open it to untick single items.")
                }
            }

            if !plan.unsortedIDs.isEmpty {
                Section {
                    unsortedLink
                } footer: {
                    Text("Klean was not sure enough about these to file them. Open the list to delete or keep any of them. They are also listed in the Clean Up tab.")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !plan.albums.isEmpty {
                let chosen = chosenAlbums
                let itemCount = chosen.reduce(0) { $0 + $1.assetIDs.count }
                Button {
                    apply(chosen)
                } label: {
                    Text("Add \(Format.count(itemCount, "Item")) to \(Format.count(chosen.count, "Album"))")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(itemCount == 0)
                .padding(.horizontal)
                .padding(.vertical, 10)
                .background(.bar)
            }
        }
    }

    private func albumRow(_ album: PlannedAlbum) -> some View {
        let isIncluded = !excludedAlbums.contains(album.id)
        let included = album.assetIDs.filter { !excludedItems.contains($0) }.count
        return HStack(spacing: 12) {
            Button {
                if isIncluded {
                    excludedAlbums.insert(album.id)
                } else {
                    excludedAlbums.remove(album.id)
                }
            } label: {
                Image(systemName: isIncluded ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isIncluded ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isIncluded ? "Skip \(album.title)" : "Include \(album.title)")

            NavigationLink {
                PlannedAlbumView(album: album, excludedItems: $excludedItems)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: album.category?.symbolName ?? "rectangle.stack")
                        .foregroundStyle(.tint)
                        .frame(width: 26)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(album.title)
                        Text(album.isNew ? "New album" : "Existing album")
                            .font(.caption)
                            .foregroundStyle(album.isNew ? Color.accentColor : Color.secondary)
                    }
                    Spacer()
                    Text(included == album.assetIDs.count
                        ? album.assetIDs.count.formatted()
                        : "\(included.formatted()) of \(album.assetIDs.count.formatted())")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .opacity(isIncluded ? 1 : 0.45)
        }
    }

    private var applyingView: some View {
        VStack(spacing: 16) {
            ProgressView(value: applyTotal > 0 ? Double(applyDone) / Double(applyTotal) : 0)
            Text("Adding items to albums…")
                .font(.headline)
            Text("\(applyDone.formatted()) of \(applyTotal.formatted())")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(32)
    }

    private var doneView: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: result.failedAlbums.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 60))
                .foregroundStyle(result.failedAlbums.isEmpty ? Color.green : Color.orange)
                .accessibilityHidden(true)
            Text(doneTitle)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text(doneDetail)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            if !plan.unsortedIDs.isEmpty {
                NavigationLink {
                    unsortedList
                } label: {
                    Text("Go Through \(Format.count(plan.unsortedIDs.count, "Unsorted Item"))")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            Button {
                dismiss()
            } label: {
                Text("Done")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(24)
    }

    private var doneTitle: String {
        if result.albumsUsed == 0 && !result.failedAlbums.isEmpty {
            return "Could Not Add to Albums"
        }
        if result.addedItems == 0 {
            return "Already Sorted"
        }
        return "Added \(Format.count(result.addedItems, "Item")) to \(Format.count(result.albumsUsed, "Album"))"
    }

    private var doneDetail: String {
        var lines: [String] = []
        if result.addedItems == 0 && result.albumsUsed > 0 {
            lines.append("Every item was already in its album.")
        }
        if result.albumsCreated > 0 {
            lines.append("\(Format.count(result.albumsCreated, "new album")) created.")
        }
        if !result.failedAlbums.isEmpty {
            lines.append("These albums could not be updated: \(result.failedAlbums.joined(separator: ", ")).")
        }
        if lines.isEmpty {
            lines.append("You can find them in the Photos app under Albums.")
        }
        return lines.joined(separator: "\n")
    }

    private var unsortedLink: some View {
        NavigationLink {
            unsortedList
        } label: {
            Label("\(Format.count(plan.unsortedIDs.count, "item")) left unsorted", systemImage: "questionmark.circle")
        }
    }

    /// The items this sort could not place, to delete or keep by hand.
    private var unsortedList: some View {
        UnsortedItemsView(ids: plan.unsortedIDs, title: "Left Unsorted") { handled in
            let gone = Set(handled)
            plan.unsortedIDs.removeAll { gone.contains($0) }
        }
    }

    // MARK: - Actions

    /// The plan as the person left it: unticked albums and items removed.
    private var chosenAlbums: [PlannedAlbum] {
        plan.albums.compactMap { album in
            guard !excludedAlbums.contains(album.id) else { return nil }
            var copy = album
            copy.assetIDs = album.assetIDs.filter { !excludedItems.contains($0) }
            return copy.assetIDs.isEmpty ? nil : copy
        }
    }

    private func apply(_ albums: [PlannedAlbum]) {
        stage = .applying
        applyDone = 0
        applyTotal = albums.reduce(0) { $0 + $1.assetIDs.count }
        Task {
            result = await library.apply(albums) { done, total in
                applyDone = done
                applyTotal = total
            }
            stage = .done
        }
    }
}

/// The items headed for one album, where single items can be unticked.
private struct PlannedAlbumView: View {
    let album: PlannedAlbum
    @Binding var excludedItems: Set<String>
    @EnvironmentObject private var engine: AnalysisEngine

    var body: some View {
        let ids = album.assetIDs
        let included = Binding<Set<String>>(
            get: { Set(ids).subtracting(excludedItems) },
            set: { newValue in
                excludedItems.subtract(ids)
                excludedItems.formUnion(Set(ids).subtracting(newValue))
            }
        )
        SelectableAssetGrid(ids: ids, selection: included, note: { engine.note(for: $0) })
            .navigationTitle(album.title)
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                Text("Ticked items go into this album. Untick any that do not belong. Press and hold an item for a closer look.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity)
                    .background(.bar)
            }
    }
}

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
    /// New albums Apple Intelligence suggested for these items.
    @State private var ideas: [AlbumIdea] = []
    /// Albums the person unticked, by `PlannedAlbum.id`.
    @State private var excludedAlbums: Set<String> = []
    /// Ideas the person ticked, by `AlbumIdea.id`. Ideas start unticked:
    /// no album is made that the person did not choose.
    @State private var includedIdeas: Set<String> = []
    /// Items the person unticked inside an album or idea, by row key. Kept
    /// per row, because an item can be headed for more than one album.
    @State private var excludedItems: [String: Set<String>] = [:]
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
            ideas = await engine.albumIdeas(for: ids)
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
            if plan.albums.isEmpty && ideas.isEmpty {
                ContentUnavailableView(
                    "Nothing to Sort",
                    systemImage: "questionmark.folder",
                    description: Text("Klean could not tell which album \(ids.count == 1 ? "this item belongs" : "these items belong") in, so \(ids.count == 1 ? "it was" : "they were") left alone.")
                )
            }

            if !plan.albums.isEmpty {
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

            if !ideas.isEmpty {
                Section {
                    ForEach(ideas) { idea in
                        ideaRow(idea)
                    }
                } header: {
                    Label("New Album Ideas", systemImage: "sparkles")
                } footer: {
                    Text("Apple Intelligence grouped what your photos show into albums Klean does not have yet. Tick an idea to create it when you tap Add. A photo can be in an idea and in one of the albums above.")
                }
            }

            if !leftUnsorted.isEmpty {
                Section {
                    unsortedLink
                } footer: {
                    Text("Klean was not sure enough about these to file them. Open the list to delete or keep any of them. They are also listed in the Clean Up tab.")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !plan.albums.isEmpty || !ideas.isEmpty {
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
        row(
            key: album.id,
            title: album.title,
            subtitle: album.isNew ? "New album" : "Existing album",
            subtitleIsAccent: album.isNew,
            symbol: album.category?.symbolName ?? "rectangle.stack",
            ids: album.assetIDs,
            isIncluded: !excludedAlbums.contains(album.id)
        ) {
            if excludedAlbums.contains(album.id) {
                excludedAlbums.remove(album.id)
            } else {
                excludedAlbums.insert(album.id)
            }
        }
    }

    private func ideaRow(_ idea: AlbumIdea) -> some View {
        row(
            key: ideaKey(idea),
            title: idea.title,
            subtitle: "New album idea",
            subtitleIsAccent: true,
            symbol: "sparkles",
            ids: idea.assetIDs,
            isIncluded: includedIdeas.contains(idea.id)
        ) {
            if includedIdeas.contains(idea.id) {
                includedIdeas.remove(idea.id)
            } else {
                includedIdeas.insert(idea.id)
            }
        }
    }

    private func ideaKey(_ idea: AlbumIdea) -> String { "idea:" + idea.id }

    private func row(
        key: String,
        title: String,
        subtitle: String,
        subtitleIsAccent: Bool,
        symbol: String,
        ids: [String],
        isIncluded: Bool,
        toggle: @escaping () -> Void
    ) -> some View {
        let excluded = excludedItems[key] ?? []
        let included = ids.filter { !excluded.contains($0) }.count
        return HStack(spacing: 12) {
            Button(action: toggle) {
                Image(systemName: isIncluded ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isIncluded ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isIncluded ? "Skip \(title)" : "Include \(title)")

            NavigationLink {
                PlannedAlbumView(
                    title: title,
                    ids: ids,
                    excludedItems: Binding(
                        get: { excludedItems[key] ?? [] },
                        set: { excludedItems[key] = $0 }
                    )
                )
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: symbol)
                        .foregroundStyle(.tint)
                        .frame(width: 26)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(subtitleIsAccent ? Color.accentColor : Color.secondary)
                    }
                    Spacer()
                    Text(included == ids.count
                        ? ids.count.formatted()
                        : "\(included.formatted()) of \(ids.count.formatted())")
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
            if !leftUnsorted.isEmpty {
                NavigationLink {
                    unsortedList
                } label: {
                    Text("Go Through \(Format.count(leftUnsorted.count, "Unsorted Item"))")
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
            Label("\(Format.count(leftUnsorted.count, "item")) left unsorted", systemImage: "questionmark.circle")
        }
    }

    /// The items this sort could not place, to delete or keep by hand.
    private var unsortedList: some View {
        UnsortedItemsView(ids: leftUnsorted, title: "Left Unsorted") { handled in
            let gone = Set(handled)
            plan.unsortedIDs.removeAll { gone.contains($0) }
        }
    }

    // MARK: - Actions

    /// The plan as the person left it: unticked albums and items removed.
    private var chosenAlbums: [PlannedAlbum] {
        let albums = plan.albums.compactMap { album -> PlannedAlbum? in
            guard !excludedAlbums.contains(album.id) else { return nil }
            let excluded = excludedItems[album.id] ?? []
            var copy = album
            copy.assetIDs = album.assetIDs.filter { !excluded.contains($0) }
            return copy.assetIDs.isEmpty ? nil : copy
        }
        let fromIdeas = ideas.compactMap { idea -> PlannedAlbum? in
            guard includedIdeas.contains(idea.id) else { return nil }
            let excluded = excludedItems[ideaKey(idea)] ?? []
            let ids = idea.assetIDs.filter { !excluded.contains($0) }
            return ids.isEmpty ? nil : PlannedAlbum(title: idea.title, existingAlbumID: nil, category: nil, assetIDs: ids)
        }
        return albums + fromIdeas
    }

    /// Items no ticked album or idea takes.
    private var leftUnsorted: [String] {
        let taken = Set(chosenAlbums.flatMap(\.assetIDs))
        return plan.unsortedIDs.filter { !taken.contains($0) }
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
    let title: String
    let ids: [String]
    @Binding var excludedItems: Set<String>
    @EnvironmentObject private var engine: AnalysisEngine

    var body: some View {
        let included = Binding<Set<String>>(
            get: { Set(ids).subtracting(excludedItems) },
            set: { newValue in
                excludedItems.subtract(ids)
                excludedItems.formUnion(Set(ids).subtracting(newValue))
            }
        )
        SelectableAssetGrid(ids: ids, selection: included, note: { engine.note(for: $0) })
            .navigationTitle(title)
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

import Photos
import SwiftUI

/// The whole library as a grid. Tap items to pick a few, or sort everything.
struct LibraryView: View {
    @EnvironmentObject private var library: PhotoLibrary

    @State private var selection: Set<String> = []
    @State private var isGathering = false
    @State private var sortRequest: SortRequest?

    private struct SortRequest: Identifiable {
        let id = UUID()
        let ids: [String]
    }

    var body: some View {
        // One snapshot for the whole pass, so the cell count and the cells
        // always come from the same fetch.
        let assets = library.assets

        NavigationStack {
            Group {
                if assets.count == 0 {
                    ContentUnavailableView(
                        "Nothing to Show",
                        systemImage: "photo.on.rectangle",
                        description: Text("There are no \(library.filter == .videos ? "videos" : library.filter == .photos ? "photos" : "photos or videos") in your library.")
                    )
                } else {
                    grid(assets)
                }
            }
            .navigationTitle("Library")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Show", selection: $library.filter) {
                        ForEach(PhotoLibrary.Filter.allCases) { filter in
                            Text(filter.title).tag(filter)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 240)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if selection.isEmpty {
                        Button("Select All") { selectAll() }
                            .disabled(assets.count == 0 || isGathering)
                    } else {
                        Button("Deselect") { selection = [] }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if assets.count > 0 {
                    actionBar(total: assets.count)
                }
            }
            .onChange(of: library.filter) {
                // Items picked under one filter may not be visible in another.
                selection = []
            }
            .sheet(item: $sortRequest) { request in
                OrganizeView(ids: request.ids)
            }
            #if DEBUG
            .task {
                // For the screenshots: open the sort plan for everything.
                if UserDefaults.standard.string(forKey: "KleanTab") == "organize" {
                    try? await Task.sleep(for: .seconds(1))
                    startSorting()
                }
            }
            #endif
        }
    }

    private func grid(_ assets: PHFetchResult<PHAsset>) -> some View {
        ScrollView {
            LazyVGrid(columns: SelectableAssetGrid.columns, spacing: 2) {
                ForEach(0..<assets.count, id: \.self) { index in
                    let asset = assets.object(at: index)
                    let id = asset.localIdentifier
                    let isSelected = selection.contains(id)
                    Button {
                        toggle(id)
                    } label: {
                        AssetCell(asset: asset, isSelected: isSelected)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(isSelected ? "Deselect" : "Select", systemImage: isSelected ? "circle" : "checkmark.circle") {
                            toggle(id)
                        }
                        Button("Sort This Item into an Album", systemImage: "rectangle.stack.badge.plus") {
                            sortRequest = SortRequest(ids: [id])
                        }
                    } preview: {
                        AssetPreview(asset: asset)
                    }
                }
            }
        }
    }

    private func actionBar(total: Int) -> some View {
        VStack(spacing: 6) {
            Button {
                startSorting()
            } label: {
                Group {
                    if isGathering {
                        ProgressView()
                    } else if selection.isEmpty {
                        Text("Sort All \(Format.count(total, "Item")) into Albums")
                    } else {
                        Text("Sort \(Format.count(selection.count, "Selected Item")) into Albums")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isGathering)

            Text(selection.isEmpty
                ? "Tap items to sort just those, or sort everything."
                : "Only the selected items will be sorted.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(.bar)
    }

    private func toggle(_ id: String) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }

    private func selectAll() {
        isGathering = true
        Task {
            selection = Set(await library.identifiersOfShownItems())
            isGathering = false
        }
    }

    private func startSorting() {
        isGathering = true
        Task {
            // Library order (newest first), whether it is everything or a
            // hand-picked few.
            let shown = await library.identifiersOfShownItems()
            let chosen = selection
            let ids = chosen.isEmpty ? shown : shown.filter { chosen.contains($0) }
            isGathering = false
            if !ids.isEmpty {
                sortRequest = SortRequest(ids: ids)
            }
        }
    }
}

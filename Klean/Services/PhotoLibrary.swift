import Photos
import SwiftUI

/// The app's view of the photo library: permission, the items to show, the
/// person's albums, and the two operations that change anything (adding items
/// to albums and deleting items).
@MainActor
final class PhotoLibrary: NSObject, ObservableObject {
    enum Filter: String, CaseIterable, Identifiable {
        case all
        case photos
        case videos

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return "All"
            case .photos: return "Photos"
            case .videos: return "Videos"
            }
        }
    }

    @Published private(set) var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    /// The items shown in the library grid, newest first.
    @Published private(set) var assets = PHFetchResult<PHAsset>()
    /// Albums the person created and that items can be added to.
    @Published private(set) var albums: [ExistingAlbum] = []
    /// Goes up every time the library's contents change.
    @Published private(set) var changeCount = 0
    @Published var filter: Filter = .all {
        didSet {
            if filter != oldValue { reloadAssets() }
        }
    }

    private var collectionsByID: [String: PHAssetCollection] = [:]
    private var isObserving = false

    override init() {
        super.init()
        if status == .authorized { start() }
    }

    // MARK: - Permission

    func requestAccess() async {
        let granted = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        status = granted
        if granted == .authorized { start() }
    }

    /// Picks up a permission change made in the Settings app.
    func refreshStatus() {
        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard current != status else { return }
        status = current
        if current == .authorized { start() }
    }

    private func start() {
        if !isObserving {
            PHPhotoLibrary.shared().register(self)
            isObserving = true
        }
        reloadAssets()
        reloadAlbums()
    }

    // MARK: - Reading

    private func reloadAssets() {
        guard status == .authorized else { return }
        assets = PHAsset.fetchAssets(with: Self.fetchOptions(for: filter))
    }

    private func reloadAlbums() {
        guard status == .authorized else { return }
        let result = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        var list: [ExistingAlbum] = []
        var collections: [String: PHAssetCollection] = [:]
        result.enumerateObjects { collection, _, _ in
            guard collection.canPerform(.addContent),
                  let title = collection.localizedTitle,
                  !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { return }
            let estimate = collection.estimatedAssetCount
            list.append(ExistingAlbum(
                id: collection.localIdentifier,
                title: title,
                itemCount: estimate == NSNotFound ? 0 : estimate
            ))
            collections[collection.localIdentifier] = collection
        }
        albums = list
        collectionsByID = collections
    }

    nonisolated static func fetchOptions(for filter: Filter) -> PHFetchOptions {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        // Only the person's own library: items in shared albums cannot be
        // filed or deleted.
        options.includeAssetSourceTypes = [.typeUserLibrary]
        switch filter {
        case .all:
            options.predicate = NSPredicate(
                format: "mediaType == %d OR mediaType == %d",
                PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue
            )
        case .photos:
            options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        case .videos:
            options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
        }
        return options
    }

    /// Identifiers of every item currently shown, newest first.
    func identifiersOfShownItems() async -> [String] {
        let result = assets
        return await Task.detached(priority: .userInitiated) { () -> [String] in
            var ids: [String] = []
            ids.reserveCapacity(result.count)
            result.enumerateObjects { asset, _, _ in ids.append(asset.localIdentifier) }
            return ids
        }.value
    }

    #if DEBUG
    /// Items the self-check wants to be missing, as if they were deleted in
    /// Photos. iOS asks a person before it really deletes anything.
    nonisolated static let concealed = Box<Set<String>>([])
    #endif

    /// Looks up items by identifier and returns them in the order asked for.
    /// Identifiers that no longer exist are skipped.
    nonisolated static func assets(withIdentifiers ids: [String]) -> [PHAsset] {
        guard !ids.isEmpty else { return [] }
        #if DEBUG
        let ids = ids.filter { !concealed.value.contains($0) }
        #endif
        var found: [String: PHAsset] = [:]
        found.reserveCapacity(ids.count)
        // Looked up in slices: one enormous identifier list is slow to match.
        for start in stride(from: 0, to: ids.count, by: 500) {
            let slice = Array(ids[start..<min(start + 500, ids.count)])
            PHAsset.fetchAssets(withLocalIdentifiers: slice, options: nil).enumerateObjects { asset, _, _ in
                found[asset.localIdentifier] = asset
            }
        }
        return ids.compactMap { found[$0] }
    }

    // MARK: - Filing into albums

    struct ApplyResult: Equatable {
        var addedItems = 0
        var albumsCreated = 0
        var albumsUsed = 0
        /// Titles of albums that could not be created or added to.
        var failedAlbums: [String] = []
    }

    /// Carries out a sorting plan: creates the albums that are missing and
    /// adds each item to its album. Nothing is moved or removed; an item that
    /// is already in its album is left as it is.
    func apply(_ plan: [PlannedAlbum], progress: @escaping @MainActor (_ done: Int, _ total: Int) -> Void) async -> ApplyResult {
        var result = ApplyResult()
        let total = plan.reduce(0) { $0 + $1.assetIDs.count }
        var done = 0
        progress(0, total)

        for album in plan where !album.assetIDs.isEmpty {
            do {
                let (collection, wasCreated) = try await resolveCollection(for: album)
                let ids = album.assetIDs
                // Oldest first, so the album reads in the order things happened.
                let toAdd = await Task.detached(priority: .userInitiated) { () -> [PHAsset] in
                    var present: Set<String> = []
                    PHAsset.fetchAssets(in: collection, options: nil).enumerateObjects { asset, _, _ in
                        present.insert(asset.localIdentifier)
                    }
                    let missing = ids.filter { !present.contains($0) }
                    return Array(PhotoLibrary.assets(withIdentifiers: missing).reversed())
                }.value

                for start in stride(from: 0, to: toAdd.count, by: 400) {
                    let batch = Array(toAdd[start..<min(start + 400, toAdd.count)])
                    try await PHPhotoLibrary.shared().performChanges {
                        PHAssetCollectionChangeRequest(for: collection)?.addAssets(batch as NSArray)
                    }
                    result.addedItems += batch.count
                }
                if wasCreated { result.albumsCreated += 1 }
                result.albumsUsed += 1
            } catch {
                result.failedAlbums.append(album.title)
            }
            done += album.assetIDs.count
            progress(done, total)
        }

        reloadAlbums()
        return result
    }

    /// Finds the album a planned album refers to, creating it when needed.
    private func resolveCollection(for album: PlannedAlbum) async throws -> (PHAssetCollection, wasCreated: Bool) {
        if let id = album.existingAlbumID, let existing = collectionsByID[id] {
            return (existing, false)
        }
        // The plan may be a little old: use an album of that title if one has
        // appeared since, rather than making a second one.
        reloadAlbums()
        let key = AlbumTitle.normalize(album.title)
        if let match = albums.first(where: { AlbumTitle.normalize($0.title) == key }),
           let existing = collectionsByID[match.id] {
            return (existing, false)
        }

        let placeholderID = Box<String?>(nil)
        let title = album.title
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
            placeholderID.value = request.placeholderForCreatedAssetCollection.localIdentifier
        }
        guard let id = placeholderID.value,
              let created = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
        else {
            throw LibraryError.albumNotCreated
        }
        collectionsByID[id] = created
        return (created, true)
    }

    // MARK: - Deleting

    enum DeleteOutcome: Equatable {
        /// What is gone now, and what iOS does not let Klean delete, such as
        /// items synced from a computer.
        case deleted([String], refused: [String])
        /// The person tapped "Don't Allow" on the system confirmation.
        case declined
        case failed(String)
    }

    /// Asks iOS to delete items. iOS always shows its own confirmation first,
    /// and deleted items stay in Recently Deleted for 30 days.
    func delete(ids: [String]) async -> DeleteOutcome {
        let (targets, refused) = await Task.detached(priority: .userInitiated) { () -> ([PHAsset], [String]) in
            let assets = PhotoLibrary.assets(withIdentifiers: ids)
            return (
                assets.filter { $0.canPerform(.delete) },
                assets.filter { !$0.canPerform(.delete) }.map(\.localIdentifier)
            )
        }.value
        let gone = ids.filter { !refused.contains($0) }
        guard !targets.isEmpty else { return .deleted(gone, refused: refused) }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(targets as NSArray)
            }
            return .deleted(gone, refused: refused)
        } catch {
            let nsError = error as NSError
            // PHPhotosError.userCancelled: the person said no to the system prompt.
            if nsError.domain == "PHPhotosErrorDomain" && nsError.code == 3072 {
                return .declined
            }
            return .failed(error.localizedDescription)
        }
    }
}

extension PhotoLibrary: PHPhotoLibraryChangeObserver {
    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor in
            if let details = changeInstance.changeDetails(for: self.assets) {
                self.assets = details.fetchResultAfterChanges
            }
            self.reloadAlbums()
            self.changeCount += 1
        }
    }
}

enum LibraryError: Error {
    case albumNotCreated
}

/// A mutable value that can be captured by a closure that runs elsewhere.
final class Box<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value

    init(_ value: Value) { stored = value }

    var value: Value {
        get {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            stored = newValue
        }
    }
}

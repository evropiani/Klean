import Photos
import SwiftUI
import UIKit

/// Items suggested for deletion for one reason.
struct CleanupGroup: Identifiable, Equatable, Sendable {
    var reason: CleanupReason
    /// Newest first.
    var ids: [String]
    /// The ones Klean is sure enough about to tick in advance.
    var preselected: Set<String>

    var id: CleanupReason { reason }
}

/// Runs the analysis of library items and keeps the results: which album each
/// item belongs in and which items are suggested for deletion.
///
/// Analysis has three steps, each only for the items that still need it:
/// 1. what the library already knows (screenshots, selfies and so on),
/// 2. Apple's on-device image analysis, a few hundredths of a second each,
/// 3. the on-device Apple Intelligence model for whatever is still unclear,
///    a few seconds each, which the person can skip.
@MainActor
final class AnalysisEngine: ObservableObject {
    enum Phase: Equatable {
        case idle
        case preparing
        case analyzing
        case askingIntelligence
        case suggestingAlbums
        case finishing
    }

    struct Progress: Equatable {
        var phase: Phase = .idle
        var done = 0
        var total = 0
        /// How long one item is taking in this phase, once measured.
        var secondsPerItem: Double?

        var fraction: Double {
            total > 0 ? min(1, Double(done) / Double(total)) : 0
        }

        var secondsRemaining: Double? {
            guard let secondsPerItem, done > 0 else { return nil }
            return secondsPerItem * Double(max(0, total - done))
        }
    }

    @Published private(set) var progress = Progress()
    @Published private(set) var isLoaded = false
    /// How many items have been analysed so far, across all scans.
    @Published private(set) var analyzedCount = 0
    @Published private(set) var suggestions: [CleanupGroup] = CleanupReason.allCases.map {
        CleanupGroup(reason: $0, ids: [], preselected: [])
    }
    /// Analysed items Klean could not file, that are in none of the person's
    /// albums and not listed in a group above. Newest first.
    @Published private(set) var unsortedIDs: [String] = []

    var isRunning: Bool { progress.phase != .idle }

    private let library: PhotoLibrary
    private let settings: AppSettings
    private let store = AnalysisStore()

    private var records: [String: AnalysisRecord] = [:]
    private var keptIDs: Set<String> = []
    private var duplicateGroups: [DuplicateGroup] = []
    /// The closer look at the items that may be copies, by identifier.
    private var details: [String: PictureDetail] = [:]
    /// Analysed items that were edited since, so what is known about them
    /// may be out of date. The next scan looks at them again.
    private var changedIDs: Set<String> = []
    private var updateTask: Task<Void, Never>?
    private var cancelRequested = false
    private var skipIntelligenceRequested = false
    private var suggestionGeneration = 0

    init(library: PhotoLibrary, settings: AppSettings) {
        self.library = library
        self.settings = settings
    }

    // MARK: - Loading and saving

    /// Reads earlier results from disk. Safe to call more than once.
    func load() async {
        guard !isLoaded else { return }
        // Folders made before 0.4.1 are still in the backups.
        await store.leaveOutOfBackups()
        let loaded = await store.loadRecords()
        let looks = await store.loadDetails()
        keptIDs = await store.loadKept()

        // An analysis may have started while the files were being read.
        records = loaded.merging(records) { _, newer in newer }
        details = looks.merging(details) { _, newer in newer }
        analyzedCount = records.count
        isLoaded = true
        await update()
    }

    // MARK: - Keeping up with the library

    /// Brings everything in line with the library as it is now: forgets items
    /// that are gone, reads the hearts again, notices edited pictures, and
    /// works out the duplicates and the suggestions afresh. Call it whenever
    /// the library changed. Without this, the last copy of a picture would
    /// stay suggested after the better one was deleted in Photos.
    func update() async {
        // One after the other, so an older run never overwrites a newer one.
        let earlier = updateTask
        let task = Task {
            await earlier?.value
            guard self.isLoaded else { return }
            await self.compareWithLibrary()
            // Finding duplicates can take a moment; show the rest first.
            await self.refreshSuggestions()
            await self.recomputeDuplicates()
            await self.refreshSuggestions()
        }
        updateTask = task
        await task.value
    }

    private func compareWithLibrary() async {
        let known = records.mapValues(\.facts)
        guard !known.isEmpty, library.status == .authorized else { return }
        let found = await Task.detached(priority: .userInitiated) {
            AnalysisWorker.compareWithLibrary(known)
        }.value
        for id in found.gone {
            records[id] = nil
            details[id] = nil
        }
        for (id, isFavorite) in found.favorites {
            records[id]?.facts.isFavorite = isFavorite
        }
        changedIDs = found.changed
        analyzedCount = records.count
    }

    private func persist() {
        let snapshot = records
        let store = self.store
        Task.detached(priority: .utility) {
            await store.save(records: snapshot)
        }
    }

    /// Throws away all analysis results, so everything is analysed afresh.
    func clearCache() async {
        guard !isRunning else { return }
        records = [:]
        duplicateGroups = []
        details = [:]
        changedIDs = []
        analyzedCount = 0
        await store.removeRecords()
        await refreshSuggestions()
    }

    // MARK: - Analysing

    /// Analyses the given items, skipping any already done and not edited
    /// since. Returns when the work is finished, cancelled, or (for the Apple
    /// Intelligence step) skipped. If another analysis is running, this one
    /// starts after it.
    func analyze(ids: [String]) async {
        // One analysis at a time: wait for a running one, which may well be
        // covering the same items.
        while isRunning {
            try? await Task.sleep(for: .milliseconds(250))
            if Task.isCancelled { return }
        }
        cancelRequested = false
        skipIntelligenceRequested = false
        progress = Progress(phase: .preparing)
        // A long scan should not be cut short by the screen locking.
        UIApplication.shared.isIdleTimerDisabled = true
        defer {
            UIApplication.shared.isIdleTimerDisabled = false
            progress = Progress()
        }

        await load()
        await compareWithLibrary()

        let pending = ids.filter { records[$0] == nil || changedIDs.contains($0) }
        if !pending.isEmpty {
            let context = await Task.detached(priority: .userInitiated) { () -> LibraryContext in
                LibraryContext.load()
            }.value
            await runImageAnalysis(pending, context: context)
        }
        if !cancelRequested {
            await runIntelligence(ids)
        }

        progress = Progress(phase: .finishing)
        persist()
        await update()
    }

    /// Stops the current analysis. Items already analysed are kept.
    func cancel() {
        cancelRequested = true
    }

    /// Moves on without waiting for Apple Intelligence to finish. Items it
    /// did not get to are handled with what the fast analysis found.
    func skipIntelligence() {
        skipIntelligenceRequested = true
    }

    private func runImageAnalysis(_ ids: [String], context: LibraryContext) async {
        progress = Progress(phase: .analyzing, done: 0, total: ids.count)
        let started = Date()
        var lastSave = Date()
        var done = 0

        // Leave a couple of cores for the interface.
        let width = max(2, min(4, ProcessInfo.processInfo.activeProcessorCount - 2))
        let results = AsyncStream<AnalysisRecord?> { continuation in
            let producer = Task.detached(priority: .userInitiated) {
                await withTaskGroup(of: AnalysisRecord?.self) { group in
                    var next = 0
                    while next < min(width, ids.count) {
                        let id = ids[next]
                        next += 1
                        group.addTask { await AnalysisWorker.analyzeItem(id: id, context: context) }
                    }
                    for await record in group {
                        continuation.yield(record)
                        if Task.isCancelled { break }
                        if next < ids.count {
                            let id = ids[next]
                            next += 1
                            group.addTask { await AnalysisWorker.analyzeItem(id: id, context: context) }
                        }
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in producer.cancel() }
        }

        for await record in results {
            done += 1
            if var record {
                let id = record.facts.id
                // Edited, but still much the same picture: what Apple
                // Intelligence said about it holds.
                if let before = records[id], let old = before.signals?.hash, let new = record.signals?.hash,
                   old.distance(to: new) <= 2 {
                    record.verdict = before.verdict
                    record.verdictDeclined = before.verdictDeclined
                }
                records[id] = record
                changedIDs.remove(id)
            }
            if done % 10 == 0 || done == ids.count {
                progress.done = done
                progress.secondsPerItem = Date().timeIntervalSince(started) / Double(done)
                analyzedCount = records.count
            }
            if Date().timeIntervalSince(lastSave) > 60 {
                lastSave = Date()
                persist()
            }
            if cancelRequested { break }
        }
        analyzedCount = records.count
    }

    private func runIntelligence(_ ids: [String]) async {
        let mode = settings.intelligenceMode
        guard mode != .off, IntelligenceAnalyzer.availability.isAvailable else { return }

        let candidates = ids.filter { id in
            records[id].map { IntelligencePolicy.needsVerdict($0, mode: mode) } ?? false
        }
        guard !candidates.isEmpty else { return }
        // Possible memes first: the answer decides what is suggested for
        // deletion, so they matter most if the person skips ahead.
        let memesFirst = candidates.filter { records[$0].map(IntelligencePolicy.isUncertainMeme) ?? false }
            + candidates.filter { !(records[$0].map(IntelligencePolicy.isUncertainMeme) ?? false) }

        let albums = IntelligencePolicy.albumChoices(
            enabledCategories: settings.enabledCategories,
            existingAlbums: library.albums,
            includeExistingAlbums: settings.matchExistingAlbums
        )

        progress = Progress(phase: .askingIntelligence, done: 0, total: memesFirst.count)
        let started = Date()
        var lastSave = Date()
        var failuresInARow = 0

        for (index, id) in memesFirst.enumerated() {
            if cancelRequested || skipIntelligenceRequested { break }
            guard let record = records[id] else { continue }

            if let picture = await AnalysisWorker.loadPicture(id: id) {
                do {
                    let verdict = try await IntelligenceAnalyzer.verdict(
                        for: picture.image,
                        orientation: picture.orientation,
                        isVideoFrame: record.facts.kind == .video,
                        albums: albums
                    )
                    records[id]?.verdict = verdict
                    failuresInARow = 0
                } catch IntelligenceError.declined {
                    records[id]?.verdictDeclined = true
                    failuresInARow = 0
                } catch {
                    // Several failures in a row mean the model is busy or
                    // has become unavailable; carry on without it.
                    failuresInARow += 1
                    if failuresInARow >= 4 { break }
                }
            }

            progress.done = index + 1
            progress.secondsPerItem = Date().timeIntervalSince(started) / Double(index + 1)
            if Date().timeIntervalSince(lastSave) > 60 {
                lastSave = Date()
                persist()
            }
        }
    }

    private func recomputeDuplicates() async {
        let snapshot = records
        let known = details
        let found = await Task.detached(priority: .userInitiated) {
            await AnalysisWorker.findDuplicates(in: snapshot, details: known)
        }.value
        duplicateGroups = found.groups
        if found.details != details {
            details = found.details
            let store = self.store
            Task.detached(priority: .utility) {
                await store.save(details: found.details)
            }
        }
    }

    // MARK: - Sorting

    /// Works out where each of the given items would be filed.
    func plan(for ids: [String]) async -> OrganizePlan {
        let snapshot = records
        let options = settings.classifierOptions
        let albums = library.albums
        return await Task.detached(priority: .userInitiated) { () -> OrganizePlan in
            let items = ids.map { id in
                (id: id, target: snapshot[id].flatMap { Classifier.classify($0, options: options).target })
            }
            return OrganizePlanner.plan(items: items, existingAlbums: albums)
        }.value
    }

    /// Something that turns label counts into album proposals. Normally the
    /// on-device language model; the self-check passes a stand-in.
    typealias AlbumProposer = @Sendable (_ labels: [AlbumIdeas.LabelCount], _ avoid: [String]) async -> [AlbumProposal]

    /// New albums Apple Intelligence suggests for the given items, beyond
    /// Klean's built-in ones and the person's own. Empty when the feature is
    /// off, Apple Intelligence cannot be used, or nothing convincing came up.
    func albumIdeas(for ids: [String], proposer: AlbumProposer? = nil) async -> [AlbumIdea] {
        let ask: AlbumProposer
        if let proposer {
            ask = proposer
        } else {
            guard settings.suggestNewAlbums, IntelligenceAnalyzer.availability.isAvailable else { return [] }
            ask = { labels, avoid in await IntelligenceAnalyzer.proposeAlbums(labels: labels, avoid: avoid) }
        }

        // Extra copies of duplicates are suggested for deletion, so they do
        // not belong in a new album either. Ones that only look alike do.
        let extras = Set(duplicateGroups.flatMap(\.certain))
        let candidates = AlbumIdeas.candidates(ids.compactMap { records[$0] }, excluded: extras, options: settings.classifierOptions)
        let labels = AlbumIdeas.labelCounts(candidates)
        guard !labels.isEmpty else { return [] }

        let previous = progress
        progress = Progress(phase: .suggestingAlbums)
        defer { progress = previous.phase == .idle ? Progress() : previous }

        let albums = library.albums
        let proposals = await ask(labels, AlbumIdeas.takenTitles(existingAlbums: albums))
        return AlbumIdeas.ideas(from: proposals, candidates: candidates, existingAlbums: albums)
    }

    #if DEBUG
    /// The copies that stay when these extra ones go, for the self-check.
    func betterCopies(of extras: [String]) -> [String] {
        duplicateGroups.filter { !$0.certain.isDisjoint(with: extras) }.map(\.keep)
    }
    #endif

    /// What analysis found for an item, or nil if it has not been analysed.
    func record(for id: String) -> AnalysisRecord? {
        records[id]
    }

    /// Where the rules put an item, or nil if it has not been analysed.
    func classification(for id: String) -> Classification? {
        records[id].map { Classifier.classify($0, options: settings.classifierOptions) }
    }

    /// A short description of why an item was classified the way it was.
    func note(for id: String) -> String? {
        guard let record = records[id] else { return nil }
        if let subject = record.verdict?.subject, !subject.isEmpty {
            return "Apple Intelligence: \(subject)"
        }
        let labels = (record.signals?.labels ?? []).prefix(3).map { $0.id.replacingOccurrences(of: "_", with: " ") }
        return labels.isEmpty ? nil : "Looks like: " + labels.joined(separator: ", ")
    }

    // MARK: - Deletion suggestions

    /// Rebuilds the deletion suggestions from the library and the analysis
    /// results.
    func refreshSuggestions() async {
        suggestionGeneration += 1
        let generation = suggestionGeneration
        let snapshot = records
        let kept = keptIDs
        let options = settings.classifierOptions
        let duplicates = duplicateGroups
        let changed = changedIDs
        let lists = await Task.detached(priority: .userInitiated) { () -> AnalysisWorker.Lists in
            AnalysisWorker.buildLists(records: snapshot, kept: kept, changed: changed, options: options, duplicates: duplicates)
        }.value
        // A newer refresh started while this one was working; let it win.
        if generation == suggestionGeneration {
            suggestions = lists.groups
            unsortedIDs = lists.unsorted
        }
    }

    /// Marks items as ones to keep, so they are neither suggested for deletion
    /// nor listed as unsorted again.
    func keep(ids: [String]) async {
        keptIDs.formUnion(ids)
        let kept = keptIDs
        await store.save(kept: kept)
        await refreshSuggestions()
    }

    /// Brings every kept item back into the suggestions.
    func forgetKeptItems() async {
        keptIDs = []
        await store.save(kept: [])
        await refreshSuggestions()
    }

    var keptCount: Int { keptIDs.count }

    /// Call after items were deleted from the library.
    func didDelete(ids: [String]) async {
        for id in ids {
            records[id] = nil
            details[id] = nil
        }
        analyzedCount = records.count
        persist()
        await update()
    }

    /// Which of these items may still be deleted for the reason they were
    /// suggested. Asked right before deleting, because the library can change
    /// at any moment: a heart, an edit, or the better copy deleted in Photos
    /// or on another device.
    func stillSuggested(_ ids: [String], for reason: CleanupReason) async -> [String] {
        let groups = duplicateGroups
        let looks = details
        let facts = reason == .meme ? records.mapValues(\.facts) : [:]
        return await Task.detached(priority: .userInitiated) { () -> [String] in
            if reason == .duplicate {
                return AnalysisWorker.stillDuplicates(ids, groups: groups, details: looks)
            }
            // What iOS calls a screenshot or a recording stays one, edited or not.
            let fine = Set(PhotoLibrary.assets(withIdentifiers: ids).filter { asset in
                !asset.isFavorite && (facts[asset.localIdentifier].map { asset.isSameVersion(as: $0) } ?? true)
            }.map(\.localIdentifier))
            return ids.filter { fine.contains($0) }
        }.value
    }
}

/// The parts of analysis that run off the main thread. Nothing here touches
/// the engine's state: each function takes what it needs and returns a value.
enum AnalysisWorker {
    private static let workQueue = DispatchQueue(label: "klean.analysis", qos: .userInitiated, attributes: .concurrent)

    static func analyzeItem(id: String, context: LibraryContext) async -> AnalysisRecord? {
        await withCheckedContinuation { continuation in
            workQueue.async {
                continuation.resume(returning: analyzeItemBlocking(id: id, context: context))
            }
        }
    }

    static func analyzeItemBlocking(id: String, context: LibraryContext) -> AnalysisRecord? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        let facts = FactsBuilder.facts(for: asset, context: context)
        var record = AnalysisRecord(facts: facts)
        // iOS has already said what these are; no need to look at them.
        if facts.isScreenshot || facts.isScreenRecording { return record }

        // Reading text is the slowest step and only matters for pictures
        // that might be memes or documents saved from elsewhere. Those are
        // loaded larger, because small print is unreadable in a thumbnail and
        // a page of text would then pass for a picture with a short caption.
        let readsText = facts.kind == .photo && !facts.isCameraMade
        // No picture on the device right now (it lives only in iCloud):
        // leave the item for a later scan instead of recording a blank.
        guard let image = ImageLoader.analysisImage(for: asset, maxPixel: readsText ? 1280 : 512),
              let cgImage = image.cgImage
        else { return nil }
        record.signals = VisionAnalyzer.analyze(
            cgImage,
            orientation: CGImagePropertyOrientation(image.imageOrientation),
            includeText: readsText
        )
        return record
    }

    struct Picture: @unchecked Sendable {
        var image: CGImage
        var orientation: CGImagePropertyOrientation
    }

    static func loadPicture(id: String) async -> Picture? {
        await withCheckedContinuation { continuation in
            workQueue.async {
                guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject,
                      let image = ImageLoader.analysisImage(for: asset),
                      let cgImage = image.cgImage
                else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: Picture(
                    image: cgImage,
                    orientation: CGImagePropertyOrientation(image.imageOrientation)
                ))
            }
        }
    }

    /// What has changed in the library for items that were analysed.
    struct LibraryChanges: Sendable {
        var gone: [String] = []
        /// Items whose heart is not as noted, with how it is now.
        var favorites: [String: Bool] = [:]
        /// Items that were edited since they were analysed.
        var changed: Set<String> = []
    }

    static func compareWithLibrary(_ known: [String: AssetFacts]) -> LibraryChanges {
        var found = LibraryChanges()
        var gone = Set(known.keys)
        for asset in PhotoLibrary.assets(withIdentifiers: Array(known.keys)) {
            let id = asset.localIdentifier
            gone.remove(id)
            guard let facts = known[id] else { continue }
            if asset.isFavorite != facts.isFavorite { found.favorites[id] = asset.isFavorite }
            if !asset.isSameVersion(as: facts) { found.changed.insert(id) }
        }
        found.gone = Array(gone)
        return found
    }

    /// Finds copies in two steps: the fingerprints from the analysis say
    /// which few items may be copies, and a closer look at those, at the
    /// pictures as they are now, says which really are.
    static func findDuplicates(
        in records: [String: AnalysisRecord],
        details known: [String: PictureDetail]
    ) async -> (groups: [DuplicateGroup], details: [String: PictureDetail]) {
        let candidates = records.values.compactMap { record -> DuplicateFinder.Candidate? in
            guard let hash = record.signals?.hash else { return nil }
            return DuplicateFinder.Candidate(facts: record.facts, hash: hash)
        }
        let rough = DuplicateFinder.groups(in: candidates)
        guard !rough.isEmpty else { return ([], [:]) }

        var details: [String: PictureDetail] = [:]
        var toLookAt: [String] = []
        for asset in PhotoLibrary.assets(withIdentifiers: rough.flatMap(\.all)) {
            let id = asset.localIdentifier
            if let detail = known[id], AssetFacts.isSameEdit(detail.editedAt, asset.editedAt) {
                details[id] = detail
            } else {
                toLookAt.append(id)
            }
        }
        await withTaskGroup(of: (String, PictureDetail?).self) { group in
            var waiting = toLookAt.makeIterator()
            for _ in 0..<4 {
                guard let id = waiting.next() else { break }
                group.addTask { (id, await PictureLook.detail(id: id)) }
            }
            for await (id, detail) in group {
                details[id] = detail
                if let next = waiting.next() {
                    group.addTask { (next, await PictureLook.detail(id: next)) }
                }
            }
        }

        let facts = Dictionary(uniqueKeysWithValues: rough.flatMap(\.all).compactMap { id in
            records[id].map { (id, $0.facts) }
        })
        return (rough.flatMap { DuplicateFinder.refine($0, facts: facts, details: details) }, details)
    }

    /// The extra copies that have no heart and whose better copy is still
    /// there, with neither of them edited since they were compared.
    static func stillDuplicates(
        _ ids: [String],
        groups: [DuplicateGroup],
        details: [String: PictureDetail]
    ) -> [String] {
        let asked = Set(ids)
        var better: [String: String] = [:]
        for group in groups {
            for id in group.extras where asked.contains(id) { better[id] = group.keep }
        }
        var untouched: Set<String> = []
        var favorites: Set<String> = []
        for asset in PhotoLibrary.assets(withIdentifiers: Array(asked.union(better.values))) {
            let id = asset.localIdentifier
            if asset.isFavorite { favorites.insert(id) }
            if let detail = details[id], !AssetFacts.isSameEdit(detail.editedAt, asset.editedAt) { continue }
            untouched.insert(id)
        }
        return ids.filter { id in
            guard let keep = better[id] else { return false }
            return untouched.contains(id) && untouched.contains(keep) && !favorites.contains(id)
        }
    }

    /// The lists shown in the Clean Up tab.
    struct Lists: Sendable {
        var groups: [CleanupGroup]
        var unsorted: [String]
    }

    static func buildLists(
        records: [String: AnalysisRecord],
        kept: Set<String>,
        changed: Set<String>,
        options: Classifier.Options,
        duplicates: [DuplicateGroup]
    ) -> Lists {
        // Screenshots and screen recordings come straight from the library,
        // so they are listed even before anything has been analysed.
        var screenshots: [String] = []
        var screenshotSet: Set<String> = []
        let screenshotOptions = PhotoLibrary.fetchOptions(for: .photos)
        screenshotOptions.predicate = NSPredicate(
            format: "(mediaSubtypes & %d) != 0",
            Int(PHAssetMediaSubtype.photoScreenshot.rawValue)
        )
        PHAsset.fetchAssets(with: screenshotOptions).enumerateObjects { asset, _, _ in
            let id = asset.localIdentifier
            guard !asset.isFavorite, !kept.contains(id) else { return }
            screenshots.append(id)
            screenshotSet.insert(id)
        }

        var recordings: [String] = []
        var recordingSet: Set<String> = []
        let recordingOptions = PHFetchOptions()
        recordingOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .smartAlbumScreenRecordings, options: nil)
            .enumerateObjects { album, _, _ in
                PHAsset.fetchAssets(in: album, options: recordingOptions).enumerateObjects { asset, _, _ in
                    let id = asset.localIdentifier
                    guard !asset.isFavorite, !kept.contains(id), !recordingSet.contains(id) else { return }
                    recordings.append(id)
                    recordingSet.insert(id)
                }
            }

        // Everything else comes from the analysis results.
        var receivedScreenshots: [AssetFacts] = []
        var analysedRecordings: [AssetFacts] = []
        var memes: [AssetFacts] = []
        var confidentMemes: Set<String> = []
        // An edited picture may no longer be what it was taken for, so it is
        // not suggested again until a scan has looked at it.
        for (id, record) in records where !kept.contains(id) && !changed.contains(id) {
            let classification = Classifier.classify(record, options: options)
            switch classification.cleanup {
            case .screenshot where !screenshotSet.contains(id):
                receivedScreenshots.append(record.facts)
            case .screenRecording where !recordingSet.contains(id):
                analysedRecordings.append(record.facts)
            case .meme:
                memes.append(record.facts)
                if classification.isConfidentCleanup { confidentMemes.insert(id) }
            default:
                break
            }
        }

        let duplicateExtras = DuplicateFinder.extrasToSuggest(in: duplicates, kept: kept, records: records)

        // Unsorted: whatever is left once the groups above have taken their
        // share and the items the person already filed into one of their own
        // albums are set aside.
        var inAlbums: Set<String> = []
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
            .enumerateObjects { album, _, _ in
                PHAsset.fetchAssets(in: album, options: nil).enumerateObjects { asset, _, _ in
                    inAlbums.insert(asset.localIdentifier)
                }
            }
        let listed = Set(screenshots + recordings)
            .union((receivedScreenshots + analysedRecordings + memes + duplicateExtras).map(\.id))
        let unsorted = UnsortedItems.ids(
            records: records,
            kept: kept,
            excluded: inAlbums.union(listed),
            options: options
        )

        // Analysis results can outlive the items they describe, and a heart
        // may have been added since.
        let suggested = (receivedScreenshots + analysedRecordings + memes + duplicateExtras).map(\.id)
        var existing: Set<String> = []
        var favorites: Set<String> = []
        for asset in PhotoLibrary.assets(withIdentifiers: suggested + unsorted) {
            existing.insert(asset.localIdentifier)
            if asset.isFavorite { favorites.insert(asset.localIdentifier) }
        }
        func newestFirst(_ facts: [AssetFacts]) -> [String] {
            facts
                .filter { existing.contains($0.id) && !favorites.contains($0.id) }
                .sorted(by: AssetFacts.newestFirst)
                .map(\.id)
        }

        // True copies first, ticked; what only looks alike after them.
        let certain = Set(duplicates.flatMap(\.certain))
        let copyIDs = newestFirst(duplicateExtras.filter { certain.contains($0.id) })
        let alikeIDs = newestFirst(duplicateExtras.filter { !certain.contains($0.id) })
        let recordingIDs = newestFirst(analysedRecordings)
        let memeIDs = newestFirst(memes)
        let groups = [
            CleanupGroup(
                reason: .screenshot,
                // Ones iOS flagged are certain; ones recognised by their look
                // are listed after them and left unticked.
                ids: screenshots + newestFirst(receivedScreenshots),
                preselected: screenshotSet
            ),
            CleanupGroup(
                reason: .screenRecording,
                ids: recordings + recordingIDs,
                preselected: recordingSet.union(recordingIDs)
            ),
            CleanupGroup(
                reason: .meme,
                ids: memeIDs,
                preselected: confidentMemes.intersection(memeIDs)
            ),
            CleanupGroup(
                reason: .duplicate,
                ids: copyIDs + alikeIDs,
                preselected: Set(copyIDs)
            ),
        ]
        return Lists(groups: groups, unsorted: unsorted.filter { existing.contains($0) })
    }
}

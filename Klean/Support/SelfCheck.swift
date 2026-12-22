#if DEBUG
import Foundation
import Photos

/// A developer aid, compiled into debug builds only.
///
/// Launching with `-KleanSelfCheck YES` runs the whole sort flow against the
/// current library with nobody touching the screen: analyse everything, build
/// the plan, add the items to their albums, then write what happened to
/// `Documents/selfcheck.json`. The simulator job in CI uses this to confirm
/// that the app does real work on a small known library, since a successful
/// build says nothing about that.
@MainActor
enum SelfCheck {
    nonisolated static var isRequested: Bool {
        UserDefaults.standard.bool(forKey: "KleanSelfCheck")
    }

    private struct Report: Encodable {
        struct Item: Encodable {
            var filename: String?
            var record: AnalysisRecord?
            var album: String?
            var suggestedForDeletion: String?
            var preselected: Bool
            var memeScore: Double?
        }

        struct PlanEntry: Encodable {
            var title: String
            var isNew: Bool
            var itemCount: Int
        }

        struct Suggestion: Encodable {
            var reason: String
            var itemCount: Int
            var preselectedCount: Int
            var filenames: [String]
        }

        var itemCount: Int
        var analysedCount: Int
        var intelligence: String
        var items: [Item]
        var plan: [PlanEntry]
        var unsortedCount: Int
        var addedItems: Int
        var albumsCreated: Int
        var failedAlbums: [String]
        var albumsAfterwards: [String: Int]
        var suggestions: [Suggestion]
        /// The Clean Up tab's Unsorted list after sorting, by file name.
        var unsorted: [String]
        /// The item the check kept from that list, and the list afterwards.
        var keptFromUnsorted: String?
        var unsortedAfterKeep: [String]

        struct VideoCheck: Encodable {
            var filename: String?
            var duration: Double
            var loaded: Bool
            /// Where playback was after waiting longer than the clip lasts.
            /// Past zero and short of the end means it played and looped.
            var positionAfterWait: Double
            /// How many times it started over while the check waited.
            var loops: Int
        }
        var video: VideoCheck?

        struct IdeaEntry: Encodable {
            var title: String
            var labels: [String]
            var filenames: [String]
        }
        /// The Duplicates list while the library changes around it, by file name.
        struct DuplicatesCheck: Encodable {
            /// All of them, and the ones ticked in advance.
            var listed: [String]
            var ticked: [String]
            /// After the ticked ones got a heart, and after it was taken away.
            var heartWorked: Bool
            var listedWithHeart: [String]
            var listedAfterwards: [String]
            /// The better copies, and which of the ticked ones may be deleted
            /// while those are there, and right after they are gone.
            var betterCopies: [String]
            var stillFine: [String]
            var stillFineWithoutBetterCopy: [String]
            /// The list once Klean has caught up with that.
            var listedWithoutBetterCopy: [String]
        }
        var duplicates: DuplicatesCheck

        /// Ideas made with a stand-in for the language model, which the
        /// simulator does not have, and the album created from the first.
        var ideas: [IdeaEntry]
        var ideaAlbumAdded: Int
    }

    /// Notes how far the run has got, so a run that stalls can be diagnosed.
    private static func note(_ stage: String) {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let url = documents.appendingPathComponent("selfcheck-progress.txt")
        let line = "\(Date().formatted(date: .omitted, time: .standard)) \(stage)\n"
        let existing = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? (existing + line).write(to: url, atomically: true, encoding: .utf8)
    }

    static func run(library: PhotoLibrary, engine: AnalysisEngine) async {
        note("started")
        let ids = await library.identifiersOfShownItems()
        note("library has \(ids.count) items")
        await engine.analyze(ids: ids)
        note("analysed \(engine.analyzedCount) items")
        let plan = await engine.plan(for: ids)
        note("planned \(plan.albums.count) albums, \(plan.unsortedIDs.count) unsorted")
        let result = await library.apply(plan.albums) { _, _ in }
        note("added \(result.addedItems) items, created \(result.albumsCreated) albums")
        await engine.refreshSuggestions()

        func name(_ id: String) -> String {
            engine.record(for: id)?.facts.filename ?? id
        }

        let items = ids.map { id -> Report.Item in
            let classification = engine.classification(for: id)
            var album: String?
            switch classification?.target {
            case .category(let category): album = category.albumName
            case .existing(let title): album = title
            case nil: album = nil
            }
            return Report.Item(
                filename: engine.record(for: id)?.facts.filename,
                record: engine.record(for: id),
                album: album,
                suggestedForDeletion: classification?.cleanup?.rawValue,
                preselected: classification?.isConfidentCleanup ?? false,
                memeScore: classification?.memeScore
            )
        }

        // Keep the first unsorted item, as the Keep button would, and see
        // that it leaves the list.
        let unsorted = engine.unsortedIDs.map(name)
        var keptFromUnsorted: String?
        if let first = engine.unsortedIDs.first {
            keptFromUnsorted = name(first)
            await engine.keep(ids: [first])
        }
        let unsortedAfterKeep = engine.unsortedIDs.map(name)
        note("unsorted \(unsorted.count), after keeping one \(unsortedAfterKeep.count)")

        // The long-press preview's player, on the first video.
        var video: Report.VideoCheck?
        if let videoID = ids.first(where: { engine.record(for: $0)?.facts.kind == .video }),
           let asset = PhotoLibrary.assets(withIdentifiers: [videoID]).first {
            let playback = LoopingPlayback()
            await playback.start(asset)
            let loaded = playback.player.currentItem != nil
            try? await Task.sleep(for: .seconds(asset.duration * 2 + 1))
            let position = playback.player.currentTime().seconds
            let loops = playback.loops
            playback.stop()
            video = Report.VideoCheck(
                filename: name(videoID), duration: asset.duration, loaded: loaded, positionAfterWait: position, loops: loops
            )
            note("video loaded \(loaded), looped \(loops) times, at \(position)s after waiting")
        }

        // Duplicates have to follow the library: a heart added later, and
        // the better copy going away.
        func duplicateIDs() -> [String] {
            engine.suggestions.first { $0.reason == .duplicate }?.ids ?? []
        }
        /// Whether it worked: iOS may ask a person first, and nobody is there.
        func setHeart(_ ids: [String], to isFavorite: Bool) async -> Bool {
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
            let done = Box(false)
            PHPhotoLibrary.shared().performChanges {
                assets.enumerateObjects { asset, _, _ in
                    PHAssetChangeRequest(for: asset).isFavorite = isFavorite
                }
            } completionHandler: { worked, _ in
                done.value = worked
            }
            for _ in 0..<40 where !done.value {
                try? await Task.sleep(for: .milliseconds(250))
            }
            note("heart \(isFavorite ? "on" : "off"): \(done.value ? "done" : "iOS did not do it")")
            return done.value
        }
        await engine.update()
        let listed = duplicateIDs()
        let sure = engine.suggestions.first { $0.reason == .duplicate }?.preselected ?? []
        let ticked = listed.filter { sure.contains($0) }
        let heartWorked = await setHeart(ticked, to: true)
        await engine.update()
        let withHeart = duplicateIDs()
        _ = heartWorked ? await setHeart(ticked, to: false) : false
        await engine.update()
        let afterwards = duplicateIDs()

        let better = engine.betterCopies(of: ticked)
        let betterNames = better.map(name)
        let stillFine = await engine.stillSuggested(ticked, for: .duplicate)
        PhotoLibrary.concealed.value = Set(better)
        let stillFineWithout = await engine.stillSuggested(ticked, for: .duplicate)
        await engine.update()
        let withoutBetter = duplicateIDs()
        PhotoLibrary.concealed.value = []
        let duplicates = Report.DuplicatesCheck(
            listed: listed.map(name), ticked: ticked.map(name),
            heartWorked: heartWorked, listedWithHeart: withHeart.map(name), listedAfterwards: afterwards.map(name),
            betterCopies: betterNames, stillFine: stillFine.map(name),
            stillFineWithoutBetterCopy: stillFineWithout.map(name), listedWithoutBetterCopy: withoutBetter.map(name)
        )
        note("duplicates \(listed.count), \(ticked.count) ticked, \(withHeart.count) with a heart, \(withoutBetter.count) without the better copy")
        // What was known about the better copy went with it.
        await engine.analyze(ids: ids)

        // Album ideas, with a stand-in that proposes one album for the most
        // common label. Everything after the model is the real thing.
        let ideas = await engine.albumIdeas(for: ids) { labels, _ in
            guard let top = labels.first else { return [] }
            return [AlbumProposal(title: "Klean Test Ideas", labels: [top.label])]
        }
        var ideaAlbumAdded = 0
        if let idea = ideas.first {
            let planned = PlannedAlbum(title: idea.title, existingAlbumID: nil, category: nil, assetIDs: idea.assetIDs)
            ideaAlbumAdded = await library.apply([planned]) { _, _ in }.addedItems
        }
        note("ideas \(ideas.count), added \(ideaAlbumAdded) to the first")

        var albumCounts: [String: Int] = [:]
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
            .enumerateObjects { collection, _, _ in
                let count = PHAsset.fetchAssets(in: collection, options: nil).count
                albumCounts[collection.localizedTitle ?? "?"] = count
            }

        let report = Report(
            itemCount: ids.count,
            analysedCount: engine.analyzedCount,
            intelligence: "\(IntelligenceAnalyzer.availability)",
            items: items,
            plan: plan.albums.map { Report.PlanEntry(title: $0.title, isNew: $0.isNew, itemCount: $0.assetIDs.count) },
            unsortedCount: plan.unsortedIDs.count,
            addedItems: result.addedItems,
            albumsCreated: result.albumsCreated,
            failedAlbums: result.failedAlbums,
            albumsAfterwards: albumCounts,
            suggestions: engine.suggestions.map {
                Report.Suggestion(
                    reason: $0.reason.rawValue,
                    itemCount: $0.ids.count,
                    preselectedCount: $0.preselected.count,
                    filenames: $0.ids.map(name)
                )
            },
            unsorted: unsorted,
            keptFromUnsorted: keptFromUnsorted,
            unsortedAfterKeep: unsortedAfterKeep,
            video: video,
            duplicates: duplicates,
            ideas: ideas.map { Report.IdeaEntry(title: $0.title, labels: $0.labels, filenames: $0.assetIDs.map(name)) },
            ideaAlbumAdded: ideaAlbumAdded
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(report),
              let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        else { return }
        try? data.write(to: documents.appendingPathComponent("selfcheck.json"), options: .atomic)
        note("report written")
    }
}
#endif

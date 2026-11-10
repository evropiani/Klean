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
    }

    static func run(library: PhotoLibrary, engine: AnalysisEngine) async {
        let ids = await library.identifiersOfShownItems()
        await engine.analyze(ids: ids)
        let plan = await engine.plan(for: ids)
        let result = await library.apply(plan.albums) { _, _ in }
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
            }
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(report),
              let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        else { return }
        try? data.write(to: documents.appendingPathComponent("selfcheck.json"), options: .atomic)
    }
}
#endif

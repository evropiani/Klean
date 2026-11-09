import Photos

/// Library-wide lookups that are worked out once per scan rather than once
/// per item.
struct LibraryContext: Sendable {
    /// Items in the system's Selfies album.
    var selfieIDs: Set<String> = []
    /// Items in the system's Screen Recordings album.
    var screenRecordingIDs: Set<String> = []

    /// Reads the system albums. Takes a moment on a large library, so call it
    /// off the main thread.
    static func load() -> LibraryContext {
        LibraryContext(
            selfieIDs: identifiers(inSmartAlbum: .smartAlbumSelfPortraits),
            screenRecordingIDs: identifiers(inSmartAlbum: .smartAlbumScreenRecordings)
        )
    }

    private static func identifiers(inSmartAlbum subtype: PHAssetCollectionSubtype) -> Set<String> {
        var ids: Set<String> = []
        let albums = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: subtype, options: nil)
        albums.enumerateObjects { album, _, _ in
            PHAsset.fetchAssets(in: album, options: nil).enumerateObjects { asset, _, _ in
                ids.insert(asset.localIdentifier)
            }
        }
        return ids
    }
}

enum FactsBuilder {
    /// Capture modes only a camera produces.
    private static let cameraSubtypes: PHAssetMediaSubtype = [
        .photoLive, .photoHDR, .photoDepthEffect, .photoPanorama,
        .videoHighFrameRate, .videoTimelapse, .videoCinematic,
    ]

    /// Collects what the library knows about an item without decoding it.
    static func facts(for asset: PHAsset, context: LibraryContext) -> AssetFacts {
        let id = asset.localIdentifier
        let subtypes = asset.mediaSubtypes
        let resource = PHAssetResource.assetResources(for: asset).first
        let filename = resource?.originalFilename

        var isScreenRecording = false
        if asset.mediaType == .video {
            let name = (filename ?? "").lowercased()
            isScreenRecording = subtypes.contains(.videoScreenRecording)
                || context.screenRecordingIDs.contains(id)
                // The names iOS gives screen recordings, as a fallback.
                || name.hasPrefix("rpreplay")
                || name.hasPrefix("screenrecording")
        }

        return AssetFacts(
            id: id,
            kind: asset.mediaType == .video ? .video : .photo,
            pixelWidth: asset.pixelWidth,
            pixelHeight: asset.pixelHeight,
            duration: asset.duration,
            isScreenshot: subtypes.contains(.photoScreenshot),
            isScreenRecording: isScreenRecording,
            isSelfie: context.selfieIDs.contains(id),
            isFavorite: asset.isFavorite,
            hasLocation: asset.location != nil,
            hasCameraTraits: !subtypes.isDisjoint(with: cameraSubtypes) || asset.burstIdentifier != nil,
            isAnimated: asset.playbackStyle == .imageAnimated,
            filename: filename,
            typeIdentifier: resource?.uniformTypeIdentifier,
            creationDate: asset.creationDate
        )
    }
}

import AVFoundation
import Photos
import UIKit

/// Loads pictures of library items: small thumbnails for grids, and a
/// mid-sized image for analysis.
enum ImageLoader {
    private static let thumbnailManager = PHCachingImageManager()

    /// Pixel size requested for grid thumbnails.
    static let thumbnailPixelSize = CGSize(width: 256, height: 256)

    /// Thumbnails for a grid cell. A quick low-quality image usually arrives
    /// first and a sharper one follows; the stream ends after the final one.
    static func thumbnails(for asset: PHAsset, pixelSize: CGSize = thumbnailPixelSize) -> AsyncStream<UIImage> {
        AsyncStream { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true

            let request = thumbnailManager.requestImage(
                for: asset,
                targetSize: pixelSize,
                contentMode: .aspectFill,
                options: options
            ) { image, info in
                if let image {
                    continuation.yield(image)
                }
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                let failed = info?[PHImageErrorKey] != nil
                if !isDegraded || isCancelled || failed {
                    continuation.finish()
                }
            }
            continuation.onTermination = { _ in
                thumbnailManager.cancelImageRequest(request)
            }
        }
    }

    /// A larger image for looking at one item closely.
    static func preview(for asset: PHAsset, pixelSize: CGSize) async -> UIImage? {
        var latest: UIImage?
        for await image in thumbnails(for: asset, pixelSize: pixelSize) {
            latest = image
        }
        return latest
    }

    /// A playable version of a video, downloading it from iCloud if needed.
    /// Returns nil if it cannot be loaded, or if the caller stops waiting.
    static func playerItem(for asset: PHAsset) async -> AVPlayerItem? {
        let request = Box<PHImageRequestID?>(nil)
        let item = Box<AVPlayerItem?>(nil)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let options = PHVideoRequestOptions()
                options.isNetworkAccessAllowed = true
                options.deliveryMode = .automatic
                request.value = PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { result, _ in
                    item.value = result
                    continuation.resume()
                }
            }
            return Task.isCancelled ? nil : item.value
        } onCancel: {
            if let id = request.value {
                PHImageManager.default().cancelImageRequest(id)
            }
        }
    }

    /// The picture used for analysis: up to `maxPixel` on its long side, or
    /// the poster frame for a video. Blocks the calling thread, so call it
    /// off the main thread. It never downloads from iCloud: when the full
    /// picture is not on the device, the locally stored smaller version is
    /// used instead, which is plenty for analysis.
    static func analysisImage(for asset: PHAsset, maxPixel: CGFloat = 512) -> UIImage? {
        let size = CGSize(width: maxPixel, height: maxPixel)
        if let image = requestSynchronously(asset, size: size, deliveryMode: .highQualityFormat) {
            return image
        }
        return requestSynchronously(asset, size: size, deliveryMode: .fastFormat)
    }

    private static func requestSynchronously(
        _ asset: PHAsset,
        size: CGSize,
        deliveryMode: PHImageRequestOptionsDeliveryMode
    ) -> UIImage? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.deliveryMode = deliveryMode
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false

        let result = Box<UIImage?>(nil)
        PHImageManager.default().requestImage(
            for: asset,
            targetSize: size,
            contentMode: .aspectFit,
            options: options
        ) { image, _ in
            result.value = image
        }
        return result.value
    }
}

extension CGImagePropertyOrientation {
    /// The same orientation, expressed the way image analysis expects it.
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}

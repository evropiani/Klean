import AVFoundation
import CoreGraphics
import Photos

/// Takes the closer look (`PictureDetail`) that tells a true copy from a
/// picture that only looks alike. Only used for the few items whose rough
/// fingerprints match.
enum PictureLook {
    /// Describes an item as it is right now, or nil when its picture is not
    /// on this iPhone. Nothing is downloaded from iCloud.
    static func detail(id: String) async -> PictureDetail? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject,
              let picture = await AnalysisWorker.loadPicture(id: id),
              let first = frame(of: picture.image)
        else { return nil }
        var frames = [first]
        // A video also gets a frame from its middle. Without one it can be
        // listed as alike, but never as the same.
        if asset.mediaType == .video, let middle = await middleFrame(of: asset), let second = frame(of: middle) {
            frames.append(second)
        }
        return PictureDetail(frames: frames, editedAt: asset.editedAt)
    }

    private static func frame(of image: CGImage) -> [UInt8]? {
        let side = PictureDetail.sampleSide
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: side * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? PictureDetail.frame(rgbx: pixels) : nil
    }

    private static func middleFrame(of asset: PHAsset) async -> CGImage? {
        let video = Box<AVAsset?>(nil)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = false
            options.deliveryMode = .automatic
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { result, _, _ in
                video.value = result
                continuation.resume()
            }
        }
        guard let video = video.value else { return nil }
        let generator = AVAssetImageGenerator(asset: video)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 512, height: 512)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        // To the half second, so two copies whose lengths differ by a few
        // hundredths are asked for the same moment.
        let half = asset.duration / 2
        let moment = asset.duration < 1.5 ? half : (half * 2).rounded() / 2
        return try? await generator.image(at: CMTime(seconds: moment, preferredTimescale: 600)).image
    }
}

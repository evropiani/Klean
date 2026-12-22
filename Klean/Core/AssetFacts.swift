import Foundation

/// What the photo library already knows about an item, without looking at its
/// pixels. Everything here comes from metadata, so it is cheap to collect.
struct AssetFacts: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case photo
        case video
    }

    var id: String
    var kind: Kind
    var pixelWidth: Int
    var pixelHeight: Int
    /// Seconds; zero for photos.
    var duration: Double = 0
    var isScreenshot = false
    var isScreenRecording = false
    var isSelfie = false
    var isFavorite = false
    var hasLocation = false
    /// The item carries a capture mode only a camera produces: Live Photo,
    /// HDR, portrait depth, panorama, burst, slo-mo, time-lapse or cinematic.
    var hasCameraTraits = false
    /// An animated image such as a GIF.
    var isAnimated = false
    var filename: String?
    /// Uniform type identifier of the original file, e.g. `public.png`.
    var typeIdentifier: String?
    var creationDate: Date?
    /// When the picture itself was last edited, or nil if it is as it was
    /// taken or saved. Absent in results from before Klean 0.4.1.
    var editedAt: Date?

    /// Whether an item still looks the way it did when these facts were
    /// noted, going by its size, its length and when it was edited. Other
    /// changes, such as a heart or a new album, do not touch the picture.
    func isSameVersion(width: Int, height: Int, duration: Double, editedAt now: Date?) -> Bool {
        guard width == pixelWidth, height == pixelHeight, abs(duration - self.duration) < 0.01 else { return false }
        return Self.isSameEdit(editedAt, now)
    }

    static func isSameEdit(_ a: Date?, _ b: Date?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case let (a?, b?): return abs(a.timeIntervalSince(b)) < 0.01
        default: return false
        }
    }

    var megapixels: Double {
        Double(pixelWidth) * Double(pixelHeight) / 1_000_000
    }

    /// Long side divided by short side; 1 for square, 0 when unknown.
    var aspectRatio: Double {
        let long = Double(max(pixelWidth, pixelHeight))
        let short = Double(min(pixelWidth, pixelHeight))
        guard short > 0 else { return 0 }
        return long / short
    }

    /// Whether the proportions match what phone and compact cameras shoot:
    /// 4:3, 3:2 or 16:9.
    var hasCameraAspectRatio: Bool {
        let ratio = aspectRatio
        return [4.0 / 3.0, 3.0 / 2.0, 16.0 / 9.0].contains { abs(ratio - $0) < 0.02 }
    }

    /// The item carries evidence that only a camera leaves behind, so it is
    /// a photo someone took rather than a picture saved from somewhere.
    var isCameraMade: Bool {
        hasCameraTraits || hasLocation || isCameraOnlyFormat || isSelfie
    }

    private var lowercasedType: String { (typeIdentifier ?? "").lowercased() }
    private var lowercasedExtension: String {
        guard let filename, let dot = filename.lastIndex(of: ".") else { return "" }
        return filename[filename.index(after: dot)...].lowercased()
    }

    /// HEIC and RAW files come from a camera, never from a chat or the web.
    var isCameraOnlyFormat: Bool {
        let type = lowercasedType
        if type.contains("heic") || type.contains("heif") || type.contains("raw-image") || type.contains("dng") {
            return true
        }
        return ["heic", "heif", "dng"].contains(lowercasedExtension)
    }

    /// PNG, GIF and WebP are never produced by the camera.
    var isNonCameraFormat: Bool {
        let type = lowercasedType
        if type.contains("png") || type.contains("gif") || type.contains("webp") {
            return true
        }
        return ["png", "gif", "webp"].contains(lowercasedExtension)
    }
}

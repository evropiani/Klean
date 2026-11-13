import Foundation
@testable import KleanCore

/// Builders for the kinds of items a real library contains, so tests read as
/// "an iPhone photo" or "a forwarded meme" rather than a wall of fields.
enum Sample {
    /// A photo taken with the phone's camera: 12 MP, 4:3, HEIC, Live Photo.
    static func cameraPhoto(_ id: String = "camera") -> AssetFacts {
        AssetFacts(
            id: id, kind: .photo, pixelWidth: 4032, pixelHeight: 3024,
            hasLocation: true, hasCameraTraits: true,
            filename: "IMG_1234.HEIC", typeIdentifier: "public.heic"
        )
    }

    /// A camera photo that reached the library through a chat: scaled down,
    /// re-encoded as JPEG, all capture metadata stripped.
    static func forwardedPhoto(_ id: String = "forwarded") -> AssetFacts {
        AssetFacts(
            id: id, kind: .photo, pixelWidth: 1600, pixelHeight: 1200,
            filename: "a3c0b9d2.jpg", typeIdentifier: "public.jpeg"
        )
    }

    /// A typical meme saved from a chat: small, odd proportions, JPEG.
    static func savedMeme(_ id: String = "meme") -> AssetFacts {
        AssetFacts(
            id: id, kind: .photo, pixelWidth: 1080, pixelHeight: 1350,
            filename: "b77e01aa.jpg", typeIdentifier: "public.jpeg"
        )
    }

    /// A post cropped out of a social app and saved as PNG.
    static func savedPost(_ id: String = "post") -> AssetFacts {
        AssetFacts(
            id: id, kind: .photo, pixelWidth: 1170, pixelHeight: 1400,
            filename: "image.png", typeIdentifier: "public.png"
        )
    }

    static func screenshot(_ id: String = "screenshot") -> AssetFacts {
        AssetFacts(
            id: id, kind: .photo, pixelWidth: 1320, pixelHeight: 2868, isScreenshot: true,
            filename: "IMG_2000.PNG", typeIdentifier: "public.png"
        )
    }

    static func screenRecording(_ id: String = "recording") -> AssetFacts {
        AssetFacts(
            id: id, kind: .video, pixelWidth: 1320, pixelHeight: 2868, duration: 14, isScreenRecording: true,
            filename: "RPReplay_Final1700000000.MP4", typeIdentifier: "public.mpeg-4"
        )
    }

    static func video(_ id: String = "video", duration: Double = 12) -> AssetFacts {
        AssetFacts(
            id: id, kind: .video, pixelWidth: 3840, pixelHeight: 2160, duration: duration,
            hasLocation: true, filename: "IMG_3000.MOV", typeIdentifier: "com.apple.quicktime-movie"
        )
    }

    /// Analysis results with the given labels and text. Text is as tall as a
    /// meme caption unless `lineHeight` says otherwise.
    static func signals(
        labels: [(String, Double)] = [],
        captionLines: Int = 0,
        characters: Int? = nil,
        textCoverage: Double = 0,
        lineHeight: Double = 0.09,
        faces: Int = 0,
        faceArea: Double = 0,
        hash: ImageHash? = nil
    ) -> VisionSignals {
        VisionSignals(
            labels: labels.map { LabelScore(id: $0.0, confidence: $0.1) },
            textAnalyzed: true,
            textLineCount: captionLines,
            textCharacterCount: characters ?? captionLines * 12,
            textCoverage: textCoverage,
            textMaxLineHeight: captionLines > 0 ? lineHeight : 0,
            faceCount: faces,
            largestFaceArea: faceArea,
            hash: hash
        )
    }

    static func record(_ facts: AssetFacts, _ signals: VisionSignals? = nil, verdict: IntelligenceVerdict? = nil) -> AnalysisRecord {
        AnalysisRecord(facts: facts, signals: signals, verdict: verdict)
    }
}

/// A deterministic pseudo-random generator so image fixtures are identical on
/// every run and every platform.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

enum Fixture {
    /// A grayscale "photo": a 9 × 9 pattern of random brightness blown up to
    /// `side` × `side` pixels, optionally with per-pixel noise on top to
    /// stand in for recompression.
    static func image(seed: UInt64, side: Int = 90, noise: Int = 0, noiseSeed: UInt64 = 1) -> [UInt8] {
        var generator = SeededGenerator(seed: seed)
        let cells = (0..<81).map { _ in Int.random(in: 20...235, using: &generator) }
        var noiseGenerator = SeededGenerator(seed: noiseSeed)
        var pixels = [UInt8](repeating: 0, count: side * side)
        for y in 0..<side {
            for x in 0..<side {
                var value = cells[(y * 9 / side) * 9 + (x * 9 / side)]
                if noise > 0 { value += Int.random(in: -noise...noise, using: &noiseGenerator) }
                pixels[y * side + x] = UInt8(max(0, min(255, value)))
            }
        }
        return pixels
    }

    static func hash(seed: UInt64, side: Int = 90, noise: Int = 0, noiseSeed: UInt64 = 1) -> ImageHash {
        PerceptualHash.hash(luma: image(seed: seed, side: side, noise: noise, noiseSeed: noiseSeed), width: side, height: side)!
    }
}

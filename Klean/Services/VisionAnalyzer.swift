import CoreGraphics
import ImageIO
import Vision

/// Runs Apple's on-device image analysis (the Vision framework) on a picture:
/// what it shows, whether it contains text, whether it has faces, and a
/// fingerprint for spotting duplicates.
enum VisionAnalyzer {
    /// Labels below this confidence are noise and are not kept.
    private static let minimumLabelConfidence: Float = 0.25
    private static let maximumLabels = 8

    /// Analyses one picture. Blocks the calling thread for a few hundredths
    /// of a second, so call it off the main thread.
    static func analyze(_ image: CGImage, orientation: CGImagePropertyOrientation, includeText: Bool) -> VisionSignals {
        var signals = VisionSignals()
        let handler = VNImageRequestHandler(cgImage: image, orientation: orientation, options: [:])

        // Each request runs on its own so one failing (the classifier is not
        // available in the simulator, for instance) does not lose the others.
        let classify = VNClassifyImageRequest()
        if (try? handler.perform([classify])) != nil, let observations = classify.results {
            signals.labels = observations
                .filter { $0.confidence >= minimumLabelConfidence }
                .sorted { $0.confidence > $1.confidence }
                .prefix(maximumLabels)
                .map { LabelScore(id: $0.identifier, confidence: (Double($0.confidence) * 100).rounded() / 100) }
        }

        let faces = VNDetectFaceRectanglesRequest()
        if (try? handler.perform([faces])) != nil, let observations = faces.results {
            signals.faceCount = observations.count
            signals.largestFaceArea = observations
                .map { Double($0.boundingBox.width * $0.boundingBox.height) }
                .max() ?? 0
        }

        if includeText {
            let text = VNRecognizeTextRequest()
            text.recognitionLevel = .fast
            text.usesLanguageCorrection = false
            if (try? handler.perform([text])) != nil, let observations = text.results {
                signals.textAnalyzed = true
                var lines = 0
                var characters = 0
                var coverage = 0.0
                var tallest = 0.0
                for observation in observations {
                    guard let candidate = observation.topCandidates(1).first else { continue }
                    let string = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
                    // Single stray characters are usually misread texture.
                    guard string.count >= 2 else { continue }
                    lines += 1
                    characters += string.count
                    coverage += Double(observation.boundingBox.width * observation.boundingBox.height)
                    tallest = max(tallest, Double(observation.boundingBox.height))
                }
                signals.textLineCount = lines
                signals.textCharacterCount = characters
                signals.textCoverage = min(1, coverage)
                signals.textMaxLineHeight = min(1, tallest)
            }
        }

        signals.hash = fingerprint(of: image)
        return signals
    }

    /// Shrinks the picture to a small grayscale bitmap and hashes it.
    private static func fingerprint(of image: CGImage) -> ImageHash? {
        let side = PerceptualHash.gridSide * 10
        var pixels = [UInt8](repeating: 0, count: side * side)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        return PerceptualHash.hash(luma: pixels, width: side, height: side)
    }
}

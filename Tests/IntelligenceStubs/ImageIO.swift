// Stand-in for ImageIO, for Tests/typecheck-intelligence.sh. See FoundationModels.swift.
public enum CGImagePropertyOrientation: UInt32, Sendable {
    case up = 1, upMirrored, down, downMirrored, leftMirrored, right, rightMirrored, left
}

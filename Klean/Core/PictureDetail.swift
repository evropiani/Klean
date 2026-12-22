import Foundation

/// A much closer look at a picture than `ImageHash`: how bright it is in each
/// of 64 × 64 cells, and its colours in 8 × 8 cells.
///
/// The hash finds copies quickly in a big library, but it is too coarse to
/// tell a copy from the next shot of the same scene, where somebody blinked.
/// So the few pictures the hash puts together are compared again with this,
/// before one of them is called a copy.
struct PictureDetail: Codable, Equatable, Sendable {
    /// Side of the square bitmap a picture is drawn into first.
    static let sampleSide = 256
    static let lumaSide = 64
    static let chromaSide = 8
    static let bytesPerFrame = lumaSide * lumaSide + 2 * chromaSide * chromaSide

    /// One picture, or for a video its first frame and one from the middle.
    /// `bytesPerFrame` bytes each.
    var frames: Data
    /// Which version of the picture this describes: when it was last edited,
    /// or nil for one that never was.
    var editedAt: Date?

    init(frames: [[UInt8]], editedAt: Date? = nil) {
        self.frames = Data(frames.flatMap { $0 })
        self.editedAt = editedAt
    }

    var frameCount: Int { frames.count / Self.bytesPerFrame }

    /// Describes a bitmap of `sampleSide` × `sampleSide` pixels, four bytes
    /// each: red, green, blue and one that is not looked at.
    static func frame(rgbx pixels: [UInt8]) -> [UInt8]? {
        let side = sampleSide
        guard pixels.count == side * side * 4 else { return nil }

        var luma = [Double](repeating: 0, count: lumaSide * lumaSide)
        var blue = [Double](repeating: 0, count: chromaSide * chromaSide)
        var red = [Double](repeating: 0, count: chromaSide * chromaSide)
        let lumaCell = side / lumaSide
        let chromaCell = side / chromaSide
        for y in 0..<side {
            let lumaRow = y / lumaCell * lumaSide
            let chromaRow = y / chromaCell * chromaSide
            for x in 0..<side {
                let at = (y * side + x) * 4
                let r = Double(pixels[at]), g = Double(pixels[at + 1]), b = Double(pixels[at + 2])
                let brightness = 0.299 * r + 0.587 * g + 0.114 * b
                luma[lumaRow + x / lumaCell] += brightness
                blue[chromaRow + x / chromaCell] += 0.564 * (b - brightness)
                red[chromaRow + x / chromaCell] += 0.713 * (r - brightness)
            }
        }
        func byte(_ value: Double) -> UInt8 { UInt8(max(0, min(255, value.rounded()))) }
        return luma.map { byte($0 / Double(lumaCell * lumaCell)) }
            + (blue + red).map { byte($0 / Double(chromaCell * chromaCell) + 128) }
    }
}

// MARK: - Comparing

extension PictureDetail {
    enum Likeness: Equatable, Sendable {
        /// The same picture, whatever its size and compression.
        case same
        /// Nearly the same: another shot of the scene, or a small edit.
        case similar
        case different
    }

    /// Saving a picture again, smaller or compressed harder, moves the
    /// brightness of a cell by four levels of 256 at most, and by one on
    /// average (measured on 27 photos, down to JPEG quality 30). Anything
    /// past these is a change in the picture itself.
    static let sameCell = 8.0
    static let sameAverage = 2.5
    static let sameColour = 5.0
    /// Average difference up to which two pictures are listed as alike.
    static let similarAverage = 12.0
    /// Scaling can shift edges by a fraction of a cell. Where a cell's
    /// surroundings are full of contrast, this much of it is let through.
    static let edgeAllowance = 0.15

    /// How alike two pictures are. Only ones with at least `framesNeeded`
    /// frames on both sides can be the same: a video's first frame alone
    /// says little about the rest of it.
    func likeness(to other: PictureDetail, framesNeeded: Int = 1) -> Likeness {
        let count = min(frameCount, other.frameCount)
        guard count > 0 else { return .similar }
        let mine = [UInt8](frames), theirs = [UInt8](other.frames)
        var result: Likeness = count >= framesNeeded ? .same : .similar
        for index in 0..<count {
            let start = index * Self.bytesPerFrame
            switch Self.compare(mine[start..<(start + Self.bytesPerFrame)], theirs[start..<(start + Self.bytesPerFrame)]) {
            case .same: break
            case .similar: result = .similar
            case .different: return .different
            }
        }
        return result
    }

    private static func compare(_ a: ArraySlice<UInt8>, _ b: ArraySlice<UInt8>) -> Likeness {
        let a = Array(a), b = Array(b)
        let side = lumaSide
        var total = 0.0
        var worst = 0.0
        for row in 0..<side {
            for column in 0..<side {
                let at = row * side + column
                let difference = abs(Double(a[at]) - Double(b[at]))
                total += difference
                if difference - worst > 0 {
                    let contrast = min(contrast(in: a, row: row, column: column), contrast(in: b, row: row, column: column))
                    worst = max(worst, difference - edgeAllowance * contrast)
                }
            }
        }
        let average = total / Double(side * side)
        if average > similarAverage { return .different }
        let colour = (side * side..<bytesPerFrame).map { abs(Double(a[$0]) - Double(b[$0])) }.max() ?? 0
        return average <= sameAverage && worst <= sameCell && colour <= sameColour ? .same : .similar
    }

    /// The brightest minus the darkest of a cell and the ones around it.
    private static func contrast(in cells: [UInt8], row: Int, column: Int) -> Double {
        var low = UInt8.max, high = UInt8.min
        for y in max(0, row - 1)...min(lumaSide - 1, row + 1) {
            for x in max(0, column - 1)...min(lumaSide - 1, column + 1) {
                let value = cells[y * lumaSide + x]
                low = min(low, value)
                high = max(high, value)
            }
        }
        return Double(high) - Double(low)
    }
}

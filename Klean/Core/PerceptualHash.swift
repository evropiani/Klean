import Foundation

/// A compact fingerprint of what an image looks like. Two copies of the same
/// picture get the same (or nearly the same) hash even when they were saved
/// at different sizes or compression levels.
struct ImageHash: Codable, Hashable, Sendable {
    /// One bit per horizontally adjacent pair: is the left cell brighter?
    var horizontal: UInt64
    /// One bit per vertically adjacent pair: is the upper cell brighter?
    var vertical: UInt64

    enum CodingKeys: String, CodingKey {
        case horizontal = "x"
        case vertical = "y"
    }

    /// Number of bits that differ between two hashes.
    func distance(to other: ImageHash) -> Int {
        (horizontal ^ other.horizontal).nonzeroBitCount + (vertical ^ other.vertical).nonzeroBitCount
    }

    /// Flat or nearly flat images (a black frame, a blank page) all hash to
    /// almost the same value, so their hashes say nothing about whether two
    /// of them are the same picture.
    var isLowInformation: Bool {
        // A direction where nearly every comparison went the same way is a
        // flat area or a plain gradient, which lots of unrelated pictures
        // share (clear sky, a dark room).
        func isUniform(_ bits: UInt64) -> Bool {
            let count = bits.nonzeroBitCount
            return count < 6 || count > 58
        }
        return isUniform(horizontal) || isUniform(vertical)
    }
}

enum PerceptualHash {
    /// Side length of the brightness grid the hash is computed from.
    static let gridSide = 9

    /// Averages a grayscale bitmap down to a `grid` × `grid` brightness grid.
    /// Returns nil when the bitmap is smaller than the grid.
    static func blockMeans(luma: [UInt8], width: Int, height: Int, grid: Int = gridSide) -> [Double]? {
        guard grid > 0, width >= grid, height >= grid, luma.count >= width * height else { return nil }
        var means = [Double](repeating: 0, count: grid * grid)
        for row in 0..<grid {
            let y0 = row * height / grid
            let y1 = max(y0 + 1, (row + 1) * height / grid)
            for column in 0..<grid {
                let x0 = column * width / grid
                let x1 = max(x0 + 1, (column + 1) * width / grid)
                var sum = 0
                for y in y0..<y1 {
                    let base = y * width
                    for x in x0..<x1 {
                        sum += Int(luma[base + x])
                    }
                }
                means[row * grid + column] = Double(sum) / Double((y1 - y0) * (x1 - x0))
            }
        }
        return means
    }

    /// Builds the hash from a 9 × 9 brightness grid (row-major).
    static func hash(grid: [Double]) -> ImageHash? {
        let side = gridSide
        guard grid.count == side * side else { return nil }
        var horizontal: UInt64 = 0
        var vertical: UInt64 = 0
        var bit: UInt64 = 1
        // 8 rows × 8 comparisons each, in both directions: 64 bits apiece.
        for row in 0..<(side - 1) {
            for column in 0..<(side - 1) {
                let here = grid[row * side + column]
                if here > grid[row * side + column + 1] { horizontal |= bit }
                if here > grid[(row + 1) * side + column] { vertical |= bit }
                bit <<= 1
            }
        }
        return ImageHash(horizontal: horizontal, vertical: vertical)
    }

    /// Convenience: hash a grayscale bitmap directly.
    static func hash(luma: [UInt8], width: Int, height: Int) -> ImageHash? {
        guard let grid = blockMeans(luma: luma, width: width, height: height) else { return nil }
        return hash(grid: grid)
    }
}

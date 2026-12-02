import Foundation

/// An image's main colours by median cut, over pixels the caller has already decoded.
enum DominantColors {
    struct Swatch: Equatable, Sendable {
        let color: ColorValue
        /// Fraction of the counted pixels this colour stands for, 0…1.
        let share: Double
    }

    /// Below this alpha a pixel is background, not a colour anyone would pick.
    private static let opaqueThreshold: UInt8 = 128
    /// Closer than this in Oklab two swatches read as one colour, so the smaller merges in.
    static let mergeDistance = 0.06

    /// `rgba` is 8-bit RGBA, four bytes a pixel; the most common colour comes first.
    static func extract(rgba: [UInt8], boxes: Int = 24, limit: Int = 16) -> [Swatch] {
        let buckets = histogram(rgba)
        let total = buckets.reduce(0) { $0 + $1.count }
        guard total > 0, limit > 0 else { return [] }
        var regions = [Region(buckets: buckets)]
        while regions.count < boxes,
            let index = regions.indices.filter({ regions[$0].canSplit })
                .max(by: { regions[$0].priority < regions[$1].priority })
        {
            let (low, high) = regions[index].split()
            regions[index] = low
            regions.append(high)
        }
        let ranked = regions.map { (color: $0.mean, count: $0.count) }
            .sorted { $0.count > $1.count }
        var merged: [(color: ColorValue, lab: (l: Double, a: Double, b: Double), count: Int)] = []
        for region in ranked {
            let lab = region.color.oklab
            if let index = merged.firstIndex(where: { distance($0.lab, lab) < mergeDistance }) {
                merged[index].count += region.count
            } else {
                merged.append((region.color, lab, region.count))
            }
        }
        return merged.sorted { $0.count > $1.count }.prefix(limit).map {
            Swatch(color: $0.color, share: Double($0.count) / Double(total))
        }
    }

    /// Five bits a channel: 32,768 cells hold any image, and the sums keep each mean exact.
    private static func histogram(_ rgba: [UInt8]) -> [Bucket] {
        var cells = [Bucket](repeating: Bucket(), count: 1 << 15)
        var offset = 0
        while offset + 3 < rgba.count {
            defer { offset += 4 }
            guard rgba[offset + 3] >= opaqueThreshold else { continue }
            let red = Int(rgba[offset])
            let green = Int(rgba[offset + 1])
            let blue = Int(rgba[offset + 2])
            let index = (red >> 3) << 10 | (green >> 3) << 5 | (blue >> 3)
            cells[index].add(red: red, green: green, blue: blue)
        }
        return cells.filter { $0.count > 0 }
    }

    private static func distance(
        _ lhs: (l: Double, a: Double, b: Double), _ rhs: (l: Double, a: Double, b: Double)
    ) -> Double {
        let dl = lhs.l - rhs.l
        let da = lhs.a - rhs.a
        let db = lhs.b - rhs.b
        return (dl * dl + da * da + db * db).squareRoot()
    }

    private struct Bucket {
        var count = 0
        var red = 0
        var green = 0
        var blue = 0

        mutating func add(red: Int, green: Int, blue: Int) {
            count += 1
            self.red += red
            self.green += green
            self.blue += blue
        }

        func channel(_ axis: Int) -> Double {
            Double(axis == 0 ? red : axis == 1 ? green : blue) / Double(count)
        }
    }

    private struct Region {
        let buckets: [Bucket]
        let count: Int
        /// The channel with the widest spread, and that spread in 0…255.
        let axis: Int
        let range: Double

        init(buckets: [Bucket]) {
            self.buckets = buckets
            count = buckets.reduce(0) { $0 + $1.count }
            let spans = (0..<3).map { axis in
                let values = buckets.map { $0.channel(axis) }
                return (values.max() ?? 0) - (values.min() ?? 0)
            }
            let widest = spans.indices.max { spans[$0] < spans[$1] } ?? 0
            axis = widest
            range = spans[widest]
        }

        var canSplit: Bool { buckets.count > 1 && range > 0 }

        /// Big, spread-out regions split first, so one flat background can't take every box.
        var priority: Double { Double(count) * range }

        var mean: ColorValue {
            let totals = buckets.reduce((0, 0, 0)) { ($0.0 + $1.red, $0.1 + $1.green, $0.2 + $1.blue) }
            let scale = 255 * Double(count)
            return ColorValue(
                red: Double(totals.0) / scale, green: Double(totals.1) / scale,
                blue: Double(totals.2) / scale)
        }

        /// At the pixel-weighted median along the widest channel, never leaving a side empty.
        func split() -> (Region, Region) {
            let sorted = buckets.sorted { $0.channel(axis) < $1.channel(axis) }
            var running = 0
            var cut = 1
            for (index, bucket) in sorted.enumerated() {
                running += bucket.count
                if running * 2 >= count {
                    cut = index + 1
                    break
                }
            }
            cut = min(max(cut, 1), sorted.count - 1)
            return (Region(buckets: Array(sorted[..<cut])), Region(buckets: Array(sorted[cut...])))
        }
    }
}

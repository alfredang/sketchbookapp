import CoreGraphics
import Foundation

/// Random numbers for stroke dynamics and effects (jitter, bristles,
/// particles). Inside `StrokeRandom.seeded(_:)` they come from a seeded
/// generator, so the live preview of a stroke, re-processed every frame, and
/// the stroke committed on lift get exactly the same randomness: no flicker
/// while drawing and no change on lift. Outside it they are system random.
enum StrokeRandom {
    final class Generator: @unchecked Sendable {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        /// SplitMix64.
        func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            return Self.mix(state)
        }

        static func mix(_ input: UInt64) -> UInt64 {
            var z = input
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    @TaskLocal static var generator: Generator?

    /// Run `body` with seeded randomness.
    static func seeded<T>(_ seed: UInt64, _ body: () -> T) -> T {
        $generator.withValue(Generator(seed: seed)) { body() }
    }

    /// A seed from a stroke's first point: the same for every live frame of
    /// a stroke and for its committed version.
    static func seed(for point: CGPoint) -> UInt64 {
        let x = UInt64(bitPattern: Int64((point.x * 64).rounded()))
        let y = UInt64(bitPattern: Int64((point.y * 64).rounded()))
        return x &* 0x9E37_79B9_7F4A_7C15 ^ (y << 21 | y >> 43)
    }

    /// Uniform in 0..<1.
    static func unit() -> Double {
        guard let g = generator else { return Double.random(in: 0..<1) }
        return Double(g.next() >> 11) / Double(1 << 53)
    }

    static func cgFloat(in r: ClosedRange<CGFloat>) -> CGFloat {
        r.lowerBound + CGFloat(unit()) * (r.upperBound - r.lowerBound)
    }

    static func cgFloat(in r: Range<CGFloat>) -> CGFloat {
        r.lowerBound + CGFloat(unit()) * (r.upperBound - r.lowerBound)
    }

    static func double(in r: ClosedRange<Double>) -> Double {
        r.lowerBound + unit() * (r.upperBound - r.lowerBound)
    }

    static func double(in r: Range<Double>) -> Double {
        r.lowerBound + unit() * (r.upperBound - r.lowerBound)
    }

    static func int(in r: ClosedRange<Int>) -> Int {
        let span = r.upperBound - r.lowerBound + 1
        return r.lowerBound + min(Int(unit() * Double(span)), span - 1)
    }
}

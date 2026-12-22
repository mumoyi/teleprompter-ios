import Foundation

struct CameraZoom {
    let multiplier: Double
    let range: ClosedRange<Double>
    let presets: [Double]

    init(multiplier: Double, minimum: Double, maximum: Double, switchFactors: [Double], front: Bool) {
        self.multiplier = multiplier
        let lower = minimum * multiplier
        let upper = max(lower, min(maximum * multiplier, front ? 3 : 15))
        range = lower...upper
        let candidates = [1.0, 2.0] + (front ? [] : [lower] + switchFactors.map { $0 * multiplier })
        presets = Array(Set(candidates.map { ($0 * 100).rounded() / 100 }))
            .filter { $0 >= lower - 0.001 && $0 <= upper + 0.001 }.sorted()
    }

    func clamped(_ value: Double) -> Double {
        min(range.upperBound, max(range.lowerBound, value.isFinite ? value : 1))
    }

    func deviceFactor(for displayValue: Double) -> Double { clamped(displayValue) / multiplier }

    static func label(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1))) + "×"
    }
}

struct CameraConfiguration {
    let quality: CaptureQuality
    let supportedQualities: [CaptureQuality]
    let front: Bool
    let zoom: CameraZoom
    let zoomValue: Double
}

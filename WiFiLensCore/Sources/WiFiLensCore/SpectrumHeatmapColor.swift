import SwiftUI

/// A fixed key for modeled strength; only a focused chart has a separate
/// dark-blue layer, for other observed networks inside the selected range.
enum SpectrumHeatmapColor {
    private typealias Stop = (t: Double, r: Double, g: Double, b: Double)

    // Keep bright green and yellow within a short transition into the red
    // range. Their visible width follows the local field gradient.
    private static let sharedStops: [Stop] = [
        (0.43, 0.035, 0.40, 0.43),
        (0.51, 0.06, 0.57, 0.54),
        (0.56, 0.24, 0.71, 0.37),
        (0.605, 0.93, 0.86, 0.47),
        (0.645, 0.99, 0.51, 0.20),
        (0.69, 0.96, 0.16, 0.075),
        // Leave the red threshold and all the preceding hues alone.
        // A bright vermilion shoulder grades into a deeper red interior.
        (0.755, 0.91, 0.105, 0.035),
        (0.825, 0.77, 0.038, 0.014),
        (0.91, 0.58, 0.014, 0.008),
        (1.0, 0.43, 0.006, 0.004),
    ]

    private static let aggregateStops: [Stop] =
        [
            (0, 0, 0, 0),
            (0.18, 0.008, 0.12, 0.13),
        ] + sharedStops

    private static let focusedStops: [Stop] =
        [
            (0, 0, 0, 0),
            (0.042, 0.025, 0.060, 0.22),
            (SpectrumHeatmapRaster.blueCeiling, 0.054, 0.13, 0.43),
            (0.27, 0.031, 0.22, 0.46),
        ] + sharedStops

    static func color(forIntensity intensity: Double, focused: Bool = false) -> Color {
        color(components(forIntensity: intensity, focused: focused))
    }

    static var backgroundSwatch: Color {
        color(components(forSample: -0.72, focused: true))
    }

    static func components(forIntensity intensity: Double, focused: Bool = false) -> SpectrumHeatmapRGB {
        interpolate(intensity, stops: focused ? focusedStops : aggregateStops)
    }

    static func components(forSample sample: Double, focused: Bool) -> SpectrumHeatmapRGB {
        if sample < 0, focused {
            return interpolate(-sample * SpectrumHeatmapRaster.blueCeiling, stops: focusedStops)
        }
        return components(forIntensity: sample, focused: focused)
    }

    private static func color(_ rgb: SpectrumHeatmapRGB) -> Color {
        Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    private static func interpolate(_ intensity: Double, stops: [Stop]) -> SpectrumHeatmapRGB {
        let value = min(1, max(0, intensity))
        for index in 1..<stops.count where value <= stops[index].t {
            let lower = stops[index - 1]
            let upper = stops[index]
            let fraction = (value - lower.t) / (upper.t - lower.t)
            return SpectrumHeatmapRGB(
                red: lower.r + (upper.r - lower.r) * fraction,
                green: lower.g + (upper.g - lower.g) * fraction,
                blue: lower.b + (upper.b - lower.b) * fraction
            )
        }
        return SpectrumHeatmapRGB(red: 0, green: 0, blue: 0)
    }
}

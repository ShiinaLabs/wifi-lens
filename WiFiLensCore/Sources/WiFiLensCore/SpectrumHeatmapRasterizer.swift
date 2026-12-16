import CoreGraphics
import Foundation

struct SpectrumHeatmapRGB: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

struct SpectrumHeatmapResolution: Hashable, Sendable {
    static let standard = SpectrumHeatmapResolution(width: 640, height: 256)
    static let wideBand = SpectrumHeatmapResolution(width: 1280, height: 256)

    let width: Int
    let height: Int

    init(width: Int, height: Int) {
        let sanitizedWidth = max(0, width)
        let sanitizedHeight = max(0, height)

        guard sanitizedWidth > 0, sanitizedHeight > 0 else {
            self.width = sanitizedWidth
            self.height = sanitizedHeight
            return
        }

        let product = sanitizedWidth.multipliedReportingOverflow(by: sanitizedHeight)
        guard !product.overflow else {
            self.width = 0
            self.height = 0
            return
        }

        self.width = sanitizedWidth
        self.height = sanitizedHeight
    }

    var storageCount: Int {
        guard width > 0, height > 0 else { return 0 }
        let count = width.multipliedReportingOverflow(by: height)
        guard !count.overflow else {
            return 0
        }
        return count.partialValue
    }
}

struct SpectrumHeatmapRaster: Equatable, Sendable {
    /// Positive samples through this value share the same navy scale as
    /// negative background samples. Background never enters the warm ramp.
    static let blueCeiling = 0.10

    let width: Int
    let height: Int
    let values: [Float]

    init(width: Int, height: Int, values: [Float]) {
        let resolution = SpectrumHeatmapResolution(width: width, height: height)
        self.width = resolution.width
        self.height = resolution.height

        let expectedCount = resolution.storageCount
        if values.count == expectedCount {
            self.values = values
        } else if values.count > expectedCount {
            self.values = Array(values.prefix(expectedCount))
        } else {
            self.values = values + Array(repeating: 0, count: expectedCount - values.count)
        }
    }

    func value(x: Int, y: Int) -> Float {
        guard (0..<width).contains(x), (0..<height).contains(y) else { return 0 }
        return values[y * width + x]
    }
}

struct SpectrumHeatmapRenderKey: Hashable, Sendable {
    let model: SpectrumHeatmapModel
    let domain: SpectrumHeatmapChannelDomain
    let rssiRange: ClosedRange<Double>
    let resolution: SpectrumHeatmapResolution
    let grainPhase: UInt64?

    init(
        model: SpectrumHeatmapModel, domain: SpectrumHeatmapChannelDomain, rssiRange: ClosedRange<Double>,
        resolution: SpectrumHeatmapResolution, grainPhase: UInt64? = nil
    ) {
        self.model = model
        self.domain = domain
        self.rssiRange = rssiRange
        self.resolution = resolution
        self.grainPhase = grainPhase
    }

    var computeInput: SpectrumHeatmapComputeInput {
        .init(
            envelopes: model.envelopes, domain: domain, rssiRange: rssiRange, resolution: resolution,
            focusedCount: model.focus?.envelopes.count ?? 0)
    }

    /// An aggregate frame or a previously selected AP must never be shown
    /// while the worker computes a new focus. Reuse only the same focus and
    /// unchanged segment boundaries, even if a new scan changes its RSSI.
    func canDisplayWhileRendering(_ other: Self) -> Bool {
        model.band == other.model.band
            && domain == other.domain
            && rssiRange == other.rssiRange
            && model.focus?.networkID == other.model.focus?.networkID
            && model.focus?.envelopes.map({ $0.leftX...$0.rightX })
                == other.model.focus?.envelopes.map({ $0.leftX...$0.rightX })
    }
}

enum SpectrumHeatmapRasterizer {
    /// Center-weighted anti-aliasing without extending any layer's support.
    /// Only the shared cool part of the ramp blends between signal roles.
    static func smooth(_ raster: SpectrumHeatmapRaster) -> SpectrumHeatmapRaster {
        guard raster.width > 0, raster.height > 0 else { return raster }

        var output = Array(repeating: Float(0), count: raster.values.count)

        for y in 0..<raster.height {
            for x in 0..<raster.width {
                let center = raster.value(x: x, y: y)
                // Zero is outside the drawn support. Never dilate into a
                // segment gap, or mix dark-blue background into foreground.
                guard center != 0 else { continue }
                let blueCeiling = SpectrumHeatmapRaster.blueCeiling
                let isCoolFront = center > 0 && Double(center) <= blueCeiling
                var sum = 0.0
                var count = 0.0
                for sampleY in max(0, y - 1)...min(raster.height - 1, y + 1) {
                    for sampleX in max(0, x - 1)...min(raster.width - 1, x + 1) {
                        let weight = Double((sampleX == x ? 2 : 1) * (sampleY == y ? 2 : 1))
                        let sample = raster.value(x: sampleX, y: sampleY)
                        let contribution: Double
                        if center < 0 {
                            contribution = sample <= 0 ? Double(sample) : -min(1, Double(sample) / blueCeiling)
                        } else if sample >= 0 {
                            contribution = isCoolFront ? min(Double(sample), blueCeiling) : Double(sample)
                        } else {
                            contribution = isCoolFront ? -Double(sample) * blueCeiling : 0
                        }
                        sum += contribution * weight
                        count += weight
                    }
                }

                let average = count > 0 ? sum / count : 0
                output[y * raster.width + x] = Float(min(1, max(-1, average)))
            }
        }

        return SpectrumHeatmapRaster(width: raster.width, height: raster.height, values: output)
    }

    static func cgImage(
        for raster: SpectrumHeatmapRaster,
        grainPhase: UInt64? = nil,
        color: (Float) -> SpectrumHeatmapRGB
    ) -> CGImage? {
        guard raster.width > 0, raster.height > 0 else { return nil }

        var bytes = Array(repeating: UInt8(0), count: raster.width * raster.height * 4)
        for y in 0..<raster.height {
            for x in 0..<raster.width {
                let sample = raster.value(x: x, y: y)
                let rgb = color(sample)
                let gain = grainPhase.map { grainGain(for: sample, x: x, y: y, phase: $0) } ?? 1
                let offset = (y * raster.width + x) * 4
                bytes[offset] = byte(rgb.red * gain)
                bytes[offset + 1] = byte(rgb.green * gain)
                bytes[offset + 2] = byte(rgb.blue * gain)
                bytes[offset + 3] = 255
            }
        }

        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: raster.width,
            height: raster.height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: raster.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    /// Pure display grain, never an extra observation. Protect the black
    /// mask and the transitional hues; shade only navy and the red interior.
    /// Color channels move together so the hue is unchanged.
    private static func grainGain(for sample: Float, x: Int, y: Int, phase: UInt64) -> Double {
        let value = Double(sample)
        let strength: Double
        if value < 0 {
            strength = sqrt(min(1, -value)) * 0.16
        } else {
            strength = min(1, max(0, (value - 0.72) / 0.16)) * 0.155
        }
        guard strength > 0 else { return 1 }

        // Mix single texels with tiny groups of texels so the texture reads
        // at native window scale instead of disappearing under interpolation.
        let fine = grainNoise(x: x, y: y, phase: phase)
        let clustered = grainNoise(x: x / 2, y: y / 2, phase: phase ^ 0xC6BC_2796_92B5_C323)
        return 1 + strength * (0.62 * fine + 0.38 * clustered)
    }

    private static func grainNoise(x: Int, y: Int, phase: UInt64) -> Double {
        var bits = phase ^ (UInt64(x) &* 0x9E37_79B9_7F4A_7C15) ^ (UInt64(y) &* 0xD1B5_4A32_D192_ED03)
        bits = (bits ^ (bits >> 30)) &* 0xBF58_476D_1CE4_E5B9
        bits = (bits ^ (bits >> 27)) &* 0x94D0_49BB_1331_11EB
        bits ^= bits >> 31
        return 2 * Double(bits & 0xFFFF) / 65_535 - 1
    }

    private static func byte(_ value: Double) -> UInt8 {
        UInt8((min(1, max(0, value)) * 255).rounded())
    }

}

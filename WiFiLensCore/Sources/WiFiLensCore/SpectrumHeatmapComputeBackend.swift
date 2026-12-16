import Foundation

struct SpectrumHeatmapComputeInput: Equatable, Sendable {
    let envelopes: [SpectrumHeatmapEnvelope]
    let domain: SpectrumHeatmapChannelDomain
    let rssiRange: ClosedRange<Double>
    let resolution: SpectrumHeatmapResolution
    /// Focus segments occupy the prefix. Zero means all envelopes use the primary ramp.
    var focusedCount: Int = 0

    var isValid: Bool {
        resolution.storageCount > 0
            && domain.span > 0
            && rssiRange.lowerBound.isFinite
            && rssiRange.upperBound.isFinite
            && rssiRange.lowerBound < rssiRange.upperBound
            && (0...envelopes.count).contains(focusedCount)
    }
}

enum SpectrumHeatmapBackendKind: Equatable, Sendable {
    case cpu
    case metal
}

/// Selects the compute backend once for a render worker lifetime. The factory
/// is injectable so fallback behavior can be tested without depending on the
/// host GPU or Metal library loading.
struct SpectrumHeatmapComputeBackendFactory: Sendable {
    private let metalFactory: @Sendable () -> (any SpectrumHeatmapComputeBackend)?

    init(
        metalFactory: @escaping @Sendable () -> (any SpectrumHeatmapComputeBackend)?
    ) {
        self.metalFactory = metalFactory
    }

    static let live = SpectrumHeatmapComputeBackendFactory {
        MetalHeatmapComputeBackend()
    }

    func makeBackend() -> any SpectrumHeatmapComputeBackend {
        metalFactory() ?? CPUHeatmapComputeBackend()
    }
}

protocol SpectrumHeatmapComputeBackend: Sendable {
    var kind: SpectrumHeatmapBackendKind { get }

    func compute(
        _ input: SpectrumHeatmapComputeInput
    ) async throws -> SpectrumHeatmapRaster
}

struct CPUHeatmapComputeBackend: SpectrumHeatmapComputeBackend, Sendable {
    let kind: SpectrumHeatmapBackendKind = .cpu

    init() {}

    func compute(
        _ input: SpectrumHeatmapComputeInput
    ) async throws -> SpectrumHeatmapRaster {
        let raw = CPUHeatmapFieldGenerator().generate(
            envelopes: input.envelopes,
            domain: input.domain,
            rssiRange: input.rssiRange,
            resolution: input.resolution, focusedCount: input.focusedCount
        )
        return SpectrumHeatmapRasterizer.smooth(raw)
    }
}

struct SpectrumHeatmapMetalEnvelope: Equatable, Sendable {
    var geometry: SIMD4<Float>
    var controlAndPadding: SIMD4<Float>

    init(envelope: SpectrumHeatmapEnvelope) {
        geometry = SIMD4(
            Float(envelope.leftX),
            Float(envelope.rightX),
            Float(envelope.peakRSSI),
            Float(envelope.baselineRSSI)
        )
        controlAndPadding = SIMD4(Float(envelope.resolvedControlX), 0, 0, 0)
    }
}

struct SpectrumHeatmapMetalParameters: Equatable, Sendable {
    var domainAndRSSI: SIMD4<Float>
    var raster: SIMD4<UInt32>

    init(input: SpectrumHeatmapComputeInput) {
        domainAndRSSI = SIMD4(
            Float(input.domain.minChannelCoordinate),
            Float(input.domain.maxChannelCoordinate),
            Float(input.rssiRange.lowerBound),
            Float(input.rssiRange.upperBound)
        )
        raster = SIMD4(
            UInt32(clamping: input.resolution.width),
            UInt32(clamping: input.resolution.height),
            UInt32(clamping: input.envelopes.count),
            UInt32(clamping: input.focusedCount)
        )
    }
}

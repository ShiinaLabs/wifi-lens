import Foundation

struct CPUHeatmapFieldGenerator: Sendable {
    func generate(
        envelopes: [SpectrumHeatmapEnvelope],
        domain: SpectrumHeatmapChannelDomain,
        rssiRange: ClosedRange<Double>,
        resolution: SpectrumHeatmapResolution,
        focusedCount: Int = 0
    ) -> SpectrumHeatmapRaster {
        let storageCount = resolution.storageCount
        var values = Array(repeating: Float(0), count: storageCount)
        guard storageCount > 0,
            domain.span > 0,
            rssiRange.lowerBound.isFinite,
            rssiRange.upperBound.isFinite,
            rssiRange.lowerBound < rssiRange.upperBound,
            (0...envelopes.count).contains(focusedCount)
        else {
            return SpectrumHeatmapRaster(width: resolution.width, height: resolution.height, values: values)
        }

        let rssiSpan = rssiRange.upperBound - rssiRange.lowerBound
        let rssiRows = (0..<resolution.height).map { y in
            rssiRange.lowerBound + (1 - (Double(y) + 0.5) / Double(resolution.height)) * rssiSpan
        }
        let geometry = envelopes.map { ($0.gaussian, $0.resolvedControlX) }
        let halfColumnWidth = domain.span / (2 * Double(resolution.width))

        for x in 0..<resolution.width {
            let channel =
                domain.minChannelCoordinate
                + ((Double(x) + 0.5) / Double(resolution.width)) * domain.span
            let columns = geometry.enumerated().compactMap { index, envelope -> EnvelopeColumn? in
                let (gaussian, controlX) = envelope
                let isPrimary = focusedCount == 0 || index < focusedCount
                // In focus mode display uses nearest texels. Only admit a
                // foreground texel whose entire frequency cell fits the segment.
                let inset = focusedCount > 0 && isPrimary ? halfColumnWidth : 0
                guard channel >= gaussian.leftX + inset, channel <= gaussian.rightX - inset else { return nil }
                let curve = gaussian.value(atX: channel)
                let height = curve - gaussian.baselineY
                let amplitude = gaussian.peakY - gaussian.baselineY
                let halfWidth = (gaussian.rightX - gaussian.leftX) / 2
                guard height > 0, amplitude > 0, halfWidth > 0 else { return nil }
                let centerX = (gaussian.leftX + gaussian.rightX) / 2
                let controlOffset = min(1, abs(controlX - centerX) / halfWidth)
                let controlDistance = smoothstep(abs(channel - controlX) / halfWidth)
                let profile = min(1, height / amplitude)
                return EnvelopeColumn(
                    isPrimary: isPrimary,
                    baseline: gaussian.baselineY,
                    curve: curve,
                    edgeFade: min(1.35, height * 0.45),
                    tail: smoothstep(height / 0.8),
                    transverse: sqrt(profile),
                    controlWeight: 1 - 0.18 * controlOffset * controlDistance,
                    strength: 0.36 + 0.64 * smoothstep((gaussian.peakY + 94) / 44)
                )
            }
            guard !columns.isEmpty else { continue }

            for (y, rssi) in rssiRows.enumerated() {
                var primary = 0.0
                var background = 0.0
                for column in columns where rssi >= column.baseline {
                    let depth = column.curve - rssi
                    guard depth > -column.edgeFade else { continue }
                    let coverage = column.tail * smoothstep((depth + column.edgeFade) / (2.2 * column.edgeFade))
                    if column.isPrimary {
                        // The fill is modeled from scan RSSI and nominal
                        // geometry, not AP count, utilization, or RF noise.
                        let body = 0.31 + 0.69 * (1 - exp(-max(0, depth) / 15))
                        // Let the modeled body fill out inside its own contour.
                        // Near the local top retain the original shoulder so
                        // the peak and its cool-to-warm transition stay defined.
                        let inside = 0.72 * smoothstep((depth - 6) / 10)
                        let lateral = column.transverse + (1 - column.transverse) * inside
                        primary = max(
                            primary, coverage * lateral * column.strength * body * column.controlWeight)
                    } else {
                        let strength = (0.30 + 0.70 * column.transverse) * (0.55 + 0.45 * column.strength)
                        background = max(background, coverage * strength)
                    }
                }
                // Let the blue background remain visible beneath a very low
                // front edge. It cannot change the selected AP's warm core.
                let blue = background
                values[y * resolution.width + x] = Float(
                    primary > blue * SpectrumHeatmapRaster.blueCeiling ? primary : -blue)
            }
        }

        return SpectrumHeatmapRaster(width: resolution.width, height: resolution.height, values: values)
    }

    private struct EnvelopeColumn {
        let isPrimary: Bool
        let baseline: Double
        let curve: Double
        let edgeFade: Double
        let tail: Double
        let transverse: Double
        let controlWeight: Double
        let strength: Double
    }

    private func smoothstep(_ value: Double) -> Double {
        let clamped = min(1, max(0, value))
        return clamped * clamped * (3 - 2 * clamped)
    }
}

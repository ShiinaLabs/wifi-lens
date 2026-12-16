import ChartLens

/// An anonymous spectrum envelope contributed by one network in the current
/// scan. It intentionally contains no access-point identity or time data.
struct SpectrumHeatmapEnvelope: Hashable, Sendable {
    let leftX: Double
    let rightX: Double
    let peakRSSI: Double
    let baselineRSSI: Double
    /// Observed control channel; nil for a secondary segment without one.
    let controlX: Double?

    init(leftX: Double, rightX: Double, peakRSSI: Double, baselineRSSI: Double, controlX: Double? = nil) {
        self.leftX = leftX
        self.rightX = rightX
        self.peakRSSI = peakRSSI
        self.baselineRSSI = baselineRSSI
        self.controlX = controlX
    }

    var resolvedControlX: Double {
        if let controlX, controlX >= leftX, controlX <= rightX { return controlX }
        return (leftX + rightX) / 2
    }

    var gaussian: GaussianEnvelope {
        SpectrumEnvelopeGeometry(
            leftX: leftX,
            rightX: rightX,
            peakRSSI: peakRSSI,
            baselineRSSI: baselineRSSI
        ).gaussian
    }
}

/// The current-scan view for one band. Access-point identity lives only in
/// the optional focus; the renderer receives anonymous geometry.
struct SpectrumHeatmapModel: Hashable, Sendable {
    struct Focus: Hashable, Sendable {
        let networkID: String
        let envelopes: [SpectrumHeatmapEnvelope]
    }

    let band: ChannelBand
    let channels: [Int]
    private let otherEnvelopes: [SpectrumHeatmapEnvelope]
    let focus: Focus?

    var envelopes: [SpectrumHeatmapEnvelope] {
        guard let focus else { return otherEnvelopes }
        return focus.envelopes + otherEnvelopes
    }

    init(band: ChannelBand, channels: [Int], envelopes: [SpectrumHeatmapEnvelope], focus: Focus? = nil) {
        self.band = band
        self.channels = channels
        self.otherEnvelopes = envelopes
        self.focus = focus
    }
}

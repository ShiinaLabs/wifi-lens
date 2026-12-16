import CoreGraphics

/// The same channel-coordinate domain used by `WiFiBandChart` and ChartLens.
/// Regulatory channel lists do not compress or clip the numeric chart coordinates;
/// both chart types label the same unzoomed coordinate ticks.
struct SpectrumHeatmapChannelDomain: Hashable, Sendable {
    let minChannelCoordinate: Double
    let maxChannelCoordinate: Double

    var span: Double { maxChannelCoordinate - minChannelCoordinate }

    init(minChannelCoordinate: Double, maxChannelCoordinate: Double) {
        self.minChannelCoordinate = minChannelCoordinate
        self.maxChannelCoordinate = maxChannelCoordinate
    }
}

enum SpectrumHeatmapLayout {
    private static let emptyUpperRSSI = -30.0

    static func channelDomain(channels: [Int], band: ChannelBand) -> SpectrumHeatmapChannelDomain? {
        guard !channels.isEmpty else { return nil }
        let minChannel = band == .band24GHz ? -1.0 : 1.0
        return SpectrumHeatmapChannelDomain(
            minChannelCoordinate: minChannel,
            maxChannelCoordinate: Double(band.maxChannel)
        )
    }

    static func xPosition(
        forChannelCoordinate channel: Double,
        domain: SpectrumHeatmapChannelDomain,
        in rect: CGRect
    ) -> CGFloat? {
        guard rect.width > 0, domain.span > 0, channel.isFinite,
            channel >= domain.minChannelCoordinate,
            channel <= domain.maxChannelCoordinate
        else { return nil }
        return rect.minX + CGFloat((channel - domain.minChannelCoordinate) / domain.span) * rect.width
    }

    static func channelCoordinate(
        forX x: CGFloat,
        domain: SpectrumHeatmapChannelDomain,
        in rect: CGRect
    ) -> Double? {
        guard rect.width > 0, domain.span > 0,
            x >= rect.minX, x <= rect.maxX
        else { return nil }
        return domain.minChannelCoordinate + Double((x - rect.minX) / rect.width) * domain.span
    }

    static func yPosition(forRSSI rssi: Double, in rect: CGRect, rssiRange: ClosedRange<Double>) -> CGFloat? {
        guard rect.height > 0, rssi.isFinite, rssiRange.lowerBound < rssiRange.upperBound else { return nil }
        let clamped = min(rssiRange.upperBound, max(rssiRange.lowerBound, rssi))
        let normalized = (clamped - rssiRange.lowerBound) / (rssiRange.upperBound - rssiRange.lowerBound)
        return rect.maxY - CGFloat(normalized) * rect.height
    }

    static func rssi(forY y: CGFloat, in rect: CGRect, rssiRange: ClosedRange<Double>) -> Double? {
        guard rect.height > 0, y >= rect.minY, y <= rect.maxY,
            rssiRange.lowerBound < rssiRange.upperBound
        else { return nil }
        let normalized = Double((rect.maxY - y) / rect.height)
        return rssiRange.lowerBound + normalized * (rssiRange.upperBound - rssiRange.lowerBound)
    }

    /// Matches `BandChartViewModel`'s rounded upper Y bound for the strongest
    /// currently displayed spectrum series.
    static func rssiRange(for peakRSSIs: [Double]) -> ClosedRange<Double> {
        let lower = Double(Constants.rssiNoiseFloor)
        let strongest = peakRSSIs.max() ?? emptyUpperRSSI
        let roundedUpper = min(0, ceil(strongest / 10.0) * 10.0)
        return lower...max(lower + 10, roundedUpper)
    }

    static func channelTicks(
        channels: [Int],
        band: ChannelBand,
        in rect: CGRect,
        minimumSpacing: CGFloat = 32
    ) -> [(channel: Int, x: CGFloat)] {
        guard let domain = channelDomain(channels: channels, band: band) else { return [] }
        let ticks = BandChartLayout.axisTickValues(
            xMin: domain.minChannelCoordinate,
            xMax: domain.maxChannelCoordinate,
            maxChannel: band.maxChannel,
            axisTickStartChannel: 1
        )
        var previousX = -CGFloat.greatestFiniteMagnitude
        return ticks.compactMap { channel in
            guard let x = xPosition(forChannelCoordinate: Double(channel), domain: domain, in: rect),
                x - previousX >= minimumSpacing
            else { return nil }
            previousX = x
            return (channel: channel, x: x)
        }
    }
}

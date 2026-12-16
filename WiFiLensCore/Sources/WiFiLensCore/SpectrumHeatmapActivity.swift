import ChartLens
import Foundation

/// Converts current-scan networks into anonymous frequency envelopes.
enum SpectrumHeatmapActivity {
    static func envelope(for network: WiFiNetwork, band: ChannelBand) -> SpectrumHeatmapEnvelope? {
        envelopes(for: network, rssi: Double(network.rssi), band: band).first
    }

    static func envelope(
        for network: WiFiNetwork,
        rssi: Double,
        band: ChannelBand
    ) -> SpectrumHeatmapEnvelope? {
        envelopes(for: network, rssi: rssi, band: band).first
    }

    static func envelopes(for network: WiFiNetwork, band: ChannelBand) -> [SpectrumHeatmapEnvelope] {
        envelopes(for: network, rssi: Double(network.rssi), band: band)
    }

    private static func envelopes(
        for network: WiFiNetwork,
        rssi: Double,
        band: ChannelBand
    ) -> [SpectrumHeatmapEnvelope] {
        let channel = network.channel
        guard channel.band == band,
            (1...band.maxChannel).contains(channel.channelNumber),
            rssi.isFinite,
            rssi >= Double(Constants.rssiNoiseFloor),
            rssi <= 0,
            channel.channelWidthMHz > 0
        else { return [] }

        let shouldReadOperation = band == .band5GHz || (band == .band24GHz && channel.channelWidthMHz == 40)
        let operation = shouldReadOperation ? network.informationElements : nil
        guard let blocks = ChannelSpanCalculator.spectrumBlocks(for: channel, operation: operation) else { return [] }
        return blocks.byFrequency.map { block in
            SpectrumHeatmapEnvelope(
                leftX: Double(block.lowerBound), rightX: Double(block.upperBound), peakRSSI: rssi,
                baselineRSSI: Double(Constants.rssiNoiseFloor),
                controlX: block.contains(channel.channelNumber) ? Double(channel.channelNumber) : nil)
        }
    }

    static func gaussianEnvelope(for envelope: SpectrumHeatmapEnvelope) -> GaussianEnvelope {
        envelope.gaussian
    }
}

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

        let shouldParseOperation =
            (band == .band24GHz && channel.channelWidthMHz == 40)
            || (band == .band5GHz && channel.channelWidthMHz >= 80)
        let operation = shouldParseOperation ? network.informationElements : nil
        func makeEnvelope(_ left: Int, _ right: Int) -> SpectrumHeatmapEnvelope {
            SpectrumHeatmapEnvelope(
                leftX: Double(left), rightX: Double(right), peakRSSI: rssi,
                baselineRSSI: Double(Constants.rssiNoiseFloor),
                controlX: (left...right).contains(channel.channelNumber) ? Double(channel.channelNumber) : nil)
        }

        if operation?.vhtChannelOperation == .eightyPlusEightyMHz {
            if let (first, second) = operation?.vht80Plus80Centers,
                isFiveGHzEightyMHzCenter(first),
                isFiveGHzEightyMHzCenter(second),
                [first, second].contains(where: {
                    abs($0 - channel.channelNumber) == 2 || abs($0 - channel.channelNumber) == 6
                })
            {
                return [first, second].sorted().map { makeEnvelope($0 - 8, $0 + 8) }
            }
            // No trustworthy second center: retain only the primary 80 MHz
            // channel block and never infer a span across the missing data.
            let primary = ChannelSpanCalculator.channelBlock(
                primaryChannel: channel.channelNumber, widthMHz: 80, band: band)
            return [makeEnvelope(primary.left, primary.right)]
        }

        let block = ChannelSpanCalculator.channelBlock(for: channel, htOperation: operation?.htChannelOperation)
        guard block.right > block.left else { return [] }
        return [makeEnvelope(block.left, block.right)]
    }

    private static func isFiveGHzEightyMHzCenter(_ center: Int) -> Bool {
        // Reuse Spectrum's canonical block table to reject out-of-band and
        // unaligned advertised centers, not regulatory availability guesses.
        guard center > 8, center + 8 <= ChannelBand.band5GHz.maxChannel else { return false }
        let block = ChannelSpanCalculator.channelBlock(
            primaryChannel: center - 6, widthMHz: 80, band: .band5GHz)
        return block.left == center - 8 && block.right == center + 8
    }

    static func gaussianEnvelope(for envelope: SpectrumHeatmapEnvelope) -> GaussianEnvelope {
        envelope.gaussian
    }
}

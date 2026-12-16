import Foundation
import Testing

@testable import WiFiLensCore

struct ChannelSeriesDataBuilderTests {
    private func htOperationIE(primaryChannel: UInt8, offset: UInt8, staChannelWidthAny: Bool = false) -> Data {
        var payload = [UInt8](repeating: 0, count: 22)
        payload[0] = primaryChannel
        payload[1] = (offset & 0x03) | (staChannelWidthAny ? 0x04 : 0)
        return Data([61, UInt8(payload.count)] + payload)
    }

    @Test func seriesWidthLabelDistinguishesKnown20FromUnknown() {
        let known20 = WiFiNetwork(
            ssid: "Known20",
            bssid: "AA:BB:CC:DD:EE:20",
            rssi: -50,
            channel: WiFiChannel(band: .band24GHz, channelNumber: 6, channelWidthMHz: 20),
            ieData: htOperationIE(primaryChannel: 6, offset: 0)
        )
        let unknown = WiFiNetwork(
            ssid: "Unknown",
            bssid: "AA:BB:CC:DD:EE:21",
            rssi: -55,
            channel: WiFiChannel(band: .band24GHz, channelNumber: 11, channelWidthMHz: 20),
            ieData: Data([61, 1, 11])
        )

        let series = ChannelSeriesDataBuilder.toSeriesData(
            [known20, unknown],
            colorHasher: SSIDColorHasher()
        )

        #expect(series.first(where: { $0.bssid == known20.bssid })?.channelWidth == "20")
        #expect(series.first(where: { $0.bssid == unknown.bssid })?.channelWidth == "")
    }

    @Test func seriesUsesHTOperationDirectionFor24GHz40MHzGeometry() {
        let above = WiFiNetwork(
            ssid: "Above",
            bssid: "AA:BB:CC:DD:EE:22",
            rssi: -50,
            channel: WiFiChannel(band: .band24GHz, channelNumber: 6, channelWidthMHz: 40),
            ieData: htOperationIE(primaryChannel: 6, offset: 1, staChannelWidthAny: true)
        )
        let below = WiFiNetwork(
            ssid: "Below",
            bssid: "AA:BB:CC:DD:EE:23",
            rssi: -55,
            // Deliberately disagree with the IE to verify the explicit BSS
            // operation direction takes precedence over CoreWLAN metadata.
            channel: WiFiChannel(
                band: .band24GHz,
                channelNumber: 11,
                channelWidthMHz: 40,
                spanDirection: .upper
            ),
            ieData: htOperationIE(primaryChannel: 11, offset: 3, staChannelWidthAny: true)
        )

        let series = ChannelSeriesDataBuilder.toSeriesData(
            [above, below],
            colorHasher: SSIDColorHasher()
        )

        let aboveSeries = series.first(where: { $0.bssid == above.bssid })
        let belowSeries = series.first(where: { $0.bssid == below.bssid })
        #expect(aboveSeries?.left == 4)
        #expect(aboveSeries?.right == 12)
        #expect(belowSeries?.left == 5)
        #expect(belowSeries?.right == 13)

        let aboveHeat = SpectrumHeatmapActivity.envelope(for: above, band: .band24GHz)
        let belowHeat = SpectrumHeatmapActivity.envelope(for: below, band: .band24GHz)
        #expect(aboveHeat?.leftX == aboveSeries.map { Double($0.left) })
        #expect(aboveHeat?.rightX == aboveSeries.map { Double($0.right) })
        #expect(belowHeat?.leftX == belowSeries.map { Double($0.left) })
        #expect(belowHeat?.rightX == belowSeries.map { Double($0.right) })
    }

    @Test(arguments: [36, 100])
    func oneSeriesAndTheHeatmapUseTheSameTwo80Plus80Blocks(primaryChannel: Int) throws {
        let network = WiFiNetwork(
            ssid: "VHT80Plus80",
            bssid: "AA:BB:CC:DD:EE:88",
            rssi: -50,
            // CoreWLAN can report a scalar 160 for this non-contiguous BSS.
            channel: WiFiChannel(band: .band5GHz, channelNumber: primaryChannel, channelWidthMHz: 160),
            ieData: Data([192, 5, 3, 42, 106, 0, 0])
        ).preparingInformationElements()

        let series = ChannelSeriesDataBuilder.toSeriesData([network], colorHasher: SSIDColorHasher())
        let item = try #require(series.first)
        let other = try #require(item.domain.secondarySpectrumBlock)
        let selectedBlock = item.left...item.right
        #expect(series.count == 1)
        #expect(item.id == network.id)
        #expect(item.channelWidth == "80+80")
        #expect(selectedBlock.contains(primaryChannel))
        #expect(!selectedBlock.contains(80) && !other.contains(80))

        let upperSpans = [selectedBlock, other].sorted { $0.lowerBound < $1.lowerBound }
        let lowerSpans = SpectrumHeatmapActivity.envelopes(for: network, band: .band5GHz).map {
            Int($0.leftX)...Int($0.rightX)
        }
        #expect(upperSpans == [34...50, 98...114])
        #expect(lowerSpans == upperSpans)
    }

    @Test(arguments: [UInt8(0), 108, 155])
    func untrustworthy80Plus80CentersFallBackToOnlyThePrimaryBlock(secondCenter: UInt8) throws {
        let firstCenter: UInt8 = secondCenter == 155 ? 106 : 42
        let network = WiFiNetwork(
            ssid: "VHT80Plus80",
            bssid: "AA:BB:CC:DD:EE:89",
            rssi: -50,
            channel: WiFiChannel(band: .band5GHz, channelNumber: 36, channelWidthMHz: 160),
            ieData: Data([192, 5, 3, firstCenter, secondCenter, 0, 0])
        )

        let item = try #require(ChannelSeriesDataBuilder.toSeriesData([network], colorHasher: SSIDColorHasher()).first)
        #expect(item.left == 34 && item.right == 50)
        #expect(item.domain.secondarySpectrumBlock == nil)
        let lowerSpans = SpectrumHeatmapActivity.envelopes(for: network, band: .band5GHz).map {
            Int($0.leftX)...Int($0.rightX)
        }
        #expect(lowerSpans == [34...50])
    }

    @Test(arguments: [80, 160])
    func ordinaryContiguousWidthsKeepTheirExistingGeometry(width: Int) throws {
        let vhtWidth: UInt8 = width == 80 ? 1 : 2
        let network = WiFiNetwork(
            ssid: "Contiguous BSS",
            bssid: "AA:BB:CC:DD:EE:90",
            rssi: -50,
            channel: WiFiChannel(band: .band5GHz, channelNumber: 36, channelWidthMHz: width),
            ieData: Data([192, 5, vhtWidth, 42, 0, 0, 0])
        )
        let item = try #require(ChannelSeriesDataBuilder.toSeriesData([network], colorHasher: SSIDColorHasher()).first)
        #expect(item.left == 34 && item.right == (width == 80 ? 50 : 66))
        #expect(item.domain.secondarySpectrumBlock == nil)
    }
}

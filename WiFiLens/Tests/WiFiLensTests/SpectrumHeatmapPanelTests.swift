import AppKit
import Foundation
import SwiftUI
import Testing

@testable import WiFiLensCore
@testable import WiFi_Lens

@Suite @MainActor struct SpectrumHeatmapPanelTests {
    private func makeNetwork(
        bssid: String,
        rssi: Int = -50,
        band: ChannelBand = .band24GHz,
        channel: Int = 6,
        widthMHz: Int = 20,
        ssid: String? = "TestNet"
    ) -> WiFiNetwork {
        WiFiNetwork(
            ssid: ssid,
            bssid: bssid,
            rssi: rssi,
            channel: WiFiChannel(
                band: band,
                channelNumber: channel,
                channelWidthMHz: widthMHz
            )
        )
    }

    private func applyCurrentScan(_ networks: [WiFiNetwork], to viewModel: ScannerViewModel) {
        viewModel.debugApplyNetworksForTesting(
            networks,
            supportedBands: Set(ChannelBand.allCases),
            timestamp: Date(timeIntervalSince1970: 100)
        )
    }

    @Test func panelConstructsForEveryBandAndKeepsToolbarLegend() {
        let viewModel = ScannerViewModel()

        for band in ChannelBand.allCases {
            let panel = SpectrumHeatmapPanel(viewModel: viewModel, band: band)
            _ = panel.body
            _ = panel.heatmapToolbarContent
        }
    }

    @Test func emptyCurrentScanUsesTheNormalEmptyState() {
        let model = SpectrumHeatmapModel(band: .band5GHz, channels: [36], envelopes: [])

        #expect(SpectrumHeatmapPanel.shouldShowEmptyState(for: model))
        #expect(
            !SpectrumHeatmapPanel.shouldShowEmptyState(
                for: SpectrumHeatmapModel(
                    band: .band5GHz,
                    channels: [36],
                    envelopes: [
                        SpectrumHeatmapEnvelope(
                            leftX: 34,
                            rightX: 38,
                            peakRSSI: -50,
                            baselineRSSI: -100
                        )
                    ]
                )))
    }

    @Test func currentBandAggregateAccessibilityLabelUsesRSSIContext() {
        let label = SpectrumHeatmapPanel.accessibilityLabel(for: .band5GHz, rssiRange: -100...(-20))
        let normalized =
            label
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: "дБм", with: "dBm")

        #expect(normalized.contains(ChannelBand.band5GHz.displayName))
        #expect(normalized.contains("RSSI"))
        #expect(normalized.contains("-100"))
        #expect(normalized.contains("-20 dBm"))
    }

    @Test func axesUseSpectrumRSSIRangeAndNoTimeLabels() {
        let range = SpectrumHeatmapLayout.rssiRange(for: [-45])
        #expect(
            SpectrumHeatmapPanel.rssiAxisLabels(for: range) == ["-100", "-90", "-80", "-70", "-60", "-50", "-40 dBm"])
        #expect(SpectrumHeatmapPanel.timeAxisLabels.isEmpty)
    }

    @Test func onlyTheTopRSSILabelCanMoveRightToFitItsText() {
        #expect(SpectrumHeatmapPanel.rssiLabelTrailingX(plotMinX: 38, topmostLabelWidth: nil) == 34)
        #expect(SpectrumHeatmapPanel.rssiLabelTrailingX(plotMinX: 38, topmostLabelWidth: 24) == 34)
        #expect(SpectrumHeatmapPanel.rssiLabelTrailingX(plotMinX: 38, topmostLabelWidth: 38) == 42)
    }

    @Test func panelUsesDenserHorizontalSamplingForWiderBands() {
        #expect(SpectrumHeatmapPanel.rasterResolution(for: .band24GHz) == .standard)
        #expect(SpectrumHeatmapPanel.rasterResolution(for: .band5GHz) == .wideBand)
        #expect(SpectrumHeatmapPanel.rasterResolution(for: .band6GHz) == .wideBand)
    }

    @Test func heatmapAndUnzoomedSpectrumUseTheSameHorizontalPlotInsets() {
        for width in [320.0, 1_200.0] {
            let size = CGSize(width: width, height: 240)
            let heatmap = SpectrumHeatmapPanel.plotRect(in: size)
            let spectrum = BandChartLayout.chartStyle.chartRect(size: size)
            #expect(heatmap.minX == spectrum.minX)
            #expect(heatmap.maxX == spectrum.maxX)
        }
    }

    @Test(arguments: [false, true])
    func panelFollowsAvailableSizeAcrossResizes(hasNetworks: Bool) {
        let viewModel = ScannerViewModel()
        applyCurrentScan(
            hasNetworks ? [makeNetwork(bssid: "aa:bb:cc:dd:ee:01")] : [],
            to: viewModel
        )
        let controller = NSHostingController(
            rootView: SpectrumHeatmapPanel(
                viewModel: viewModel,
                band: .band24GHz
            ))
        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled, .resizable]

        // Exercise both expansion and compression on the same mounted panel.
        for size in [
            CGSize(width: 1_200, height: 600),
            CGSize(width: 320, height: 100),
            CGSize(width: 700, height: 300),
            CGSize(width: 320, height: 100),
        ] {
            window.setContentSize(size)
            window.layoutIfNeeded()
            let measured = controller.sizeThatFits(in: size)
            #expect(abs(measured.width - size.width) <= 1)
            #expect(
                abs(measured.height - size.height) <= 1,
                "Heatmap must fill its panel without overflowing after a resize")
        }
    }

    @Test func maximumHeatmapColorIsWarmAndNotWhite() {
        let maximum = SpectrumHeatmapColor.components(forIntensity: 1)

        #expect(maximum.red > 0.4 && maximum.red > 3 * max(maximum.green, maximum.blue))
        #expect(maximum.green < 1)
        #expect(maximum.blue < 0.5)
    }

    @Test func currentScanProducesOneAnonymousEnvelopePerValidNetwork() {
        let viewModel = ScannerViewModel()
        applyCurrentScan(
            [
                makeNetwork(bssid: "aa:bb:cc:dd:ee:01", rssi: -45, channel: 1),
                makeNetwork(bssid: "aa:bb:cc:dd:ee:02", rssi: -90, channel: 11),
            ], to: viewModel)

        let model = viewModel.heatmapModel(for: .band24GHz)

        #expect(model.envelopes.count == 2)
        #expect(model.envelopes.allSatisfy { $0.leftX < $0.rightX })
        #expect(model.envelopes.allSatisfy { $0.peakRSSI == -45 || $0.peakRSSI == -90 })
    }

    @Test func currentScanEnvelopesRemainIsolatedByRequestedBand() {
        let viewModel = ScannerViewModel()
        applyCurrentScan(
            [
                makeNetwork(bssid: "aa:bb:cc:dd:ee:01", band: .band24GHz, channel: 6),
                makeNetwork(bssid: "aa:bb:cc:dd:ee:02", band: .band5GHz, channel: 36),
                makeNetwork(bssid: "aa:bb:cc:dd:ee:03", band: .band6GHz, channel: 5),
            ], to: viewModel)

        #expect(viewModel.heatmapModel(for: .band24GHz).envelopes.map(\.leftX) == [4])
        #expect(viewModel.heatmapModel(for: .band5GHz).envelopes.map(\.leftX) == [34])
        #expect(viewModel.heatmapModel(for: .band6GHz).envelopes.map(\.leftX) == [3])
    }

    @Test func emptyCurrentScanProducesNoEnvelopes() {
        let viewModel = ScannerViewModel()
        applyCurrentScan([], to: viewModel)

        #expect(viewModel.heatmapModel(for: .band5GHz).envelopes.isEmpty)
    }

    @Test func filtersVisibilityAndSelectionDoNotChangeCurrentScanHeatmapInput() {
        let viewModel = ScannerViewModel()
        let network = makeNetwork(bssid: "aa:bb:cc:dd:ee:01", ssid: nil)
        applyCurrentScan([network], to: viewModel)
        let expected = viewModel.heatmapModel(for: .band24GHz)

        viewModel.globalFilterQuery = "does-not-match"
        viewModel.setFilterQuery("also-does-not-match", for: .primary)
        viewModel.hiddenBSSIDs.insert(network.bssid)
        viewModel.hiddenBands.insert(network.channel.band.id)
        viewModel.hideHiddenSSIDs = true
        viewModel.selectedNetworkID = network.id

        #expect(viewModel.heatmapModel(for: .band24GHz) == expected)
    }

    @Test func spectrumPanelUsesTheExactSharedSelectionIncludingSameChannelAPs() {
        let viewModel = ScannerViewModel()
        let first = makeNetwork(bssid: "aa:bb:cc:dd:ee:01", rssi: -45)
        let second = makeNetwork(bssid: "aa:bb:cc:dd:ee:02", rssi: -70)
        let otherBand = makeNetwork(bssid: "aa:bb:cc:dd:ee:03", band: .band5GHz, channel: 36)
        applyCurrentScan([first, second, otherBand], to: viewModel)
        let panel = SpectrumPanelView(
            viewModel: viewModel, panelID: .primary, isVendorColumnAvailable: false,
            band: .constant(.band24GHz), chartType: .constant(.heatmap),
            selectedNetworkID: Binding(get: { viewModel.selectedNetworkID }, set: { viewModel.selectedNetworkID = $0 }),
            sortOrder: .constant([]), hiddenColumns: .constant([])
        )

        let all = panel.heatmapPanel.model
        #expect(all.focus == nil)
        #expect(all.envelopes.count == 2)
        for network in [first, second] {
            viewModel.selectedNetworkID = network.id
            let focus = panel.heatmapPanel.model.focus
            #expect(focus?.networkID == network.id)
            #expect(focus?.envelopes.map(\.peakRSSI) == [Double(network.rssi)])
        }

        for selectedID in [otherBand.id, "not-in-scan", nil] {
            viewModel.selectedNetworkID = selectedID
            #expect(panel.heatmapPanel.model == all)
        }
    }

    @Test func eightyPlusEightyFocusUsesOnlyTheAdvertisedSegments() {
        let viewModel = ScannerViewModel()
        let channel = WiFiChannel(band: .band5GHz, channelNumber: 36, channelWidthMHz: 80)
        func selected(secondCenter: UInt8) -> WiFiNetwork {
            WiFiNetwork(
                ssid: "Test", bssid: "aa:bb:cc:dd:ee:01", rssi: -48, channel: channel,
                ieData: Data([192, 5, 1, 42, secondCenter, 255, 255]))
        }
        func extents(_ network: WiFiNetwork) -> [ClosedRange<Double>] {
            applyCurrentScan([network], to: viewModel)
            let focus = viewModel.heatmapModel(for: .band5GHz, selectedID: network.id).focus
            return focus?.envelopes.map { $0.leftX...$0.rightX } ?? []
        }

        #expect(extents(selected(secondCenter: 106)) == [34...50, 98...114])
        #expect(extents(selected(secondCenter: 108)) == [34...50])
    }

    @Test func batchPhaseDoesNotDependOnSelectionOrResultOrdering() {
        let viewModel = ScannerViewModel()
        let first = makeNetwork(bssid: "aa:bb:cc:dd:ee:01", rssi: -45)
        let second = makeNetwork(bssid: "aa:bb:cc:dd:ee:02", rssi: -70)
        #expect(SpectrumHeatmapPanel.grainPhase(for: viewModel.lastObservationTimestamp) == nil)
        let initialTime = Date(timeIntervalSince1970: 100)
        viewModel.debugApplyNetworksForTesting([first, second], supportedBands: [.band24GHz], timestamp: initialTime)
        let initial = viewModel.heatmapModel(for: .band24GHz)
        let phase = SpectrumHeatmapPanel.grainPhase(for: viewModel.lastObservationTimestamp)
        viewModel.selectedNetworkID = second.id
        #expect(SpectrumHeatmapPanel.grainPhase(for: viewModel.lastObservationTimestamp) == phase)
        viewModel.debugApplyNetworksForTesting([second, first], supportedBands: [.band24GHz], timestamp: initialTime)
        #expect(SpectrumHeatmapPanel.grainPhase(for: viewModel.lastObservationTimestamp) == phase)
        #expect(viewModel.heatmapModel(for: .band24GHz) == initial)
        viewModel.debugApplyNetworksForTesting(
            [second, first], supportedBands: [.band24GHz], timestamp: initialTime.addingTimeInterval(1))
        #expect(SpectrumHeatmapPanel.grainPhase(for: viewModel.lastObservationTimestamp) != phase)
        #expect(viewModel.heatmapModel(for: .band24GHz) == initial)
    }

    @Test func malformedAndOtherBandNetworksAreSkipped() {
        let viewModel = ScannerViewModel()
        applyCurrentScan(
            [
                makeNetwork(bssid: "aa:bb:cc:dd:ee:01", channel: 6, widthMHz: 0),
                makeNetwork(bssid: "aa:bb:cc:dd:ee:02", channel: 999),
                makeNetwork(bssid: "aa:bb:cc:dd:ee:03", band: .band5GHz, channel: 36),
                makeNetwork(bssid: "aa:bb:cc:dd:ee:04", channel: 11),
            ], to: viewModel)

        let envelopes = viewModel.heatmapModel(for: .band24GHz).envelopes

        #expect(envelopes.count == 1)
        #expect(envelopes[0].leftX == 9)
        #expect(envelopes[0].rightX == 13)
    }

    @Test func rejectsRSSIOutsideAcceptedRangeBeforeEnvelopeCreation() {
        let belowRange = makeNetwork(bssid: "aa:bb:cc:dd:ee:05", rssi: -101)
        let aboveRange = makeNetwork(bssid: "aa:bb:cc:dd:ee:06", rssi: 1)

        #expect(SpectrumHeatmapActivity.envelope(for: belowRange, band: .band24GHz) == nil)
        #expect(SpectrumHeatmapActivity.envelope(for: aboveRange, band: .band24GHz) == nil)
    }

    @Test func rejectsNonFiniteRSSIBeforeEnvelopeCreation() {
        let network = makeNetwork(bssid: "aa:bb:cc:dd:ee:07")

        #expect(SpectrumHeatmapActivity.envelope(for: network, rssi: Double.nan, band: .band24GHz) == nil)
        #expect(SpectrumHeatmapActivity.envelope(for: network, rssi: Double.infinity, band: .band24GHz) == nil)
        #expect(SpectrumHeatmapActivity.envelope(for: network, rssi: -Double.infinity, band: .band24GHz) == nil)
    }

    @Test func acceptsRSSIBoundariesForEnvelopeCreation() {
        let lowerBoundary = makeNetwork(bssid: "aa:bb:cc:dd:ee:08", rssi: -100)
        let upperBoundary = makeNetwork(bssid: "aa:bb:cc:dd:ee:09", rssi: 0)
        let strong = makeNetwork(bssid: "aa:bb:cc:dd:ee:10", rssi: -21)

        #expect(SpectrumHeatmapActivity.envelope(for: lowerBoundary, band: .band24GHz) != nil)
        #expect(SpectrumHeatmapActivity.envelope(for: upperBoundary, band: .band24GHz) != nil)
        let peak = SpectrumHeatmapActivity.envelope(for: strong, band: .band24GHz)?.peakRSSI
        #expect(peak == -21)
        #expect(SpectrumHeatmapLayout.rssiRange(for: peak.map { [$0] } ?? []).upperBound == -20)
    }

    @Test func aggregateModelHasNoFocusAndEnvelopeGeometryIsAnonymous() {
        let modelFields = Set(
            Mirror(
                reflecting: SpectrumHeatmapModel(
                    band: .band24GHz,
                    channels: [1],
                    envelopes: []
                )
            ).children.compactMap(\.label))
        let envelopeFields = Set(
            Mirror(
                reflecting: SpectrumHeatmapEnvelope(
                    leftX: 4,
                    rightX: 8,
                    peakRSSI: -50,
                    baselineRSSI: -100
                )
            ).children.compactMap(\.label))

        #expect(modelFields == ["band", "channels", "otherEnvelopes", "focus"])
        #expect(envelopeFields == ["leftX", "rightX", "peakRSSI", "baselineRSSI", "controlX"])
    }
}

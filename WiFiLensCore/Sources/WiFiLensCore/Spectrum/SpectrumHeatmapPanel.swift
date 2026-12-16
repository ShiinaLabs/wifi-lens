import CoreGraphics
import SwiftUI

/// Current-scan thermal field for one band. X and Y use the same channel and RSSI
/// coordinate spaces as the normal Spectrum chart.
struct SpectrumHeatmapPanel: View {
    let viewModel: ScannerViewModel
    let band: ChannelBand
    let selectedNetworkID: String?
    @State private var renderCoordinator: SpectrumHeatmapRenderCoordinator

    static let timeAxisLabels: [String] = []

    private static let plotTopInset: CGFloat = 12
    private static let plotBottomInset: CGFloat = 28

    init(viewModel: ScannerViewModel, band: ChannelBand, selectedNetworkID: String? = nil) {
        self.viewModel = viewModel
        self.band = band
        self.selectedNetworkID = selectedNetworkID
        _renderCoordinator = State(initialValue: SpectrumHeatmapRenderCoordinator())
    }

    var model: SpectrumHeatmapModel {
        viewModel.heatmapModel(for: band, selectedID: selectedNetworkID)
    }

    var body: some View {
        let model = model
        let rssiRange = SpectrumHeatmapLayout.rssiRange(for: model.envelopes.map(\.peakRSSI))
        Group {
            if Self.shouldShowEmptyState(for: model) {
                emptyState
            } else {
                heatmapCanvas(model, rssiRange: rssiRange)
            }
        }
        .padding(.bottom, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Self.accessibilityLabel(for: band, rssiRange: rssiRange, focused: model.focus != nil))
    }

    static func shouldShowEmptyState(for model: SpectrumHeatmapModel) -> Bool {
        model.envelopes.isEmpty
    }

    static func accessibilityLabel(
        for band: ChannelBand, rssiRange: ClosedRange<Double>, focused: Bool = false
    ) -> String {
        let format =
            focused
            ? String(
                localized: "spectrum.accessibility.focused_heatmap_label",
                comment: "Selected Wi-Fi signal and other scanned networks in the same band"
            )
            : String(
                localized: "spectrum.accessibility.aggregate_heatmap_label",
                comment: "Current-scan Wi-Fi signal strength heatmap, band and RSSI range"
            )
        return String(format: format, band.displayName, Int(rssiRange.lowerBound), Int(rssiRange.upperBound))
    }

    /// A replay of the same observation uses the same grain. Changing a UI
    /// selection or repainting the chart cannot advance this phase.
    static func grainPhase(for timestamp: Date) -> UInt64? {
        guard timestamp != .distantPast else { return nil }
        return timestamp.timeIntervalSinceReferenceDate.bitPattern
    }

    static func rssiReferenceValues(for range: ClosedRange<Double>) -> [Double] {
        Array(stride(from: range.lowerBound, through: range.upperBound, by: 10))
    }

    static func rssiAxisLabels(for range: ClosedRange<Double>) -> [String] {
        rssiReferenceValues(for: range).enumerated().map { index, value in
            index == rssiReferenceValues(for: range).count - 1 ? "\(Int(value)) dBm" : "\(Int(value))"
        }
    }

    private var emptyState: some View {
        VStack {
            Spacer()
            Text(
                String(
                    localized: "spectrum.heatmap.empty",
                    comment: "Placeholder when the current scan has no heatmap envelopes")
            )
            .foregroundColor(.secondary)
            .font(.caption)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    var heatmapToolbarContent: some View {
        let focused = model.focus != nil
        return HStack(spacing: 6) {
            Text(
                String(
                    localized: "spectrum.heatmap.legend.low", comment: "Low end of the modeled signal strength scale"))
            SpectrumLegendBar(focused: focused).frame(width: 90, height: 8)
            Text(String(localized: "spectrum.heatmap.legend.high", comment: "High end of the heatmap intensity legend"))
            if focused {
                RoundedRectangle(cornerRadius: 2).fill(SpectrumHeatmapColor.backgroundSwatch)
                    .frame(width: 9, height: 8)
                    .padding(.leading, 4)
                    .accessibilityHidden(true)
                Text(
                    String(
                        localized: "spectrum.heatmap.legend.other_networks",
                        comment: "Dark blue identifies other observed Wi-Fi networks, not RF noise")
                )
                .lineLimit(1)
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private func heatmapCanvas(_ model: SpectrumHeatmapModel, rssiRange: ClosedRange<Double>) -> some View {
        GeometryReader { proxy in
            let domain =
                SpectrumHeatmapLayout.channelDomain(channels: model.channels, band: band)
                ?? SpectrumHeatmapChannelDomain(
                    minChannelCoordinate: band == .band24GHz ? -1 : 1,
                    maxChannelCoordinate: Double(band.maxChannel)
                )
            let plotRect = Self.plotRect(in: proxy.size)
            let key = SpectrumHeatmapRenderKey(
                model: model, domain: domain, rssiRange: rssiRange, resolution: Self.rasterResolution(for: band),
                grainPhase: Self.grainPhase(for: viewModel.lastObservationTimestamp))

            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.black)
                if let result = renderCoordinator.result, result.key.canDisplayWhileRendering(key) {
                    rasterLayer(result.image, in: plotRect, focused: model.focus != nil)
                }
                axisLayer(model: model, rssiRange: rssiRange, plotRect: plotRect)
            }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .task(id: key) {
                renderCoordinator.request(key)
            }
            .onDisappear {
                renderCoordinator.cancel()
            }
        }
    }

    private func rasterLayer(_ image: CGImage, in plotRect: CGRect, focused: Bool) -> some View {
        Canvas { context, _ in
            // Focused color cells already fit their exact channel segments.
            // RGB interpolation can otherwise pull warmth into a blue neighbor.
            context.draw(
                Image(decorative: image, scale: 1, orientation: .up)
                    .interpolation(focused ? .none : .medium),
                in: plotRect
            )
        }
    }

    private func axisLayer(
        model: SpectrumHeatmapModel,
        rssiRange: ClosedRange<Double>,
        plotRect: CGRect
    ) -> some View {
        Canvas { context, size in
            let labelColor = Color.white.opacity(0.58)
            let rssiValues = Self.rssiReferenceValues(for: rssiRange)
            let labels = Self.rssiAxisLabels(for: rssiRange)
            for (index, rssi) in rssiValues.enumerated() {
                guard
                    let y = SpectrumHeatmapLayout.yPosition(
                        forRSSI: rssi,
                        in: plotRect,
                        rssiRange: rssiRange
                    )
                else { continue }
                let topmost = index == labels.count - 1
                let label = Text(labels[index])
                    .font(topmost ? .system(size: 8) : .caption2)
                    .foregroundColor(labelColor)
                let resolved = context.resolve(label)
                let labelX = Self.rssiLabelTrailingX(
                    plotMinX: plotRect.minX, topmostLabelWidth: topmost ? resolved.measure(in: size).width : nil)
                context.draw(resolved, at: CGPoint(x: labelX, y: y), anchor: .trailing)
            }

            let ticks = SpectrumHeatmapLayout.channelTicks(
                channels: model.channels,
                band: band,
                in: plotRect
            )
            for tick in ticks {
                let label = Text("\(tick.channel)")
                    .font(.caption2)
                    .foregroundColor(labelColor)
                context.draw(
                    context.resolve(label),
                    at: CGPoint(x: tick.x, y: plotRect.maxY + 8),
                    anchor: .top
                )
            }
        }
    }

    static func rssiLabelTrailingX(plotMinX: CGFloat, topmostLabelWidth: CGFloat?) -> CGFloat {
        let aligned = plotMinX - 4
        guard let topmostLabelWidth else { return aligned }
        return max(aligned, topmostLabelWidth + 4)
    }

    static func plotRect(in size: CGSize) -> CGRect {
        let spectrumPlot = BandChartLayout.chartStyle.chartRect(size: size)
        return CGRect(
            x: spectrumPlot.minX,
            y: plotTopInset,
            width: spectrumPlot.width,
            height: max(1, size.height - plotTopInset - plotBottomInset)
        )
    }

    static func rasterResolution(for band: ChannelBand) -> SpectrumHeatmapResolution {
        band == .band24GHz ? .standard : .wideBand
    }
}

/// Compact toolbar legend matching the thermal colormap.
struct SpectrumLegendBar: View {
    var focused = false

    var body: some View {
        Canvas { context, size in
            let strips = 64
            for index in 0..<strips {
                let intensity = Double(index) / Double(strips - 1)
                let rect = CGRect(
                    x: size.width * CGFloat(index) / CGFloat(strips),
                    y: 0,
                    width: size.width / CGFloat(strips) + 0.5,
                    height: size.height
                )
                context.fill(
                    Path(rect),
                    with: .color(SpectrumHeatmapColor.color(forIntensity: intensity, focused: focused))
                )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .accessibilityLabel(
            String(localized: "spectrum.heatmap.legend.gradient", comment: "Scale for modeled Wi-Fi signal strength"))
    }
}

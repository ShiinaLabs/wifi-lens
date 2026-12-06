import AppKit
import SwiftUI

struct SpectrumBandPanel: View {
    @AppStorage("appearance") private var appearance: String = "system"
    let viewModel: ScannerViewModel
    let panelID: SpectrumPanelID
    let band: ChannelBand
    @Binding var selectedNetworkID: String?

    private var usesChristmasTheme: Bool {
        appearance == WiFiLensAppearanceTheme.christmas.rawValue
    }

    var bandVM: BandChartViewModel {
        viewModel.bandViewModel(for: panelID, band: band)
    }

    var filterQueryBinding: Binding<String> {
        Binding(
            get: { viewModel.filterQuery(for: panelID) },
            set: { viewModel.setFilterQuery($0, for: panelID) }
        )
    }

    var totalCount: Int {
        bandVM.networkCount
    }

    var displayedCount: Int {
        bandVM.visibleSeriesData().count
    }

    var hiddenCount: Int {
        totalCount - displayedCount
    }

    var body: some View {
        chart
    }

    var toolbarContent: some View {
        let filterPlaceholder = String(
            localized: "spectrum.panel.filter_placeholder", comment: "Filter input placeholder")

        return HStack(spacing: 8) {
            Group {
                if usesChristmasTheme {
                    ChristmasThemeFilterField(
                        text: filterQueryBinding,
                        placeholder: filterPlaceholder
                    )
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .wiFiLensThemeSurface(.control, in: RoundedRectangle(cornerRadius: 6), fallback: Color.clear)
                    .overlay {
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(ChristmasThemePalette.border)
                    }
                    .accessibilityLabel(filterPlaceholder)
                } else {
                    TextField(filterPlaceholder, text: filterQueryBinding)
                    .textFieldStyle(.roundedBorder)
                }
            }
            .frame(maxWidth: 300)

            if hiddenCount > 0 {
                Text("\(displayedCount)/\(totalCount)")
                    .font(.body)
                    .foregroundColor(.secondary)
            }

            if !filterQueryBinding.wrappedValue.isEmpty {
                Button {
                    filterQueryBinding.wrappedValue = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "spectrum.filter.clear", comment: "Clear filter button"))
                .help(String(localized: "spectrum.filter.clear", comment: "Clear filter button"))
            }

            Spacer()
        }
    }

    private var chart: some View {
        WiFiBandChart(
            model: bandVM.renderModel,
            selectedNetworkID: $selectedNetworkID,
            onResetZoom: { bandVM.resetZoom() },
            onToggleExpand: { bandVM.toggleExpand() },
            onApplyZoom: { lo, hi in bandVM.applyZoom(lo: lo, hi: hi) }
        )
        .background {
            GeometryReader { geometry in
                Color.clear
                    .onAppear {
                        bandVM.chartSize = geometry.size
                    }
                    .onChange(of: geometry.size) { _, newSize in
                        bandVM.chartSize = newSize
                    }
            }
        }
    }
}

@MainActor
private struct ChristmasThemeFilterField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = true
        field.wantsLayer = true
        field.layer?.cornerRadius = 6
        field.layer?.masksToBounds = true
        field.focusRingType = .default
        field.delegate = context.coordinator
        field.setAccessibilityLabel(placeholder)
        updateColors(field)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        if field.stringValue != text {
            field.stringValue = text
        }
        field.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: NSColor(ChristmasThemePalette.deepEvergreen.opacity(0.72))]
        )
        field.delegate = context.coordinator
        context.coordinator.text = $text
        updateColors(field)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    private func updateColors(_ field: NSTextField) {
        let background = NSColor(ChristmasThemePalette.surface(.control))
        field.backgroundColor = background
        field.textColor = NSColor(ChristmasThemePalette.deepEvergreen)
        field.layer?.backgroundColor = background.cgColor
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            text.wrappedValue = field.stringValue
        }
    }
}

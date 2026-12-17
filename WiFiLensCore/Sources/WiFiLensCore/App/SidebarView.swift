import SwiftUI

enum SidebarSection {
    case overview
    case tools
    case analysis
    case settings

    var localizationKey: String {
        switch self {
        case .overview:
            "sidebar.section.overview"
        case .tools:
            "sidebar.section.tools"
        case .analysis:
            "sidebar.section.analysis"
        case .settings:
            "sidebar.section.settings"
        }
    }

    var title: String {
        String(localized: String.LocalizationValue(localizationKey), comment: "Sidebar section title")
    }

    /// Edition badge shown on the group title. The Analysis group carries one
    /// badge for all of its routes instead of repeating it on every row.
    @MainActor
    func badgeStyle(configuration: WiFiLensEditionConfiguration) -> SidebarBadge.Style? {
        switch self {
        case .analysis:
            configuration.analysisSidebarBadgeStyle
        default:
            nil
        }
    }
}

private struct BluetoothIconShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()

        // Main vertical spine: M128 36V220
        path.move(to: CGPoint(x: w * 0.5, y: h * 36.0 / 256.0))
        path.addLine(to: CGPoint(x: w * 0.5, y: h * 220.0 / 256.0))

        // Upper right diamond: M128 128L190 74L128 36
        path.move(to: CGPoint(x: w * 0.5, y: h * 128.0 / 256.0))
        path.addLine(to: CGPoint(x: w * 190.0 / 256.0, y: h * 74.0 / 256.0))
        path.addLine(to: CGPoint(x: w * 0.5, y: h * 36.0 / 256.0))

        // Lower right diamond: M128 128L190 182L128 220
        path.move(to: CGPoint(x: w * 0.5, y: h * 128.0 / 256.0))
        path.addLine(to: CGPoint(x: w * 190.0 / 256.0, y: h * 182.0 / 256.0))
        path.addLine(to: CGPoint(x: w * 0.5, y: h * 220.0 / 256.0))

        // Left crossing arms: M66 74L128 128L66 182
        path.move(to: CGPoint(x: w * 66.0 / 256.0, y: h * 74.0 / 256.0))
        path.addLine(to: CGPoint(x: w * 0.5, y: h * 128.0 / 256.0))
        path.addLine(to: CGPoint(x: w * 66.0 / 256.0, y: h * 182.0 / 256.0))

        return path
    }
}

public struct SidebarView: View {
    @Environment(\.wiFiLensAccentColor) private var iconTint
    @Environment(\.wiFiLensAppearanceTheme) private var appearanceTheme
    @Binding var selectedPage: SidebarPage
    var isWiFiAvailable: Bool
    var configuration: WiFiLensEditionConfiguration
    var isUITestMode: Bool

    public init(
        selectedPage: Binding<SidebarPage>,
        isWiFiAvailable: Bool,
        configuration: WiFiLensEditionConfiguration,
        isUITestMode: Bool
    ) {
        _selectedPage = selectedPage
        self.isWiFiAvailable = isWiFiAvailable
        self.configuration = configuration
        self.isUITestMode = isUITestMode
    }

    public var body: some View {
        List(selection: $selectedPage) {
            Section {
                Label {
                    Text(SidebarPage.overview.label)
                } icon: {
                    Image(systemName: SidebarPage.overview.icon)
                        .foregroundStyle(iconTint)
                }
                    .tag(SidebarPage.overview)
                    .accessibilityIdentifier("sidebar-overview")
            }
            Section {
                sidebarGroupTitle(.tools)
                ForEach(
                    [
                        SidebarPage.spectrum, .channels, .interfaces, .networkDiagnostics, .lanDeviceDiscovery,
                        .targetedDiagnostics, .wifiCallingTest, .roaming, .bleScanner, .apRadar,
                    ], id: \.self
                ) { page in
                    if page == .bleScanner {
                        Label(
                            title: { Text(page.label) },
                            icon: {
                                BluetoothIconShape()
                                    .stroke(iconTint, style: .init(lineWidth: 1.1, lineCap: .round, lineJoin: .round))
                                    .frame(width: 16, height: 16)
                                    .accessibilityHidden(true)
                            }
                        )
                        .tag(page)
                        .disabled(!isUITestMode && page.requiresWiFi && !isWiFiAvailable)
                        .opacity(!isUITestMode && page.requiresWiFi && !isWiFiAvailable ? 0.4 : 1.0)
                        .accessibilityHint(
                            !isUITestMode && page.requiresWiFi && !isWiFiAvailable
                                ? String(
                                    localized: "sidebar.hint.requires_wifi",
                                    comment: "Accessibility hint when sidebar item is disabled due to no Wi‑Fi")
                                : ""
                        )
                        .accessibilityIdentifier("sidebar-bleScanner")
                    } else {
                        sidebarRow(for: page)
                            .tag(page)
                            .disabled(!isUITestMode && page.requiresWiFi && !isWiFiAvailable)
                            .opacity(!isUITestMode && page.requiresWiFi && !isWiFiAvailable ? 0.4 : 1.0)
                            .accessibilityHint(
                                !isUITestMode && page.requiresWiFi && !isWiFiAvailable
                                    ? String(
                                        localized: "sidebar.hint.requires_wifi",
                                        comment: "Accessibility hint when sidebar item is disabled due to no Wi‑Fi")
                                    : ""
                            )
                            .accessibilityIdentifier("sidebar-\(page.rawValue)")
                    }
                }
            }
            Section {
                sidebarGroupTitle(.analysis)
                ForEach(configuration.analysisSidebarPages, id: \.self) { page in
                    sidebarRow(for: page)
                        .tag(page)
                        .accessibilityIdentifier("sidebar-\(page.rawValue)")
                }
            }
            Section {
                sidebarGroupTitle(.settings)
                Label {
                    Text(SidebarPage.settings.label)
                } icon: {
                    Image(systemName: SidebarPage.settings.icon)
                        .foregroundStyle(iconTint)
                }
                    .tag(SidebarPage.settings)
                    .accessibilityIdentifier("sidebar-settings")
            }
        }
        .overlay(alignment: .bottomLeading) {
            GeometryReader { geometry in
                if appearanceTheme == .christmas, geometry.size.height >= 760, geometry.size.width >= 160 {
                    Image("ChristmasSidebarSprig")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 156, height: 52)
                        .offset(x: -40)
                        .padding(.bottom, 26)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
            }
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .id(selectedPage)
        .background(.ultraThinMaterial)
        .listStyle(.sidebar)
        .safeAreaPadding(.top, 12)
        .frame(minWidth: 160, idealWidth: 180)
    }

    @ViewBuilder
    private func sidebarRow(for page: SidebarPage) -> some View {
        sidebarLabel(for: page)
    }

    @ViewBuilder
    private func sidebarLabel(for page: SidebarPage) -> some View {
        if let badgeStyle = configuration.sidebarBadgeStyle(for: page) {
            ViewThatFits(in: .horizontal) {
                SidebarBadgeRowContent(
                    title: page.label,
                    icon: page.icon,
                    style: badgeStyle,
                    presentation: .full
                )
                SidebarBadgeRowContent(
                    title: page.label,
                    icon: page.icon,
                    style: badgeStyle,
                    presentation: .compact
                )
            }
        } else {
            Label {
                Text(page.label)
            } icon: {
                Image(systemName: page.icon)
                    .foregroundStyle(iconTint)
            }
        }
    }

    private func sidebarGroupTitle(_ section: SidebarSection) -> some View {
        HStack(spacing: 6) {
            Text(section.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(nil)

            Spacer(minLength: 4)

            if let badgeStyle = section.badgeStyle(configuration: configuration) {
                SidebarBadge(style: badgeStyle)
            }
        }
        .padding(.top, 6)
        .padding(.bottom, 2)
    }
}

struct SidebarBadgeRowContent: View {
    @Environment(\.wiFiLensAccentColor) private var iconTint
    static let minimumGap: CGFloat = 8

    let title: String
    let icon: String
    let style: SidebarBadge.Style
    let presentation: SidebarBadge.Presentation

    public init(title: String, icon: String, style: SidebarBadge.Style, presentation: SidebarBadge.Presentation) {
        self.title = title
        self.icon = icon
        self.style = style
        self.presentation = presentation
    }

    public var body: some View {
        HStack(spacing: 0) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: icon)
                    .foregroundStyle(iconTint)
            }
                .lineLimit(1)
                .fixedSize(horizontal: presentation == .full, vertical: false)
                .layoutPriority(1)
            Spacer(minLength: Self.minimumGap)
            SidebarBadge(style: style, presentation: presentation)
        }
    }
}

import Foundation
import SwiftUI

public enum ChristmasThemePalette {
    public static let evergreen = Color(red: 0.08, green: 0.25, blue: 0.18)
    public static let accent = evergreen
    public static let deepEvergreen = Color(red: 0.03, green: 0.13, blue: 0.095)
    public static let cranberry = Color(red: 0.58, green: 0.13, blue: 0.17)
    public static let gold = Color(red: 0.82, green: 0.63, blue: 0.31)
    public static let snow = Color(red: 0.965, green: 0.961, blue: 0.934)
    public static let frost = Color(red: 0.86, green: 0.91, blue: 0.86)
    public static let card = Color(red: 0.998, green: 0.992, blue: 0.976)
    public static let inset = Color(red: 0.914, green: 0.928, blue: 0.89)
    public static let control = Color(red: 0.939, green: 0.949, blue: 0.918)
    public static let toolbar = Color(red: 0.974, green: 0.97, blue: 0.937)
    public static let tableRow = Color(red: 0.993, green: 0.988, blue: 0.961)
    public static let alternateTableRow = Color(red: 0.956, green: 0.96, blue: 0.93)
    public static let border = Color(red: 0.78, green: 0.82, blue: 0.76)

    static let appearance = WiFiLensSeasonalPalette(
        requiredBaseAppearance: .light,
        accent: accent,
        foreground: deepEvergreen,
        emphasis: cranberry,
        border: border,
        canvas: snow,
        card: card,
        inset: inset,
        control: control,
        toolbar: toolbar,
        tableRow: tableRow,
        alternateTableRow: alternateTableRow
    )

    public static func surface(_ role: WiFiLensThemeSurfaceRole) -> Color {
        appearance.surface(role)
    }
}

/// The only shipped theme and occurrence. Future activities add their own
/// descriptors/artwork here in the catalog; generic UI and preference code do
/// not branch on these IDs.
enum Christmas2026Appearance {
    static let theme = SeasonalThemeDescriptor(
        id: "christmas",
        pickerLabelKey: "settings.appearance.theme_christmas",
        icon: "gift.fill",
        palette: ChristmasThemePalette.appearance,
        legacyAppearanceValue: "christmas",
        overviewDecoration: { size in AnyView(ChristmasOverviewArtwork(size: size)) },
        sidebarDecoration: { size in AnyView(ChristmasSidebarArtwork(size: size)) },
        invitationBanner: { AnyView(ChristmasInvitationBanner()) }
    )

    static let occurrence = SeasonalOccurrence(
        id: "christmas-2026",
        themeID: theme.id,
        window: SeasonalInvitationWindow(
            start: DateComponents(year: 2026, month: 12, day: 25),
            end: DateComponents(year: 2027, month: 1, day: 1)
        ),
        priority: 0,
        invitation: SeasonalInvitationCopy(
            titleKey: "seasonal.christmas.invitation.title",
            messageKey: "seasonal.christmas.invitation.message",
            keepKey: "seasonal.christmas.invitation.keep",
            activateKey: "seasonal.christmas.invitation.switch"
        ),
        legacyHandledStorageKey: "christmasThemeInvitationHandled"
    )
}

private struct ChristmasOverviewArtwork: View {
    let size: CGSize

    var body: some View {
        let cardWidth: CGFloat = 640
        let leftGutter = max(0, (size.width - cardWidth) / 2 - 24)
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: [
                    ChristmasThemePalette.evergreen.opacity(0.14),
                    ChristmasThemePalette.evergreen.opacity(0.065),
                    .clear,
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 380)
            .frame(maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea()

            RadialGradient(
                colors: [
                    ChristmasThemePalette.frost.opacity(0.34),
                    ChristmasThemePalette.frost.opacity(0.14),
                    .clear,
                ],
                center: .bottomLeading,
                startRadius: 12,
                endRadius: 500
            )
            .ignoresSafeArea()

            if leftGutter > 96 {
                Image("ChristmasOverviewSnowflakes")
                    .resizable()
                    .scaledToFit()
                    .frame(width: leftGutter, height: size.height * 0.76, alignment: .topLeading)
                    .opacity(0.52)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct ChristmasSidebarArtwork: View {
    let size: CGSize

    var body: some View {
        if size.height >= 760, size.width >= 160 {
            Image("ChristmasSidebarSprig")
                .resizable()
                .scaledToFit()
                .frame(width: 156, height: 52)
                .offset(x: -40)
                .padding(.bottom, 26)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
    }
}

private struct ChristmasInvitationBanner: View {
    var body: some View {
        ZStack {
            Rectangle()
                .fill(ChristmasThemePalette.deepEvergreen)
                .frame(width: 440, height: 160)
                .overlay {
                    LinearGradient(
                        colors: [.clear, ChristmasThemePalette.deepEvergreen.opacity(0.18)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }

            Image("ChristmasInvitationWreath")
                .resizable()
                .scaledToFill()
                .frame(width: 444, height: 164, alignment: .center)
                .clipped()
                .offset(y: 2)
                .compositingGroup()

            Image(systemName: "wifi")
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(ChristmasThemePalette.gold)
                .shadow(color: .black.opacity(0.32), radius: 5, x: 0, y: 2)
        }
        .frame(width: 440, height: 160)
    }
}

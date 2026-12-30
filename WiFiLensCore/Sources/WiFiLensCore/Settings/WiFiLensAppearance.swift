import Foundation
import SwiftUI

public enum WiFiLensThemeSurfaceRole {
    case canvas
    case card
    case inset
    case control
    case toolbar
    case tableRow
    case alternateTableRow
}

/// The non-seasonal appearance choices. A seasonal presentation can specify a
/// different effective scheme without making that scheme the user's preference.
public enum WiFiLensBaseAppearance: String, CaseIterable, Codable, Hashable, Sendable {
    case system
    case light
    case dark
}

/// Semantic tokens shared by controls, tables, and other themed surfaces.
/// A nil palette keeps each view's original native/system rendering.
public struct WiFiLensSeasonalPalette: Sendable {
    /// Nil styles the current base without overriding the user preference.
    public let requiredBaseAppearance: WiFiLensBaseAppearance?
    public let accent: Color
    public let foreground: Color
    public let emphasis: Color
    public let border: Color
    public let canvas: Color
    public let card: Color
    public let inset: Color
    public let control: Color
    public let toolbar: Color
    public let tableRow: Color
    public let alternateTableRow: Color

    public func surface(_ role: WiFiLensThemeSurfaceRole) -> Color {
        switch role {
        case .canvas: canvas
        case .card: card
        case .inset: inset
        case .control: control
        case .toolbar: toolbar
        case .tableRow: tableRow
        case .alternateTableRow: alternateTableRow
        }
    }
}

/// Resolved presentation, not a persisted picker value. Its base preference and
/// optional seasonal descriptor are independent; all shared views use this
/// same presentation snapshot regardless of the edition.
public struct WiFiLensAppearanceTheme: Equatable, Sendable {
    public let basePreference: WiFiLensBaseAppearance
    public let seasonalTheme: SeasonalThemeDescriptor?

    public static let system = WiFiLensAppearanceTheme(basePreference: .system, seasonalTheme: nil)

    public var seasonalPalette: WiFiLensSeasonalPalette? { seasonalTheme?.palette }

    public var effectiveBaseAppearance: WiFiLensBaseAppearance {
        seasonalPalette?.requiredBaseAppearance ?? basePreference
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.basePreference == rhs.basePreference && lhs.seasonalTheme?.id == rhs.seasonalTheme?.id
    }
}

private struct WiFiLensAppearanceThemeKey: EnvironmentKey {
    static let defaultValue = WiFiLensAppearanceTheme.system
}

private struct WiFiLensAccentColorKey: EnvironmentKey {
    static let defaultValue = Color.accentColor
}

extension EnvironmentValues {
    public var wiFiLensAppearanceTheme: WiFiLensAppearanceTheme {
        get { self[WiFiLensAppearanceThemeKey.self] }
        set { self[WiFiLensAppearanceThemeKey.self] = newValue }
    }

    public var wiFiLensAccentColor: Color {
        get { self[WiFiLensAccentColorKey.self] }
        set { self[WiFiLensAccentColorKey.self] = newValue }
    }
}

private struct WiFiLensThemeSurfaceModifier<Surface: Shape, Fallback: ShapeStyle>: ViewModifier {
    @Environment(\.wiFiLensAppearanceTheme) private var appearanceTheme
    let role: WiFiLensThemeSurfaceRole
    let shape: Surface
    let fallback: Fallback

    @ViewBuilder
    func body(content: Content) -> some View {
        if let palette = appearanceTheme.seasonalPalette {
            content.background(palette.surface(role), in: shape)
        } else {
            content.background(fallback, in: shape)
        }
    }
}

extension View {
    public func wiFiLensThemeSurface<Surface: Shape, Fallback: ShapeStyle>(
        _ role: WiFiLensThemeSurfaceRole,
        in shape: Surface,
        fallback: Fallback
    ) -> some View {
        modifier(WiFiLensThemeSurfaceModifier(role: role, shape: shape, fallback: fallback))
    }
}

/// Non-interactive, accessibility-hidden boundary for **static** decoration
/// layers. It supplies no animation, scheduling or layout policy.
extension View {
    func wiFiLensStaticDecoration() -> some View {
        allowsHitTesting(false)
            .accessibilityHidden(true)
            .transaction {
                $0.animation = nil
                $0.disablesAnimations = true
            }
    }
}

/// A local civil-date window with an inclusive start and exclusive end.
/// The calendar and time zone are deterministic and independent of system locale.
public struct SeasonalInvitationWindow: Sendable {
    public let start: DateComponents
    public let end: DateComponents

    public init(start: DateComponents, end: DateComponents) {
        self.start = start
        self.end = end
    }

    func bounds(timeZone: TimeZone) -> Range<Date>? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let lowerBound = Self.boundary(start, calendar: calendar),
            let upperBound = Self.boundary(end, calendar: calendar),
            lowerBound < upperBound
        else { return nil }
        return lowerBound..<upperBound
    }

    public func contains(_ date: Date, timeZone: TimeZone) -> Bool {
        bounds(timeZone: timeZone)?.contains(date) ?? false
    }

    private static func boundary(_ day: DateComponents, calendar: Calendar) -> Date? {
        guard let year = day.year, let month = day.month, let dayOfMonth = day.day,
            let date = calendar.date(from: DateComponents(year: year, month: month, day: dayOfMonth))
        else { return nil }
        let resolvedDay = calendar.dateComponents([.year, .month, .day], from: date)
        guard resolvedDay.year == year, resolvedDay.month == month, resolvedDay.day == dayOfMonth else {
            return nil
        }
        return date
    }
}

enum SeasonalInvitationDecision: Equatable {
    case skip
    case present
    case consume
}

/// Reusable presentation gate. Callers own event identity and persistence.
enum SeasonalInvitationPolicy {
    static func decision(
        isForegroundActivation: Bool,
        wasHandled: Bool,
        isWithinWindow: Bool,
        isSelected: Bool
    ) -> SeasonalInvitationDecision {
        guard isForegroundActivation, !wasHandled, isWithinWindow else { return .skip }
        return isSelected ? .consume : .present
    }
}

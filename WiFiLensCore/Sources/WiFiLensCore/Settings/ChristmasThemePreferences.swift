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

    public static func surface(_ role: WiFiLensThemeSurfaceRole) -> Color {
        switch role {
        case .canvas: snow
        case .card: card
        case .inset: inset
        case .control: control
        case .toolbar: toolbar
        case .tableRow: tableRow
        case .alternateTableRow: alternateTableRow
        }
    }
}

public enum WiFiLensThemeSurfaceRole {
    case canvas
    case card
    case inset
    case control
    case toolbar
    case tableRow
    case alternateTableRow
}

public enum WiFiLensAppearanceTheme: String, CaseIterable, Equatable, Sendable {
    case system
    case light
    case dark
    case christmas
}

private struct WiFiLensAppearanceThemeKey: EnvironmentKey {
    static let defaultValue = WiFiLensAppearanceTheme.system
}

private struct WiFiLensAccentColorKey: EnvironmentKey {
    static let defaultValue = Color.accentColor
}

public extension EnvironmentValues {
    var wiFiLensAppearanceTheme: WiFiLensAppearanceTheme {
        get { self[WiFiLensAppearanceThemeKey.self] }
        set { self[WiFiLensAppearanceThemeKey.self] = newValue }
    }

    var wiFiLensAccentColor: Color {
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
        if appearanceTheme == .christmas {
            content.background(ChristmasThemePalette.surface(role), in: shape)
        } else {
            content.background(fallback, in: shape)
        }
    }
}

public extension View {
    func wiFiLensThemeSurface<Surface: Shape, Fallback: ShapeStyle>(
        _ role: WiFiLensThemeSurfaceRole,
        in shape: Surface,
        fallback: Fallback
    ) -> some View {
        modifier(WiFiLensThemeSurfaceModifier(role: role, shape: shape, fallback: fallback))
    }
}

public enum ChristmasThemeInvitationActivation: Equatable, Sendable {
    case userInitiatedForeground
    case backgroundAgent
}

public enum ChristmasThemeInvitationChoice: Equatable, Sendable {
    case switchToChristmas
    case keepCurrentTheme
}

@MainActor
public final class ChristmasThemePreferences {
    public static let appearanceStorageKey = "appearance"
    public static let invitationHandledStorageKey = "christmasThemeInvitationHandled"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var selectedTheme: WiFiLensAppearanceTheme {
        get {
            WiFiLensAppearanceTheme(rawValue: defaults.string(forKey: Self.appearanceStorageKey) ?? "") ?? .system
        }
        set {
            defaults.set(newValue.rawValue, forKey: Self.appearanceStorageKey)
        }
    }

    public private(set) var invitationHandled: Bool {
        get { defaults.bool(forKey: Self.invitationHandledStorageKey) }
        set { defaults.set(newValue, forKey: Self.invitationHandledStorageKey) }
    }

    nonisolated static func isChristmasThemeSelectable(
        invitationHandled: Bool,
        selectedTheme: WiFiLensAppearanceTheme
    ) -> Bool {
        invitationHandled || selectedTheme == .christmas
    }

    public func shouldPresentInvitation(
        at date: Date,
        activation: ChristmasThemeInvitationActivation,
        timeZone: TimeZone = .current
    ) -> Bool {
        guard activation == .userInitiatedForeground,
            !invitationHandled,
            Self.isWithinInvitationWindow(date, timeZone: timeZone)
        else {
            return false
        }

        guard selectedTheme != .christmas else {
            invitationHandled = true
            return false
        }

        return true
    }

    public func resolveInvitation(_ choice: ChristmasThemeInvitationChoice) {
        if choice == .switchToChristmas {
            selectedTheme = .christmas
        }
        invitationHandled = true
    }

    public func dismissInvitation() {
        resolveInvitation(.keepCurrentTheme)
    }

    nonisolated public static func isWithinInvitationWindow(_ date: Date, timeZone: TimeZone = .current) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 25)),
            let end = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1))
        else {
            return false
        }
        return date >= start && date < end
    }
}

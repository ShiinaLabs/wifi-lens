import Foundation
import SwiftUI

public enum ChristmasThemePalette {
    public static let evergreen = Color(red: 0.08, green: 0.25, blue: 0.18)
    public static let deepEvergreen = Color(red: 0.03, green: 0.13, blue: 0.095)
    public static let cranberry = Color(red: 0.58, green: 0.13, blue: 0.17)
    public static let gold = Color(red: 0.84, green: 0.60, blue: 0.22)
    public static let snow = Color(red: 0.96, green: 0.95, blue: 0.90)
    public static let frost = Color(red: 0.87, green: 0.92, blue: 0.87)
}

public enum WiFiLensAppearanceTheme: String, CaseIterable, Equatable, Sendable {
    case system
    case light
    case dark
    case christmas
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

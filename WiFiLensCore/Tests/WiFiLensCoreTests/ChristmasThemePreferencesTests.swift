import Foundation
import SwiftUI
import Testing

@testable import WiFiLensCore

struct ChristmasThemePreferencesTests {
    @Test("the invitation window uses local time with an inclusive start and exclusive end")
    func invitationWindowBoundaries() {
        let timeZone = TimeZone(identifier: "America/Los_Angeles")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let beforeStart = calendar.date(
            from: DateComponents(year: 2026, month: 12, day: 24, hour: 23, minute: 59, second: 59))!
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 25))!
        let during = calendar.date(
            from: DateComponents(year: 2026, month: 12, day: 31, hour: 23, minute: 59, second: 59))!
        let end = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        let afterEnd = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 0, minute: 0, second: 1))!

        #expect(!ChristmasThemePreferences.isWithinInvitationWindow(beforeStart, timeZone: timeZone))
        #expect(ChristmasThemePreferences.isWithinInvitationWindow(start, timeZone: timeZone))
        #expect(ChristmasThemePreferences.isWithinInvitationWindow(during, timeZone: timeZone))
        #expect(!ChristmasThemePreferences.isWithinInvitationWindow(end, timeZone: timeZone))
        #expect(!ChristmasThemePreferences.isWithinInvitationWindow(afterEnd, timeZone: timeZone))
    }

    @MainActor
    @Test("only a user-initiated foreground activation can present the invitation")
    func foregroundActivationGate() {
        let (suiteName, defaults) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = ChristmasThemePreferences(defaults: defaults)
        let duringWindow = Date(timeIntervalSince1970: 1_798_700_000)

        #expect(!preferences.shouldPresentInvitation(at: duringWindow, activation: .backgroundAgent, timeZone: .gmt))
        #expect(!preferences.invitationHandled)
        #expect(
            preferences.shouldPresentInvitation(at: duringWindow, activation: .userInitiatedForeground, timeZone: .gmt))
    }

    @MainActor
    @Test("an already selected Christmas theme consumes the invitation opportunity")
    func alreadySelectedThemeSkipsInvitation() {
        let (suiteName, defaults) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = ChristmasThemePreferences(defaults: defaults)
        preferences.selectedTheme = .christmas

        #expect(
            !preferences.shouldPresentInvitation(
                at: Date(timeIntervalSince1970: 1_798_700_000),
                activation: .userInitiatedForeground,
                timeZone: .gmt
            ))
        #expect(preferences.invitationHandled)
    }

    @MainActor
    @Test("switching applies and persists the Christmas theme")
    func acceptingInvitationSwitchesTheme() {
        let (suiteName, defaults) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = ChristmasThemePreferences(defaults: defaults)
        preferences.resolveInvitation(.switchToChristmas)

        #expect(preferences.selectedTheme == .christmas)
        #expect(preferences.invitationHandled)
    }

    @MainActor
    @Test("keeping the current theme handles the invitation without changing the theme")
    func decliningInvitationKeepsTheme() {
        let (suiteName, defaults) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = ChristmasThemePreferences(defaults: defaults)
        preferences.selectedTheme = .dark
        preferences.resolveInvitation(.keepCurrentTheme)

        #expect(preferences.selectedTheme == .dark)
        #expect(preferences.invitationHandled)
        let afterRelaunch = ChristmasThemePreferences(defaults: UserDefaults(suiteName: suiteName)!)
        #expect(afterRelaunch.selectedTheme == .dark)
        #expect(afterRelaunch.invitationHandled)
        #expect(
            !afterRelaunch.shouldPresentInvitation(
                at: Date(timeIntervalSince1970: 1_798_700_000),
                activation: .userInitiatedForeground,
                timeZone: .gmt
            ))
    }

    @MainActor
    @Test("dismissing the invitation has the same persistent outcome as keeping the theme")
    func dismissingInvitationKeepsTheme() {
        let (suiteName, defaults) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = ChristmasThemePreferences(defaults: defaults)
        preferences.selectedTheme = .light
        preferences.dismissInvitation()

        #expect(preferences.selectedTheme == .light)
        #expect(preferences.invitationHandled)
    }

    @MainActor
    @Test("theme and handled state survive relaunch and app upgrade")
    func preferencesPersistAcrossStoreRecreation() {
        let (suiteName, defaults) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let beforeRelaunch = ChristmasThemePreferences(defaults: defaults)
        beforeRelaunch.resolveInvitation(.switchToChristmas)

        let afterUpgrade = ChristmasThemePreferences(defaults: UserDefaults(suiteName: suiteName)!)
        #expect(afterUpgrade.selectedTheme == .christmas)
        #expect(afterUpgrade.invitationHandled)
        #expect(
            !afterUpgrade.shouldPresentInvitation(
                at: Date(timeIntervalSince1970: 1_798_700_000),
                activation: .userInitiatedForeground,
                timeZone: .gmt
            ))
    }

    @Test("the shared appearance choices include the seasonal theme")
    func christmasThemeIsAvailableInSharedAppearanceSettings() {
        #expect(WiFiLensAppearanceTheme.allCases == [.system, .light, .dark, .christmas])
    }

    @Test("the Christmas theme stays hidden until an invitation is handled")
    func christmasThemeSelectionUnlocksAfterInvitation() {
        #expect(!ChristmasThemePreferences.isChristmasThemeSelectable(invitationHandled: false, selectedTheme: .system))
        #expect(ChristmasThemePreferences.isChristmasThemeSelectable(invitationHandled: true, selectedTheme: .light))
        #expect(
            ChristmasThemePreferences.isChristmasThemeSelectable(invitationHandled: false, selectedTheme: .christmas))
    }

    @Test("a base preference never receives a seasonal palette")
    func baseAppearanceIsIndependentOfSeasonalStyling() {
        for appearance in WiFiLensBaseAppearance.allCases {
            let selection = WiFiLensAppearanceTheme(rawValue: appearance.rawValue)!
            #expect(selection.basePreference == appearance)
            #expect(selection.effectiveBaseAppearance == appearance)
            #expect(selection.seasonalPalette == nil)
        }
        let christmas = WiFiLensAppearanceTheme.christmas
        #expect(christmas.basePreference == nil)
        #expect(christmas.effectiveBaseAppearance == .light)
        #expect(christmas.seasonalPalette != nil)
    }

    @Test("Christmas semantic tokens match the shipped palette for every role")
    func semanticPaletteKeepsExistingColors() throws {
        let palette = try #require(WiFiLensAppearanceTheme.christmas.seasonalPalette)
        #expect(palette.accent == ChristmasThemePalette.accent)
        #expect(palette.foreground == ChristmasThemePalette.deepEvergreen)
        #expect(palette.emphasis == ChristmasThemePalette.cranberry)
        #expect(palette.border == ChristmasThemePalette.border)
        #expect(palette.surface(.canvas) == ChristmasThemePalette.snow)
        #expect(palette.surface(.card) == ChristmasThemePalette.card)
        #expect(palette.surface(.inset) == ChristmasThemePalette.inset)
        #expect(palette.surface(.control) == ChristmasThemePalette.control)
        #expect(palette.surface(.toolbar) == ChristmasThemePalette.toolbar)
        #expect(palette.surface(.tableRow) == ChristmasThemePalette.tableRow)
        #expect(palette.surface(.alternateTableRow) == ChristmasThemePalette.alternateTableRow)
    }

    @Test("the same instant respects each invitation's local civil date")
    func invitationWindowUsesSuppliedTimeZone() {
        let formatter = ISO8601DateFormatter()
        let instant = formatter.date(from: "2026-12-24T15:00:00Z")!
        #expect(
            ChristmasThemePreferences.isWithinInvitationWindow(instant, timeZone: TimeZone(identifier: "Asia/Tokyo")!))
        #expect(!ChristmasThemePreferences.isWithinInvitationWindow(instant, timeZone: .gmt))
        #expect(
            !ChristmasThemePreferences.isWithinInvitationWindow(
                instant, timeZone: TimeZone(identifier: "America/Los_Angeles")!))

        let end = formatter.date(from: "2026-12-31T15:00:00Z")!
        #expect(!ChristmasThemePreferences.isWithinInvitationWindow(end, timeZone: TimeZone(identifier: "Asia/Tokyo")!))
        #expect(ChristmasThemePreferences.isWithinInvitationWindow(end, timeZone: .gmt))
    }

    @Test("an inverted or empty calendar window never becomes eligible")
    func invalidWindowsAreNotEligible() {
        let lower = DateComponents(year: 2026, month: 12, day: 25)
        let upper = DateComponents(year: 2027, month: 1, day: 1)
        let date = Date(timeIntervalSince1970: 1_798_700_000)
        #expect(!SeasonalInvitationWindow(start: upper, end: lower).contains(date, timeZone: .gmt))
        #expect(!SeasonalInvitationWindow(start: lower, end: lower).contains(date, timeZone: .gmt))
        let invalidDay = DateComponents(year: 2026, month: 2, day: 30)
        #expect(!SeasonalInvitationWindow(start: invalidDay, end: upper).contains(date, timeZone: .gmt))
    }

    @Test("the shared invitation policy presents or consumes only an eligible invitation")
    func invitationPolicyTruthTable() {
        for foreground in [false, true] {
            for handled in [false, true] {
                for inWindow in [false, true] {
                    for selected in [false, true] {
                        let eligible = foreground && !handled && inWindow
                        let expected: SeasonalInvitationDecision =
                            eligible ? (selected ? .consume : .present) : .skip
                        #expect(
                            SeasonalInvitationPolicy.decision(
                                isForegroundActivation: foreground,
                                wasHandled: handled,
                                isWithinWindow: inWindow,
                                isSelected: selected
                            ) == expected
                        )
                    }
                }
            }
        }
    }

    @MainActor
    @Test("existing raw keys survive migration and seasonal selection remains optional")
    func legacyPersistenceDoesNotChange() {
        let (suiteName, defaults) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("christmas", forKey: "appearance")
        defaults.set(true, forKey: "christmasThemeInvitationHandled")
        let preferences = ChristmasThemePreferences(defaults: defaults)
        #expect(preferences.selectedTheme == .christmas)
        #expect(preferences.invitationHandled)
        #expect(preferences.selectedTheme.effectiveBaseAppearance == .light)
        preferences.selectedTheme = .dark
        #expect(defaults.string(forKey: "appearance") == "dark")
        #expect(defaults.bool(forKey: "christmasThemeInvitationHandled"))
        #expect(preferences.selectedTheme.seasonalPalette == nil)
        preferences.selectedTheme = .christmas
        #expect(defaults.string(forKey: "appearance") == "christmas")
        #expect(preferences.selectedTheme.effectiveBaseAppearance == .light)
    }

    private func makeDefaults() -> (String, UserDefaults) {
        let suiteName = "ChristmasThemePreferencesTests.\(UUID().uuidString)"
        return (suiteName, UserDefaults(suiteName: suiteName)!)
    }
}

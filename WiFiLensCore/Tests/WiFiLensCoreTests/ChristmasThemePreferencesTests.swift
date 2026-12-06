import Foundation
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
        #expect(ChristmasThemePreferences.isChristmasThemeSelectable(invitationHandled: false, selectedTheme: .christmas))
    }

    private func makeDefaults() -> (String, UserDefaults) {
        let suiteName = "ChristmasThemePreferencesTests.\(UUID().uuidString)"
        return (suiteName, UserDefaults(suiteName: suiteName)!)
    }
}

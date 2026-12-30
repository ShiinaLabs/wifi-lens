import Foundation
import SwiftUI
import Testing

@testable import WiFiLensCore

@MainActor
struct ChristmasThemePreferencesTests {
    private let duringWindow = Date(timeIntervalSince1970: 1_798_700_000)
    private let production = SeasonalAppearanceCatalog.production

    @Test("the invitation window uses local time with an inclusive start and exclusive end")
    func invitationWindowBoundaries() throws {
        let window = try #require(production.occurrences.first?.window)
        let zone = TimeZone(identifier: "America/Los_Angeles")!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let start = cal.date(from: DateComponents(year: 2026, month: 12, day: 25))!
        let end = cal.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        #expect(!window.contains(start.addingTimeInterval(-1), timeZone: zone))
        #expect(window.contains(start, timeZone: zone))
        #expect(window.contains(end.addingTimeInterval(-1), timeZone: zone))
        #expect(!window.contains(end, timeZone: zone))
        #expect(!window.contains(end.addingTimeInterval(1), timeZone: zone))
    }

    @Test("the same instant respects each invitation's local civil date")
    func invitationWindowUsesSuppliedTimeZone() throws {
        let formatter = ISO8601DateFormatter()
        let window = try #require(production.occurrences.first?.window)
        let instant = formatter.date(from: "2026-12-24T15:00:00Z")!
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let losAngeles = TimeZone(identifier: "America/Los_Angeles")!
        #expect(window.contains(instant, timeZone: tokyo))
        #expect(!window.contains(instant, timeZone: .gmt))
        #expect(!window.contains(instant, timeZone: losAngeles))
        let end = formatter.date(from: "2026-12-31T15:00:00Z")!
        #expect(!window.contains(end, timeZone: tokyo))
        #expect(window.contains(end, timeZone: .gmt))
    }

    @Test("invalid or normalized calendar dates fail closed")
    func invalidWindowsAreNotEligible() {
        let lower = DateComponents(year: 2026, month: 12, day: 25)
        let upper = DateComponents(year: 2027, month: 1, day: 1)
        let invalid = DateComponents(year: 2026, month: 2, day: 30)
        #expect(!SeasonalInvitationWindow(start: upper, end: lower).contains(duringWindow, timeZone: .gmt))
        #expect(!SeasonalInvitationWindow(start: lower, end: lower).contains(duringWindow, timeZone: .gmt))
        #expect(!SeasonalInvitationWindow(start: invalid, end: upper).contains(duringWindow, timeZone: .gmt))
    }

    @Test("only foreground and in-window requests may claim")
    func foregroundActivationGate() throws {
        let (suite, defaults) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SeasonalAppearanceStore(defaults: defaults)
        let owner = UUID()
        #expect(
            store.claimInvitation(for: owner, at: duringWindow, isForegroundActivation: false, timeZone: .gmt) == nil)
        #expect(
            store.claimInvitation(for: owner, at: .distantPast, isForegroundActivation: true, timeZone: .gmt) == nil)
        #expect(!store.isHandled("christmas-2026"))
        #expect(
            store.claimInvitation(for: owner, at: duringWindow, isForegroundActivation: true, timeZone: .gmt) != nil)
    }

    @Test("selecting a seasonal appearance preserves the independent base preference")
    func acceptingInvitation() throws {
        let (suite, defaults) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SeasonalAppearanceStore(defaults: defaults)
        store.select(.base(.dark))
        let claim = try #require(
            store.claimInvitation(
                for: UUID(), at: duringWindow, isForegroundActivation: true, timeZone: .gmt
            ))
        #expect(store.resolve(claim, activate: true))
        #expect(store.appearance.seasonalTheme?.id == "christmas")
        #expect(store.appearance.basePreference == .dark)
        #expect(store.appearance.effectiveBaseAppearance == .light)
        #expect(store.isHandled("christmas-2026"))
        #expect(defaults.string(forKey: "appearance") == "christmas")
        #expect(defaults.bool(forKey: "christmasThemeInvitationHandled"))
        let relaunched = SeasonalAppearanceStore(defaults: UserDefaults(suiteName: suite)!)
        #expect(relaunched.appearance == store.appearance)
        #expect(
            relaunched.claimInvitation(for: UUID(), at: .distantFuture, isForegroundActivation: true, timeZone: .gmt)
                == nil)
        #expect(relaunched.pickerChoice == .seasonal("christmas"))
    }

    @Test("keeping or dismissing an invitation handles only it and preserves the base selection")
    func decliningInvitationAndRelaunch() throws {
        let (suite, defaults) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SeasonalAppearanceStore(defaults: defaults)
        store.select(.base(.light))
        let claim = try #require(
            store.claimInvitation(
                for: UUID(), at: duringWindow, isForegroundActivation: true, timeZone: .gmt
            ))
        #expect(store.resolve(claim, activate: false))
        #expect(store.pickerChoice == .base(.light))
        #expect(store.selectableThemes.map(\.id) == ["christmas"])
        let relaunched = SeasonalAppearanceStore(defaults: defaults)
        #expect(relaunched.isHandled("christmas-2026"))
        #expect(
            relaunched.claimInvitation(for: UUID(), at: duringWindow, isForegroundActivation: true, timeZone: .gmt)
                == nil)
    }

    @Test("an already selected Christmas theme consumes the eligible occurrence, not the whole theme")
    func selectedLegacyThemeConsumesInvitation() {
        let (suite, defaults) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("christmas", forKey: "appearance")
        let store = SeasonalAppearanceStore(defaults: defaults)
        #expect(store.pickerChoice == .seasonal("christmas"))
        #expect(store.appearance.basePreference == .system)
        #expect(store.appearance.effectiveBaseAppearance == .light)
        #expect(!store.isHandled("christmas-2026"))
        #expect(
            store.claimInvitation(for: UUID(), at: duringWindow, isForegroundActivation: true, timeZone: .gmt) == nil)
        #expect(store.isHandled("christmas-2026"))
    }

    @Test("legacy handled state is imported once, even if a legacy mirror subsequently changes")
    func legacyMigrationIsIdempotent() {
        let (suite, defaults) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("christmas", forKey: "appearance")
        defaults.set(true, forKey: "christmasThemeInvitationHandled")
        let store = SeasonalAppearanceStore(defaults: defaults)
        #expect(store.isHandled("christmas-2026"))
        #expect(store.pickerChoice == .seasonal("christmas"))
        #expect(store.appearance.effectiveBaseAppearance == .light)
        store.select(.base(.dark))
        defaults.set("light", forKey: "appearance")
        defaults.set(false, forKey: "christmasThemeInvitationHandled")
        let relaunched = SeasonalAppearanceStore(defaults: defaults)
        #expect(relaunched.pickerChoice == .base(.dark))
        #expect(relaunched.isHandled("christmas-2026"))
        #expect(relaunched.appearance.seasonalPalette == nil)
        #expect(defaults.string(forKey: "appearance") == "dark")
        #expect(defaults.bool(forKey: "christmasThemeInvitationHandled"))
    }

    @Test("unknown legacy appearance and unknown picker input resolve to valid base choices")
    func unknownValuesAndLockedChoices() {
        let (suite, defaults) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("unknown-theme", forKey: "appearance")
        let store = SeasonalAppearanceStore(defaults: defaults)
        #expect(store.pickerChoice == .base(.system))
        #expect(store.selectableThemes.isEmpty)
        store.select(.seasonal("unknown"))
        store.select(.seasonal("christmas"))
        #expect(store.pickerChoice == .base(.system))
        for base in WiFiLensBaseAppearance.allCases {
            store.select(.base(base))
            #expect(store.appearance.basePreference == base)
            #expect(store.appearance.effectiveBaseAppearance == base)
            #expect(store.appearance.seasonalPalette == nil)
        }
    }

    @Test("unknown persisted selection falls back and unsupported records are not overwritten")
    func canonicalUnknownSelectionAndVersion() throws {
        let (suite, defaults) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(
            Data(
                """
                {"version":1,"base":"dark","selectedThemeID":"retired","handledOccurrenceIDs":[],"unlockedThemeIDs":[]}
                """.utf8), forKey: SeasonalAppearanceStore.storageKey)
        let store = SeasonalAppearanceStore(defaults: defaults)
        #expect(store.pickerChoice == .base(.dark))
        #expect(store.appearance.seasonalPalette == nil)
        let future = Data(
            """
            {"version":99,"base":"system","handledOccurrenceIDs":[],"unlockedThemeIDs":[]}
            """.utf8)
        defaults.set(future, forKey: SeasonalAppearanceStore.storageKey)
        let downgraded = SeasonalAppearanceStore(defaults: defaults)
        downgraded.select(.base(.light))
        #expect(defaults.data(forKey: SeasonalAppearanceStore.storageKey) == future)
    }

    @Test("the shipped Christmas tokens, labels, artwork presence and dates remain exact")
    func shippedDescriptorParity() throws {
        let theme = try #require(production.themes.first)
        let occurrence = try #require(production.occurrences.first)
        #expect(production.themes.count == 1)
        #expect(production.occurrences.count == 1)
        #expect(theme.id == "christmas")
        #expect(theme.pickerLabelKey == "settings.appearance.theme_christmas")
        #expect(theme.icon == "gift.fill")
        #expect(theme.palette.requiredBaseAppearance == .light)
        #expect(theme.palette.accent == ChristmasThemePalette.accent)
        #expect(theme.palette.foreground == ChristmasThemePalette.deepEvergreen)
        #expect(theme.palette.emphasis == ChristmasThemePalette.cranberry)
        #expect(theme.palette.border == ChristmasThemePalette.border)
        #expect(theme.palette.surface(.canvas) == ChristmasThemePalette.snow)
        #expect(theme.palette.surface(.card) == ChristmasThemePalette.card)
        #expect(theme.palette.surface(.inset) == ChristmasThemePalette.inset)
        #expect(theme.palette.surface(.control) == ChristmasThemePalette.control)
        #expect(theme.palette.surface(.toolbar) == ChristmasThemePalette.toolbar)
        #expect(theme.palette.surface(.tableRow) == ChristmasThemePalette.tableRow)
        #expect(theme.palette.surface(.alternateTableRow) == ChristmasThemePalette.alternateTableRow)
        #expect(theme.overviewDecoration != nil)
        #expect(theme.sidebarDecoration != nil)
        #expect(theme.invitationBanner != nil)
        #expect(occurrence.id == "christmas-2026")
        #expect(occurrence.invitation.titleKey == "seasonal.christmas.invitation.title")
        #expect(occurrence.invitation.messageKey == "seasonal.christmas.invitation.message")
        #expect(occurrence.invitation.keepKey == "seasonal.christmas.invitation.keep")
        #expect(occurrence.invitation.activateKey == "seasonal.christmas.invitation.switch")
    }

    @Test("the pure presentation gate retains all combinations")
    func invitationPolicyTruthTable() {
        for foreground in [false, true] {
            for handled in [false, true] {
                for inWindow in [false, true] {
                    for selected in [false, true] {
                        let expected: SeasonalInvitationDecision =
                            (foreground && !handled && inWindow) ? (selected ? .consume : .present) : .skip
                        #expect(
                            SeasonalInvitationPolicy.decision(
                                isForegroundActivation: foreground, wasHandled: handled,
                                isWithinWindow: inWindow, isSelected: selected
                            ) == expected)
                    }
                }
            }
        }
    }

    @Test("test-only descriptors exercise three independent themes without production host changes")
    func extensionCatalogAndIndependentState() throws {
        let (suite, defaults) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "christmasThemeInvitationHandled")
        let catalog = try fixtureCatalog()
        let store = SeasonalAppearanceStore(defaults: defaults, catalog: catalog)
        #expect(store.isHandled("christmas-2026"))
        #expect(!store.isHandled("fixture-2-first"))
        #expect(!store.isHandled("fixture-3-first"))
        #expect(store.selectableThemes.map(\.id) == ["christmas"])
        #expect(!store.prefersMenuPicker)

        // Both fixture windows overlap and have equal priority/start; ID breaks the tie.
        store.select(.base(.dark))
        let owner = UUID()
        let first = try #require(
            store.claimInvitation(for: owner, at: duringWindow, isForegroundActivation: true, timeZone: .gmt))
        #expect(first.occurrenceID == "fixture-2-first")
        let presentation = try #require(store.presentation(for: owner))
        #expect(presentation.theme.id == "fixture-2")
        #expect(presentation.theme.icon == "star")
        #expect(presentation.theme.overviewDecoration != nil)
        #expect(presentation.theme.invitationBanner != nil)
        #expect(store.resolve(first, activate: true))
        #expect(store.pickerChoice == .seasonal("fixture-2"))
        #expect(store.appearance.basePreference == .dark)
        #expect(store.appearance.effectiveBaseAppearance == .dark)
        #expect(store.selectableThemes.map(\.id) == ["christmas", "fixture-2"])
        #expect(store.prefersMenuPicker)

        let second = try #require(
            store.claimInvitation(for: owner, at: duringWindow, isForegroundActivation: true, timeZone: .gmt))
        #expect(second.occurrenceID == "fixture-3-first")
        #expect(store.resolve(second, activate: false))
        #expect(store.pickerChoice == .seasonal("fixture-2"))
        #expect(store.selectableThemes.map(\.id) == ["christmas", "fixture-2", "fixture-3"])
        store.select(.seasonal("fixture-3"))
        #expect(store.appearance.seasonalTheme?.id == "fixture-3")
        #expect(store.appearance.basePreference == .dark)
        #expect(store.appearance.effectiveBaseAppearance == .dark)
        #expect(defaults.string(forKey: "appearance") == "dark")  // fallback for old binary
        let relaunched = SeasonalAppearanceStore(defaults: defaults, catalog: catalog)
        #expect(relaunched.pickerChoice == .seasonal("fixture-3"))
        #expect(relaunched.isHandled("fixture-2-first"))
        #expect(relaunched.isHandled("fixture-3-first"))
    }

    @Test("a palette can leave the user's System or Dark base unchanged")
    func optionalPaletteSchemeRetainsBase() throws {
        let catalog = try fixtureCatalog()
        let theme = try #require(catalog.themes.first { $0.id == "fixture-2" })
        #expect(theme.palette.requiredBaseAppearance == nil)
        for base in [WiFiLensBaseAppearance.system, .dark] {
            let appearance = WiFiLensAppearanceTheme(basePreference: base, seasonalTheme: theme)
            #expect(appearance.effectiveBaseAppearance == base)
            #expect(appearance.seasonalPalette != nil)
        }
        let forcedDark = try #require(catalog.themes.first { $0.id == "fixture-3" })
        #expect(
            WiFiLensAppearanceTheme(basePreference: .light, seasonalTheme: forcedDark).effectiveBaseAppearance == .dark)
        #expect(production.themes.first?.palette.requiredBaseAppearance == .light)
    }

    @Test("priority, earlier start, then lexical occurrence ID produce deterministic order")
    func overlapOrdering() throws {
        let theme = try #require(production.themes.first)
        let upper = DateComponents(year: 2027, month: 1, day: 1)
        func event(_ id: String, _ priority: Int, _ start: Int) -> SeasonalOccurrence {
            fixtureOccurrence(
                id, themeID: theme.id, priority: priority,
                window: .init(
                    start: .init(year: 2026, month: 12, day: start), end: upper
                ))
        }
        let catalog = try SeasonalAppearanceCatalog(
            themes: [theme],
            occurrences: [
                event("z", 10, 25), event("low", 1, 24), event("a", 10, 25), event("earliest", 10, 24),
            ])
        #expect(
            catalog.eligibleOccurrences(at: duringWindow, timeZone: .gmt).map(\.id) == ["earliest", "a", "z", "low"])
    }

    @Test("distinct annual occurrences do not reset selected theme or share invitation history")
    func annualOccurrenceHistory() throws {
        let (suite, defaults) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let theme = try #require(production.themes.first)
        let first = try #require(production.occurrences.first)
        let next = fixtureOccurrence(
            "christmas-2027-test", themeID: theme.id, priority: 0,
            window: .init(
                start: .init(year: 2027, month: 12, day: 25), end: .init(year: 2028, month: 1, day: 1)
            ))
        let catalog = try SeasonalAppearanceCatalog(themes: [theme], occurrences: [first, next])
        defaults.set(true, forKey: "christmasThemeInvitationHandled")
        let store = SeasonalAppearanceStore(defaults: defaults, catalog: catalog)
        #expect(store.isHandled(first.id))
        #expect(!store.isHandled(next.id))
        let nextDate = ISO8601DateFormatter().date(from: "2027-12-26T12:00:00Z")!
        let claim = try #require(
            store.claimInvitation(for: UUID(), at: nextDate, isForegroundActivation: true, timeZone: .gmt))
        #expect(claim.occurrenceID == next.id)
        #expect(store.resolve(claim, activate: true))
        #expect(store.pickerChoice == .seasonal(theme.id))
        #expect(store.isHandled(next.id))
        #expect(
            store.claimInvitation(for: UUID(), at: .distantFuture, isForegroundActivation: true, timeZone: .gmt) == nil)
        #expect(store.pickerChoice == .seasonal(theme.id))
    }

    @Test("a selected earlier-priority theme consumes only its eligible occurrence")
    func selectedOverlapDoesNotSuppressOtherOccurrence() throws {
        let (suite, defaults) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("christmas", forKey: "appearance")
        let fixtures = try fixtureCatalog()
        let original = try #require(production.occurrences.first)
        let selectedOccurrence = fixtureOccurrence(
            "selected-high", themeID: "christmas", priority: 20, window: original.window
        )
        let otherOccurrence = fixtureOccurrence(
            "other", themeID: "fixture-2", priority: 10, window: original.window
        )
        let catalog = try SeasonalAppearanceCatalog(
            themes: fixtures.themes, occurrences: [original, otherOccurrence, selectedOccurrence]
        )
        let store = SeasonalAppearanceStore(defaults: defaults, catalog: catalog)
        let claim = try #require(
            store.claimInvitation(
                for: UUID(), at: duringWindow, isForegroundActivation: true, timeZone: .gmt
            ))
        #expect(claim.occurrenceID == otherOccurrence.id)
        #expect(store.isHandled(selectedOccurrence.id))
        #expect(!store.isHandled(otherOccurrence.id))
        #expect(!store.isHandled(original.id))
        #expect(store.pickerChoice == .seasonal("christmas"))
    }

    @Test("two windows never present duplicate invitations and stale callbacks cannot resolve another claim")
    func ownerClaimAndRelease() throws {
        let (suite, defaults) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SeasonalAppearanceStore(defaults: defaults)
        let firstOwner = UUID()
        let secondOwner = UUID()
        let first = try #require(
            store.claimInvitation(for: firstOwner, at: duringWindow, isForegroundActivation: true, timeZone: .gmt))
        #expect(
            store.claimInvitation(for: secondOwner, at: duringWindow, isForegroundActivation: true, timeZone: .gmt)
                == nil)
        #expect(store.presentation(for: secondOwner) == nil)
        store.release(owner: secondOwner)
        #expect(store.presentation(for: firstOwner)?.claim == first)
        store.release(owner: firstOwner)
        #expect(!store.isHandled("christmas-2026"))
        let second = try #require(
            store.claimInvitation(for: secondOwner, at: duringWindow, isForegroundActivation: true, timeZone: .gmt))
        #expect(second.occurrenceID == first.occurrenceID)
        #expect(second != first)
        #expect(!store.resolve(first, activate: true))
        #expect(store.presentation(for: secondOwner)?.claim == second)
        #expect(store.resolve(second, activate: false))
        #expect(!store.resolve(second, activate: true))
        #expect(store.pickerChoice == .base(.system))
    }

    @Test("catalog rejects duplicate descriptors, unknown references and invalid windows")
    func catalogValidation() throws {
        let theme = try #require(production.themes.first)
        let occurrence = try #require(production.occurrences.first)
        #expect(throws: SeasonalAppearanceCatalog.ValidationError.duplicateIdentity) {
            try SeasonalAppearanceCatalog(themes: [theme, theme], occurrences: [occurrence])
        }
        #expect(throws: SeasonalAppearanceCatalog.ValidationError.duplicateIdentity) {
            try SeasonalAppearanceCatalog(themes: [theme], occurrences: [occurrence, occurrence])
        }
        #expect(throws: SeasonalAppearanceCatalog.ValidationError.unknownTheme) {
            try SeasonalAppearanceCatalog(
                themes: [theme],
                occurrences: [fixtureOccurrence("foreign", themeID: "missing", priority: 0, window: occurrence.window)])
        }
        #expect(throws: SeasonalAppearanceCatalog.ValidationError.invalidWindow) {
            try SeasonalAppearanceCatalog(
                themes: [theme],
                occurrences: [
                    fixtureOccurrence(
                        "bad-window", themeID: theme.id, priority: 0,
                        window: .init(start: occurrence.window.end, end: occurrence.window.start)
                    )
                ])
        }
    }

    private func fixtureCatalog() throws -> SeasonalAppearanceCatalog {
        let primary = try #require(production.themes.first)
        let original = try #require(production.occurrences.first)
        func theme(_ id: String, icon: String, required: WiFiLensBaseAppearance? = nil) -> SeasonalThemeDescriptor {
            let p = primary.palette
            let palette = WiFiLensSeasonalPalette(
                requiredBaseAppearance: required, accent: p.accent, foreground: p.foreground,
                emphasis: p.emphasis, border: p.border, canvas: p.canvas, card: p.card,
                inset: p.inset, control: p.control, toolbar: p.toolbar,
                tableRow: p.tableRow, alternateTableRow: p.alternateTableRow
            )
            return SeasonalThemeDescriptor(
                id: id, pickerLabelKey: id, icon: icon, palette: palette, legacyAppearanceValue: nil,
                overviewDecoration: { _ in AnyView(Color.clear) },
                sidebarDecoration: nil, invitationBanner: { AnyView(Color.clear) }
            )
        }
        return try SeasonalAppearanceCatalog(
            themes: [primary, theme("fixture-2", icon: "star"), theme("fixture-3", icon: "circle", required: .dark)],
            occurrences: [
                original,
                fixtureOccurrence("fixture-3-first", themeID: "fixture-3", priority: 10, window: original.window),
                fixtureOccurrence("fixture-2-first", themeID: "fixture-2", priority: 10, window: original.window),
            ]
        )
    }

    private func fixtureOccurrence(_ id: String, themeID: String, priority: Int, window: SeasonalInvitationWindow)
        -> SeasonalOccurrence
    {
        SeasonalOccurrence(
            id: id, themeID: themeID, window: window, priority: priority,
            invitation: SeasonalInvitationCopy(
                titleKey: "test-title", messageKey: "test-message", keepKey: "keep", activateKey: "activate"),
            legacyHandledStorageKey: nil
        )
    }

    private func makeDefaults() -> (String, UserDefaults) {
        let suite = "SeasonalAppearanceTests.\(UUID().uuidString)"
        return (suite, UserDefaults(suiteName: suite)!)
    }
}

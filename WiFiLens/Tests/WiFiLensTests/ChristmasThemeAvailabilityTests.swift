import Foundation
import Testing

@testable import WiFiLensCore
@testable import WiFi_Lens

@MainActor
struct OSSChristmasThemeAvailabilityTests {
    @Test("OSS uses the shared seasonal catalog and unlocks Christmas after the invitation")
    func christmasThemeSettingUnlocksAfterInvitation() throws {
        #expect(EditionAssemblyProvider.configuration.identity == .openSource)
        let suite = "OSSChristmasThemeAvailabilityTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SeasonalAppearanceStore(defaults: defaults)
        #expect(store.catalog.themes.map(\.id) == ["christmas"])
        #expect(store.selectableThemes.isEmpty)
        let claim = try #require(
            store.claimInvitation(
                for: UUID(), at: Date(timeIntervalSince1970: 1_798_700_000),
                isForegroundActivation: true, timeZone: .gmt
            ))
        #expect(store.resolve(claim, activate: false))
        #expect(store.selectableThemes.map(\.id) == ["christmas"])
    }
}

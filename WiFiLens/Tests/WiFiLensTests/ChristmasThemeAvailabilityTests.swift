import Testing

@testable import WiFiLensCore
@testable import WiFi_Lens

@MainActor
struct OSSChristmasThemeAvailabilityTests {
    @Test("OSS unlocks the Christmas theme setting after the invitation is handled")
    func christmasThemeSettingUnlocksAfterInvitation() {
        #expect(EditionAssemblyProvider.configuration.identity == .openSource)
        #expect(
            !ChristmasThemePreferences.isChristmasThemeSelectable(
                invitationHandled: false,
                selectedTheme: .system
            )
        )
        #expect(
            ChristmasThemePreferences.isChristmasThemeSelectable(
                invitationHandled: true,
                selectedTheme: .system
            )
        )
    }
}

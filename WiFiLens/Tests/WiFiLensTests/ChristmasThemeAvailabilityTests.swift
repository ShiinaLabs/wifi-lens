import Testing

@testable import WiFiLensCore
@testable import WiFi_Lens

@MainActor
struct OSSChristmasThemeAvailabilityTests {
    @Test("OSS exposes the Christmas theme through the shared appearance settings")
    func christmasThemeIsAvailableInOSS() {
        #expect(EditionAssemblyProvider.configuration.identity == .openSource)
        #expect(WiFiLensAppearanceTheme.allCases.contains(.christmas))
    }
}

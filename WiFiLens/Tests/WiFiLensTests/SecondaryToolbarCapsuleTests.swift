import SwiftUI
import Testing

@testable import WiFiLensCore
@testable import WiFi_Lens

@MainActor
struct SecondaryToolbarCapsuleTests {

    @Test func capsuleCanRenderCurrentInterfaceModes() {
        let descriptor = SecondaryToolbarDescriptor.forPage(.interfaces)

        #expect(descriptor?.items.map(\.id) == [.interfacesSimple, .interfacesDetails, .interfacesMonitor])
        #expect(descriptor?.selectionIndex(for: .interfacesSimple) == 0)
        #expect(descriptor?.selectionIndex(for: .interfacesMonitor) == 2)

        if let descriptor {
            _ = SecondaryToolbarCapsule(descriptor: descriptor, selection: .constant(.interfacesSimple))
        }
    }
}

import SwiftUI

public struct LocationPermissionRequiredView: View {
    let accessState: ScanAccessState
    let permissionActionTitle: String?
    let openLocationPreferences: () -> Void

    public init(
        accessState: ScanAccessState,
        permissionActionTitle: String? = nil,
        openLocationPreferences: @escaping () -> Void
    ) {
        self.accessState = accessState
        self.permissionActionTitle = permissionActionTitle
        self.openLocationPreferences = openLocationPreferences
    }

    public var body: some View {
        VStack(spacing: 16) {
            Spacer()
            ProgressView().scaleEffect(1.5)
                .accessibilityLabel(
                    String(
                        localized: "permission.location.waiting",
                        comment: "Status while waiting for Location Services authorization"))
            switch accessState {
            case .waitingForAuthorization:
                Text(
                    String(
                        localized: "permission.location.waiting",
                        comment: "Status while waiting for Location Services authorization")
                )
                .foregroundColor(.orange)
                Button(
                    permissionActionTitle ?? String(
                        localized: "common.action.open_system_settings", comment: "Button to open macOS System Settings"
                    )
                ) {
                    openLocationPreferences()
                }
                .accessibilityIdentifier("open-location-settings-button")
            case .denied:
                Text(
                    String(
                        localized: "permission.location.required_short",
                        comment: "Short label: Location Services required")
                )
                .foregroundColor(.secondary)
                Button(
                    permissionActionTitle ?? String(
                        localized: "common.action.open_location_preferences",
                        comment: "Button to open Location Services preferences")
                ) {
                    openLocationPreferences()
                }
                .accessibilityIdentifier("open-location-settings-button")
            default:
                Text(
                    String(
                        localized: "permission.location.required_short",
                        comment: "Short label: Location Services required")
                )
                .foregroundColor(.secondary)
                Button(
                    permissionActionTitle ?? String(
                        localized: "common.action.open_location_preferences",
                        comment: "Button to open Location Services preferences")
                ) {
                    openLocationPreferences()
                }
                .accessibilityIdentifier("open-location-settings-button")
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("location-permission-view")
    }
}

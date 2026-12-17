import AppKit
import CoreBluetooth
import CoreLocation
import OSLog
import SwiftUI
#if DEBUG
    @_spi(GatewayTraceDebug) import WiFiLensCore
#else
    import WiFiLensCore
#endif

enum OSSEditionAssembly {
    @MainActor
    static let configuration = WiFiLensEditionConfiguration(
        identity: .openSource,
        capabilities: [.ble],
        shouldStartObservationRuntime: true,
        requiresLiveWiFiAuthorization: true,
        analysisSidebarIsLockedPreview: true,
        initialMainWindowRoute: .overview,
        timelineToolbarDescriptor: nil,
        spectrumToolbarDescriptor: .spectrum(recordingLocked: true),
        exportSuccessPresentation: .banner,
        onboardingConfiguration: onboardingConfiguration,
        guidanceConfiguration: guidanceConfiguration,
        guidanceCoordinator: guidanceCoordinator,
        shellHooks: WiFiLensEditionShellHooks(
            markdownExportCommandContribution: .lockedPreview,
            makeMainWindowState: makeMainWindowState,
            makeObservationRuntime: makeObservationRuntime,
            makeRoamingViewModel: makeRoamingViewModel,
            makeOnboardingExistingInstallationDetector: makeOnboardingExistingInstallationDetector,
            configureMainWindow: configureMainWindow,
            mainWindowDidFinishStartup: mainWindowDidFinishStartup,
            registerMainWindowState: registerMainWindowState,
            unregisterMainWindowState: unregisterMainWindowState,
            startLifecycle: startLifecycle,
            prepareForTermination: prepareForTermination,
            mainWindowDidBecomeActive: mainWindowDidBecomeActive,
            mainWindowWillClose: mainWindowWillClose,
            detailContribution: { AnyView(detailContribution(context: $0)) },
            settingsContribution: { AnyView(settingsContribution()) },
            permissionGuide: WiFiLensPermissionGuide(
                shouldPresentOnStartup: { location, _ in
                    location.refreshStatus()
                    guard !didShowStartupPermissionGuide, !location.isAuthorizedForSSID else { return false }
                    didShowStartupPermissionGuide = true
                    return true
                },
                sheet: { location, bluetooth in
                    AnyView(OSSPermissionGuide(location: location, bluetooth: bluetooth))
                }
            )
        ),
        menuBarWindowManagementEnabled: false,
        sidebarBadgeOverrides: [.targetedDiagnostics: .pro]
    )

    @MainActor private static var didShowStartupPermissionGuide = false

    @ViewBuilder
    @MainActor
    static func roamingPageContent<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
    }

    @ViewBuilder
    @MainActor
    static func apRadarPageContent<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
    }

    @ViewBuilder
    @MainActor
    static func channelsPageContent<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
    }

    static var isControlledDemoSession: Bool { false }
    static var shouldStartObservationRuntime: Bool { true }
    static var requiresLiveWiFiAuthorization: Bool { true }

    @MainActor
    static let guidanceCoordinator = GuidanceCoordinator(
        configuration: guidanceConfiguration,
        stateStore: UserDefaultsGuidanceStateStore(),
        isProAppInstalled: {
            #if DEBUG
                switch GuidanceDebugOverrides.proInstallationOverride {
                case .useRealDetection: break
                case .treatAsNotInstalled: return false
                case .treatAsInstalled: return true
                }
            #endif
            return NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.kaoru.wifi-lens-pro") != nil
        },
        campaignURL: { moment in
            switch moment {
            case .diagnosticsCompleted, .analysisLoaded, .roamingCompleted:
                ExternalLinks.url(for: .appStoreCampaignDiagnosis)
            case .exportSucceeded:
                ExternalLinks.url(for: .appStoreCampaignExport)
            case .appReturnedAfterUse:
                // No App Store Connect campaign is configured for return visits.
                ExternalLinks.url(for: .appStore)
            }
        }
    )

    static var guidanceConfiguration: GuidanceConfiguration {
        var config = GuidanceConfiguration()
        config.invitationEnabled = true
        config.minimumInvitationCompletions = 0
        config.minimumInvitationActiveDays = 2
        config.invitationCooldownDays = 7
        config.maxAutomaticInvitations = .max
        config.localMarketingPolicyEnabled = true
        config.badgeBarEnabled = true
        return config
    }

    static var exportSuccessPresentation: ExportSuccessPresentation { .banner }

    static func makeOnboardingExistingInstallationDetector() -> any ExistingInstallationDetecting {
        SparkleAutomaticCheckExistingInstallationDetector()
    }

    static var onboardingConfiguration: OnboardingConfiguration {
        OnboardingConfiguration(
            welcomeEnabled: true,
            showsProLink: true,
            proURL: ExternalLinks.url(for: .appStoreCampaignWelcome),
            startRoute: .overview,
            startToolbarSelection: nil,
            primaryActionKey: "onboarding.welcome.start",
            highlights: [
                OnboardingHighlight(icon: "wifi", titleKey: "onboarding.welcome.highlight.live"),
                OnboardingHighlight(icon: "waveform.path.ecg", titleKey: "onboarding.welcome.highlight.diagnostics"),
                OnboardingHighlight(icon: "square.and.arrow.up", titleKey: "onboarding.welcome.highlight.export"),
            ]
        )
    }

    @MainActor
    static var markdownExportCommandContribution: MarkdownExportCommandContribution {
        .lockedPreview
    }

    @MainActor
    static func makeMainWindowState() -> AnyObject { NSObject() }

    @MainActor
    static func makeRoamingViewModel(scannerViewModel: ScannerViewModel) -> RoamingTestViewModel {
        RoamingTestViewModel {
            OSSEditionAssembly.guidanceCoordinator.record(.roamingCompleted)
        }
    }

    @MainActor
    static func makeObservationRuntime(store: WiFiObservationStore) -> WiFiObservationRuntime {
        WiFiObservationRuntime(store: store)
    }

    static var initialMainWindowRoute: SidebarPage { .overview }

    @MainActor
    static func configureMainWindow(_ window: NSWindow) {}

    @MainActor
    static func mainWindowDidFinishStartup(_ windowID: UUID) {}

    @MainActor
    static func registerMainWindowState(_ state: AnyObject, for windowID: UUID) -> Bool { true }

    @MainActor
    static func unregisterMainWindowState(_ state: AnyObject, for windowID: UUID) {}

    static let analysisSidebarIsLockedPreview = true

    static var timelineToolbarDescriptor: SecondaryToolbarDescriptor? { nil }

    static var spectrumToolbarDescriptor: SecondaryToolbarDescriptor {
        .spectrum(recordingLocked: true)
    }

    @ViewBuilder
    @MainActor
    static func settingsContribution() -> some View {
        Section {
            BLEFeatureSettingsRow()
            MenuBarFeaturePreviewRow()
        } header: {
            Text(String(localized: "settings.section.features", comment: "Features subsection header in settings"))
        }
    }

    @ViewBuilder
    @MainActor
    static func detailContribution(context: EditionCompositionContext) -> some View {
        switch context.selectedPage.wrappedValue {
        case .spectrum:
            OSSSpectrumCompositionView(
                scannerViewModel: context.scannerViewModel,
                isVendorColumnAvailable: context.isMACVendorDatabaseAvailable,
                selection: context.secondaryToolbarSelections.wrappedValue.spectrum,
                hostWindow: context.mainWindow
            )
            .accessibilityIdentifier("page-spectrum")
            .accessibilityElement(children: .contain)
        case .networkExperience:
            ProFeaturePlaceholderView(
                featureName: SidebarPage.networkExperience.label,
                featureDescription: String(
                    localized: "pro.network_experience.description",
                    comment: "Pro Network Experience feature description"),
                featureIcon: SidebarPage.networkExperience.icon,
                interestCategory: .longTermMonitoring,
                hostWindow: context.mainWindow,
                customSkeleton: { NetworkExperienceSkeletonView() }
            )
            .accessibilityIdentifier("page-networkExperience")
        case .problemHistory:
            ProFeaturePlaceholderView(
                featureName: SidebarPage.problemHistory.label,
                featureDescription: String(
                    localized: "pro.problem_history.description", comment: "Pro Problem History feature description"),
                featureIcon: SidebarPage.problemHistory.icon,
                interestCategory: .longTermMonitoring,
                hostWindow: context.mainWindow,
                customSkeleton: { ProblemHistorySkeletonView() }
            )
            .accessibilityIdentifier("page-problemHistory")
        case .targetedDiagnostics:
            ProFeaturePlaceholderView(
                featureName: SidebarPage.targetedDiagnostics.label,
                featureDescription: String(
                    localized: "pro.targeted_diagnostics.description",
                    comment: "Pro targeted diagnostics feature description"),
                featureIcon: SidebarPage.targetedDiagnostics.icon,
                campaign: .appStoreCampaignPreviewLock,
                interestCategory: .advancedDiagnostics,
                hostWindow: context.mainWindow,
                customSkeleton: { TargetedDiagnosticsSkeletonView() }
            )
            .accessibilityIdentifier("page-targetedDiagnostics")
        case .wifiCallingTest:
            ProFeaturePlaceholderView(
                featureName: String(
                    localized: "pro.wifi_calling_test.title", comment: "Pro Wi-Fi Calling Test feature title"),
                featureDescription: String(
                    localized: "pro.wifi_calling_test.description",
                    comment: "Pro Wi-Fi Calling Test feature description"),
                featureIcon: "wifi",
                campaign: .appStoreCampaignPreviewLock,
                interestCategory: .advancedDiagnostics,
                hostWindow: context.mainWindow,
                customSkeleton: { WiFiCallingSkeletonView() }
            )
            .accessibilityIdentifier("page-wifiCallingTest")
        default:
            EmptyView()
        }
    }

    #if DEBUG
        /// Debug-only manual testing controls for the OSS invitation flow. The
        /// whole menu is compiled out of Release builds.
        @MainActor
        static func debugCommands(
            showMainWindow: @escaping (SidebarPage) -> Void,
            showChristmasThemeInvitation: @escaping () -> Void
        ) -> some Commands {
            CommandMenu("Debug") {
                Menu("Christmas Theme") {
                    Button("Show Invitation Now") {
                        showChristmasThemeInvitation()
                    }
                    Button("Activate Christmas Theme") {
                        UserDefaults.standard.set(
                            WiFiLensAppearanceTheme.christmas.rawValue,
                            forKey: ChristmasThemePreferences.appearanceStorageKey
                        )
                        UserDefaults.standard.set(
                            true,
                            forKey: ChristmasThemePreferences.invitationHandledStorageKey
                        )
                    }
                    Button("Reset Christmas Theme State") {
                        UserDefaults.standard.set(
                            WiFiLensAppearanceTheme.system.rawValue,
                            forKey: ChristmasThemePreferences.appearanceStorageKey
                        )
                        UserDefaults.standard.set(
                            false,
                            forKey: ChristmasThemePreferences.invitationHandledStorageKey
                        )
                    }
                }
                Divider()
                Picker(
                    "Gateway Supplemental Trace",
                    selection: Binding(
                        get: { GatewayTraceDebugOverride.mode },
                        set: { GatewayTraceDebugOverride.mode = $0 }
                    )
                ) {
                    Text("Automatic").tag(GatewayTraceDebugOverride.Mode.automatic)
                    Text("Always").tag(GatewayTraceDebugOverride.Mode.always)
                    Text("Never").tag(GatewayTraceDebugOverride.Mode.never)
                }
                Menu("Onboarding") {
                    Button("Reset Welcome State") {
                        EditionAssemblyProvider.onboardingCoordinator.debugReset()
                    }
                    Button("Show Welcome Now") {
                        guard OSSEditionAssembly.onboardingConfiguration.welcomeEnabled else { return }
                        EditionAssemblyProvider.onboardingCoordinator.debugRequestShowWelcome()
                        NSApp.activate(ignoringOtherApps: true)
                        if let mainWindow = NSApp.windows.first(where: { $0.canBecomeMain }) {
                            mainWindow.makeKeyAndOrderFront(nil)
                        } else {
                            showMainWindow(.overview)
                        }
                    }
                    Button("Log Onboarding State") {
                        EditionAssemblyProvider.onboardingCoordinator.debugLogState(edition: "OSS")
                    }
                }
                Menu("What's New") {
                    Button("Reset What's New State") {
                        WhatsNewCoordinator.shared.debugReset()
                    }
                    Button("Show What's New Now") {
                        WhatsNewCoordinator.shared.debugRequestShow()
                    }
                }
                Divider()
                Menu("Lifecycle Guidance") {
                    Button("Reset Lifecycle Guidance State") {
                        OSSEditionAssembly.guidanceCoordinator.debugResetState()
                    }
                    Button("Prepare OSS Invitation Eligibility") {
                        OSSEditionAssembly.guidanceCoordinator.debugPrepareInvitationEligibility()
                    }
                    Button("Trigger Diagnostics Invitation") {
                        OSSEditionAssembly.guidanceCoordinator.debugScheduleInvitation(for: .diagnosticsCompleted)
                        GuidanceDebugOverrides.requestDiagnosticsStaging()
                        showMainWindow(.networkDiagnostics)
                    }
                    Button("Trigger Export Invitation Banner") {
                        OSSEditionAssembly.guidanceCoordinator.debugScheduleInvitation(for: .exportSucceeded)
                        OSSEditionAssembly.guidanceCoordinator.debugPublishExportFeedback()
                        NSApp.activate(ignoringOtherApps: true)
                        if let mainWindow = NSApp.windows.first(where: { $0.canBecomeMain }) {
                            mainWindow.makeKeyAndOrderFront(nil)
                        } else {
                            showMainWindow(.overview)
                        }
                    }
                    Button("Trigger Badge Bar") {
                        OSSEditionAssembly.guidanceCoordinator.debugRequestBadgeBar()
                        showMainWindow(.overview)
                    }
                    Picker(
                        "Pro Installation Override",
                        selection: Binding(
                            get: { GuidanceDebugOverrides.proInstallationOverride },
                            set: { GuidanceDebugOverrides.setProInstallationOverride($0) }
                        )
                    ) {
                        Text("Use Real Detection").tag(ProInstallationOverride.useRealDetection)
                        Text("Treat Pro as Not Installed").tag(ProInstallationOverride.treatAsNotInstalled)
                        Text("Treat Pro as Installed").tag(ProInstallationOverride.treatAsInstalled)
                    }
                    Button("Log Lifecycle Guidance State") {
                        OSSEditionAssembly.guidanceCoordinator.debugLogState(edition: "OSS")
                    }
                }
            }
        }
    #endif

    static func startLifecycle(observationRuntime: WiFiObservationRuntime) {}

    @MainActor
    static func prepareForTermination() async {}

    @MainActor
    static func mainWindowDidBecomeActive(_ windowID: UUID) {}

    @MainActor
    static func mainWindowWillClose(_ windowID: UUID) {}

    @SceneBuilder
    @MainActor
    static func menuBarScene(
        openMainWindow: @escaping (SidebarPage?) -> Void,
        terminate: @escaping () -> Void
    ) -> some Scene {}

    static let menuBarWindowManagementEnabled = false
}

private struct OSSSpectrumCompositionView: View {
    @Bindable var scannerViewModel: ScannerViewModel
    let isVendorColumnAvailable: Bool
    let selection: SecondaryToolbarItemID
    let hostWindow: NSWindow?

    var body: some View {
        if selection == .spectrumRecording {
            ProFeaturePlaceholderView(
                featureName: String(localized: "pro.recording.title", comment: "Pro recording feature title"),
                featureDescription: String(
                    localized: "pro.recording.description", comment: "Pro recording feature description"),
                featureIcon: "record.circle",
                interestCategory: .spectrumRecording,
                hostWindow: hostWindow,
                customSkeleton: { RecordingSkeletonView() }
            )
        } else {
            ContentView(
                viewModel: scannerViewModel,
                isVendorColumnAvailable: isVendorColumnAvailable
            )
        }
    }
}

enum EditionAssemblyProvider {
    @MainActor static let configuration = OSSEditionAssembly.configuration
    @MainActor static let onboardingCoordinator = OnboardingCoordinator(
        store: UserDefaultsOnboardingStateStore(),
        existingInstallationDetector: configuration.shellHooks.makeOnboardingExistingInstallationDetector(),
        welcomeEnabled: configuration.onboardingConfiguration.welcomeEnabled
    )
}

enum EditionAppShell {
    static var isControlledDemoSession: Bool { false }
    static var opensMainWindowAtLaunch: Bool { false }
    static var shouldStartWithCollapsedSidebar: Bool { false }
    static var initialSecondaryToolbarSelections: SecondaryToolbarSelections { SecondaryToolbarSelections() }

    @MainActor
    static func startProductDiagnostics() -> String? {
        CrashReporter.register()
        MetricKitManager.start()
        return CrashReporter.consumeCrashLog()
    }

    @ViewBuilder @MainActor
    static func roamingPageContent<Content: View>(@ViewBuilder content: () -> Content) -> some View { content() }

    @ViewBuilder @MainActor
    static func apRadarPageContent<Content: View>(@ViewBuilder content: () -> Content) -> some View { content() }

    @ViewBuilder @MainActor
    static func channelsPageContent<Content: View>(@ViewBuilder content: () -> Content) -> some View { content() }

    #if DEBUG
        @MainActor
        static func debugCommands(
            showMainWindow: @escaping (SidebarPage) -> Void,
            showChristmasThemeInvitation: @escaping () -> Void
        ) -> some Commands {
            OSSEditionAssembly.debugCommands(
                showMainWindow: showMainWindow,
                showChristmasThemeInvitation: showChristmasThemeInvitation
            )
        }
    #endif

    @SceneBuilder @MainActor
    static func menuBarScene(openMainWindow: @escaping (SidebarPage?) -> Void, terminate: @escaping () -> Void)
        -> some Scene
    {}
}

@MainActor
private struct OSSPermissionGuide: View {
    let location: LocationPermissionManager
    let bluetooth: BluetoothPermissionManager?
    @State private var fallbackBluetooth = BluetoothPermissionManager()
    @State private var networkAccess: LocalNetworkPermissionEvidence = .unverified
    @State private var checking = false
    @State private var recheckNetworkAfterSettings = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    private var bluetoothPermission: BluetoothPermissionManager { bluetooth ?? fallbackBluetooth }

    private var locationStatus: WiFiLensPermissionGuideStatus {
        if location.isAuthorizedForSSID { return .authorized }
        switch location.authorizationStatus {
        case .denied: return .denied
        case .restricted: return .restricted
        default: return .pending
        }
    }

    private var localNetworkStatus: WiFiLensPermissionGuideStatus {
        switch networkAccess {
        case .reachable: .authorized
        case .blocked: .denied
        case .unverified: .unverified
        }
    }

    private var bluetoothStatus: WiFiLensPermissionGuideStatus {
        switch bluetoothPermission.authorizationStatus {
        case .allowedAlways: .authorized
        case .denied: .denied
        case .restricted: .restricted
        default: .pending
        }
    }

    var body: some View {
        WiFiLensPermissionGuidePanel(
            title: copy("permission_guide.title"),
            description: copy("permission_guide.description")
        ) {
            WiFiLensPermissionGuideSection(copy("permission_guide.required_section")) {
                permissionRow("permission_guide.host.location", required: true,
                    detail: "permission_guide.location.description", icon: "location.fill", status: locationStatus) {
                    if locationStatus == .denied {
                        settingsButton { location.openLocationPreferences() }
                    } else {
                        authorizeButton(enabled: locationStatus == .pending) { location.requestPermissionIfNeeded() }
                    }
                }
                Divider()
                permissionRow("permission_guide.host.local_network_required", required: true,
                    detail: "permission_guide.host.local_network.detail", icon: "network", status: localNetworkStatus) {
                    if localNetworkStatus == .denied {
                        settingsButton {
                            recheckNetworkAfterSettings = true
                            openPrivacyPane("Privacy_LocalNetwork")
                        }
                    } else if localNetworkStatus == .authorized {
                        authorizeButton(enabled: false) {}
                    }
                }
            }
            Divider()
            WiFiLensPermissionGuideSection(copy("permission_guide.optional_section")) {
                permissionRow("permission_guide.host.bluetooth", required: false,
                    detail: "permission_guide.host.bluetooth.detail",
                    icon: "antenna.radiowaves.left.and.right", status: bluetoothStatus) {
                    if bluetoothStatus == .denied {
                        settingsButton { openPrivacyPane("Privacy_Bluetooth") }
                    } else {
                        authorizeButton(enabled: bluetoothStatus == .pending) {
                            bluetoothPermission.requestPermissionIfNeeded()
                        }
                    }
                }
                Divider()
                WiFiLensFirewallDiscoveryGuideRow()
            }
        } footer: {
            Button(copy(checking ? "permission_guide.checking" : "permission_guide.check")) {
                Task { await checkPermissions() }
            }
            .disabled(checking)
            .accessibilityIdentifier("check-permissions")
            Spacer()
            let requiredPermissionsVerified = location.isAuthorizedForSSID && networkAccess == .reachable
            Button(copy(requiredPermissionsVerified ? "permission_guide.done" : "permission_guide.later")) {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            location.refreshStatus()
            bluetoothPermission.refreshStatus()
            if recheckNetworkAfterSettings {
                recheckNetworkAfterSettings = false
                await checkPermissions()
            }
        }
        #if DEBUG
            .onAppear {
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "WiFiLens", category: "permissions")
                    .info("OSS shared permission guide presented")
            }
        #endif
    }

    private func copy(_ key: String.LocalizationValue) -> String { String(localized: key) }

    private func permissionRow<Action: View>(
        _ name: String.LocalizationValue, required: Bool, detail: String.LocalizationValue,
        icon: String, status: WiFiLensPermissionGuideStatus, @ViewBuilder action: () -> Action
    ) -> some View {
        let suffix = copy(required ? "permission_guide.required_suffix" : "permission_guide.optional_suffix")
        return WiFiLensPermissionGuideRow(
            title: String(format: copy("permission_guide.title_format"), locale: Locale.current, copy(name), suffix),
            description: copy(detail), icon: icon
        ) {
            status.icon(label: statusLabel(status))
        } action: {
            action()
        }
    }

    private func statusLabel(_ status: WiFiLensPermissionGuideStatus) -> String {
        switch status {
        case .authorized: copy("permission_guide.state.allowed")
        case .pending: copy("permission_guide.state.pending")
        case .denied: copy("permission_guide.state.denied")
        case .restricted: copy("permission_guide.state.restricted")
        case .unverified: copy("permission_guide.state.unverified")
        }
    }

    private func settingsButton(action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            Text(copy("permission_guide.settings_button"))
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(width: 64)
        }
        .buttonStyle(.bordered)
    }

    private func authorizeButton(enabled: Bool, action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            Text(copy("permission_guide.authorize"))
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(width: 64)
        }
        .buttonStyle(.borderedProminent)
        .tint(enabled ? Color.accentColor : Color.gray)
        .disabled(!enabled)
    }

    private func openPrivacyPane(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }

    private func checkPermissions() async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        location.refreshStatus()
        bluetoothPermission.refreshStatus()
        networkAccess = await LocalNetworkPermissionEvidence.check()
    }
}

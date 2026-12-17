import AppKit
import Darwin
import SwiftUI

#if PRO_STATIC_CAPTURE
    @_spi(ProCapture) import WiFiLensCore
    import WiFiLensCaptureSupport
#else
    import WiFiLensCore
#endif

#if OSS
    import Sparkle
#endif

#if DEBUG
extension Notification.Name {
    static let debugShowChristmasThemeInvitation = Notification.Name("WiFiLens.debug.showChristmasThemeInvitation")
}
#endif

#if DEBUG && PRO
private struct DebugPermissionGuideRequestKey: EnvironmentKey {
    static let defaultValue: Binding<Bool>? = nil
}

private extension EnvironmentValues {
    var debugPermissionGuideRequest: Binding<Bool>? {
        get { self[DebugPermissionGuideRequestKey.self] }
        set { self[DebugPermissionGuideRequestKey.self] = newValue }
    }
}
#endif

/// The main window hosting the current settings page. The shared app shell supplies it so an
/// edition-specific settings contribution can present guidance relative to that window.
struct GuidanceHostWindowKey: EnvironmentKey {
    static let defaultValue: NSWindow? = nil
}

extension EnvironmentValues {
    var guidanceHostWindow: NSWindow? {
        get { self[GuidanceHostWindowKey.self] }
        set { self[GuidanceHostWindowKey.self] = newValue }
    }
}

/// Main-window sizing policy.
///
/// P0 windowing guardrail: keep the app window on a standard macOS sizing model. Do not
/// reintroduce scene-level content-driven sizing such as `.windowResizability(.contentSize)`;
/// combined with the always-mounted pages in the detail `ZStack` it let page ideal sizes expand
/// the restored window beyond the current screen's `visibleFrame`.
enum MainWindowSizing {
    static let defaultSize = CGSize(width: 900, height: 700)

    static let minSize = CGSize(width: 820, height: 620)

    /// AppKit-side floor, in force until SwiftUI's first layout pass. Not sufficient on its own:
    /// SwiftUI recomputes the window minimum from the hosted content every layout pass and
    /// overwrites this, so the same floor is declared in SwiftUI via `mainWindowMinimumSize()`.
    /// See `.agents/references/project/WINDOWING.md`.
    @MainActor
    static func applyMinimumSize(to window: NSWindow) {
        window.minSize = minSize
    }
}

extension View {
    /// Declares the main window's minimum size to SwiftUI. This is the half of the floor that
    /// survives SwiftUI's layout passes; it is a fixed constant so page content still cannot become
    /// a sizing policy.
    func mainWindowMinimumSize() -> some View {
        frame(
            minWidth: MainWindowSizing.minSize.width,
            minHeight: MainWindowSizing.minSize.height
        )
    }
}

private struct AppRootView: View {
    @Bindable var viewModel: ScannerViewModel
    @Bindable var macVendorDatabaseManager: MACVendorDatabaseManager
    let macVendorDatabaseSummary: MACVendorBundledDatabaseSummary?
    @Bindable var roamingViewModel: RoamingTestViewModel
    @Bindable var apRadarViewModel: APRadarViewModel
    var bleViewModel: BLEViewModel?
    @Binding var showCrashLog: Bool
    @Binding var crashLogText: String
    let onboardingCoordinator: OnboardingCoordinator
    let whatsNewCoordinator: WhatsNewCoordinator
    let sparkleUpdater: SparkleUpdater
    let updateMCPServer: @MainActor () -> Void
    @Bindable var sceneState: MainWindowSceneState
    let hostWindow: NSWindow?

    #if DEBUG && PRO
    @Environment(\.debugPermissionGuideRequest) private var debugPermissionGuideRequest
    #endif
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage("appearance") private var appearance: String = "system"
    @AppStorage("hideTitleBadge") private var hideTitleBadge = true
    @AppStorage("bleEnabled") private var bleEnabled: Bool = false
    @State private var sidebarVisibility =
        EditionAppShell.shouldStartWithCollapsedSidebar
        ? NavigationSplitViewVisibility.detailOnly
        : .automatic
    @State private var secondaryToolbarSelections = EditionAppShell.initialSecondaryToolbarSelections
    @State private var networkDiagnosticsViewModel = NetworkDiagnosticsViewModel(
        onDiagnosticsCompletedWithOwner: { ownerWindowID in
            EditionAssemblyProvider.configuration.guidanceCoordinator.record(
                .diagnosticsCompleted,
                ownerWindowID: ownerWindowID,
                invitationHostEligible: ownerWindowID != nil
            )
        }
    )
    @State private var isBadgeBarPresented = false
    @State private var badgeBarPresentation: BadgeBarPresentation?
    @State private var christmasThemePreferences = ChristmasThemePreferences()
    @State private var showsChristmasThemeInvitation = false
    @State private var showsPermissionGuide = false
    @State private var completedPermissionStartup = false
    @State private var consideredStartupPermissionGuide = false

    private var permissionGuide: WiFiLensPermissionGuide? {
        EditionAssemblyProvider.configuration.shellHooks.permissionGuide
    }

    private func presentPermissionGuideOnStartupIfNeeded() async {
        guard completedPermissionStartup, !consideredStartupPermissionGuide,
            onboardingCoordinator.welcomeHostID == nil,
            let permissionGuide
        else { return }
        consideredStartupPermissionGuide = true
        let shouldPresent = await permissionGuide.shouldPresentOnStartup(
            viewModel.locationManager, bleViewModel?.bluetoothPermission
        )
        guard !Task.isCancelled else {
            consideredStartupPermissionGuide = false
            return
        }
        if shouldPresent, onboardingCoordinator.welcomeHostID == nil {
            showsPermissionGuide = true
        }
    }

    #if DEBUG && PRO
    private func presentRequestedDebugPermissionGuide() {
        guard permissionGuide != nil, hostWindow?.isKeyWindow == true,
            onboardingCoordinator.welcomeHostID == nil,
            let debugPermissionGuideRequest, debugPermissionGuideRequest.wrappedValue
        else { return }
        debugPermissionGuideRequest.wrappedValue = false
        showsPermissionGuide = true
    }
    #endif

    private var selectedPage: SidebarPage { sceneState.selectedPage }

    private var lanCustomSubnetPreview: AnyView? {
        #if PRO
            nil
        #else
            AnyView(LANDiscoveryCustomSubnetPreview(hostWindow: hostWindow))
        #endif
    }

    #if PRO_STATIC_CAPTURE
        private var networkDiagnosticsRunButtonTarget: AnyView? {
            AnyView(Color.clear.captureDemoCursorTarget("network-self-check-run"))
        }
    #else
        private var networkDiagnosticsRunButtonTarget: AnyView? { nil }
    #endif

    private var hasLocationAuthorization: Bool {
        viewModel.hasWiFiDataAuthorization
    }

    private var showsLocationPermissionRequiredView: Bool {
        !UITestMode.isActive && !EditionAppShell.isControlledDemoSession
            && selectedPage.requiresLocationAuthorization && !hasLocationAuthorization
    }

    private var activeSecondaryToolbarDescriptor: SecondaryToolbarDescriptor? {
        secondaryToolbarDescriptor(for: selectedPage)
    }

    private func secondaryToolbarDescriptor(for page: SidebarPage) -> SecondaryToolbarDescriptor? {
        SecondaryToolbarDescriptor.forPage(
            page,
            spectrum: EditionAssemblyProvider.configuration.spectrumToolbarDescriptor,
            timeline: EditionAssemblyProvider.configuration.timelineToolbarDescriptor,
            networkExperience: EditionAssemblyProvider.configuration.networkExperienceToolbarDescriptor,
            customLANDiscoveryLocked: !EditionAssemblyProvider.configuration.capabilities.contains(.customLANDiscovery)
        )
    }

    private var activeSecondaryToolbarSelection: Binding<SecondaryToolbarItemID>? {
        guard let descriptor = activeSecondaryToolbarDescriptor else { return nil }

        return Binding(
            get: { secondaryToolbarSelections.selection(for: selectedPage) ?? descriptor.defaultSelection },
            set: { secondaryToolbarSelections.setSelection($0, for: selectedPage) }
        )
    }

    private var channelViewMode: ChannelViewMode {
        .fromToolbarSelection(secondaryToolbarSelections.channels)
    }

    private var interfaceViewMode: InterfaceViewMode {
        switch secondaryToolbarSelections.interfaces {
        case .interfacesSimple: .simple
        case .interfacesDetails: .details
        case .interfacesMonitor: .monitor
        default: .simple
        }
    }

    private var detailNavigationTitle: String {
        guard selectedPage != .overview else { return "" }
        // A page whose subviews are switched from the secondary toolbar normally
        // drops the navigation title because the toolbar capsule takes that
        // space. Network Experience keeps its single page-level title: its
        // subviews are two halves of one page, not interchangeable view modes.
        if selectedPage == .networkExperience, activeSecondaryToolbarDescriptor != nil {
            return selectedPage.label
        }
        return activeSecondaryToolbarDescriptor == nil ? selectedPage.label : ""
    }

    private func handleSelectedPageChange(_ newPage: SidebarPage) {
        networkDiagnosticsViewModel.setGuidanceOwnerWindowID(
            newPage == .networkDiagnostics ? sceneState.id : nil
        )
        EditionAssemblyProvider.configuration.guidanceCoordinator.endInvitation(forHostID: sceneState.id)
    }

    /// Opens the launch-time badge-bar callout when the policy allows it. The
    /// badge only exists on Overview, so the roll is skipped entirely on a
    /// launch that resolves to another page rather than left pending against a
    /// missing anchor.
    private func presentBadgeBarIfDue() {
        guard selectedPage == .overview,
            let presentation = EditionAssemblyProvider.configuration.guidanceCoordinator
                .evaluateBadgeBarOnLaunch()
        else { return }
        badgeBarPresentation = presentation
        isBadgeBarPresented = true
    }

    /// Opens the callout for the manual paths — the badge tap and the Debug
    /// menu. Both bypass launch pacing, so the badge stays a permanent
    /// affordance instead of a one-shot prompt.
    private func openBadgeBar() {
        guard
            let presentation = EditionAssemblyProvider.configuration.guidanceCoordinator
                .badgeBarPresentation()
        else { return }
        badgeBarPresentation = presentation
        isBadgeBarPresented = true
    }

    @ToolbarContentBuilder
    private var secondaryToolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            if selectedPage == .overview, BuildConfig.current == .oss || !hideTitleBadge {
                TitleBadge(
                    identity: EditionAssemblyProvider.configuration.identity,
                    onTap: { openBadgeBar() }
                )
                .fixedSize()
                .popover(isPresented: $isBadgeBarPresented, arrowEdge: .bottom) {
                    if let badgeBarPresentation {
                        BadgeBarView(
                            presentation: badgeBarPresentation,
                            guidance: EditionAssemblyProvider.configuration.guidanceCoordinator,
                            onClose: { isBadgeBarPresented = false }
                        )
                    }
                }
            }
        }
        ToolbarItem(placement: .principal) {
            switch selectedPage {
            case .channels:
                SecondaryToolbarCapsule(
                    descriptor: secondaryToolbarDescriptor(for: .channels)!,
                    selection: $secondaryToolbarSelections.channels
                )
            case .interfaces:
                SecondaryToolbarCapsule(
                    descriptor: secondaryToolbarDescriptor(for: .interfaces)!,
                    selection: $secondaryToolbarSelections.interfaces
                )
            case .lanDeviceDiscovery:
                if let descriptor = secondaryToolbarDescriptor(for: .lanDeviceDiscovery) {
                    SecondaryToolbarCapsule(
                        descriptor: descriptor,
                        selection: Binding(
                            get: { sceneState.lanDeviceDiscovery.toolbarSelection },
                            set: { sceneState.lanDeviceDiscovery.toolbarSelection = $0 }
                        )
                    )
                }
            case .spectrum:
                SecondaryToolbarCapsule(
                    descriptor: secondaryToolbarDescriptor(for: .spectrum)!,
                    selection: $secondaryToolbarSelections.spectrum
                )
            case .networkExperience:
                if let descriptor = secondaryToolbarDescriptor(for: .networkExperience) {
                    SecondaryToolbarCapsule(
                        descriptor: descriptor,
                        selection: $secondaryToolbarSelections.networkExperience
                    )
                }
            case .timeline:
                if let descriptor = secondaryToolbarDescriptor(for: .timeline) {
                    SecondaryToolbarCapsule(
                        descriptor: descriptor,
                        selection: $secondaryToolbarSelections.timeline
                    )
                }
            default:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        if showsLocationPermissionRequiredView {
            LocationPermissionRequiredView(
                accessState: viewModel.accessState,
                permissionActionTitle: permissionGuide == nil ? nil : String(localized: "common.action.authorize"),
                openLocationPreferences: {
                    if permissionGuide == nil {
                        viewModel.locationManager.openLocationPreferences()
                    } else {
                        showsPermissionGuide = true
                    }
                }
            )
        } else if !UITestMode.isActive && !EditionAppShell.isControlledDemoSession
            && selectedPage.requiresWiFi && !viewModel.isWiFiAvailable
        {
            WiFiOffView()
        } else {
            // Pages stay mounted to preserve page-local state. GeometryReader keeps their
            // layout minimums off the window: SwiftUI otherwise turns the tallest hidden
            // page into an NSHostingView.minHeight constraint on the NSWindow itself.
            GeometryReader { _ in
                ZStack {
                    OverviewView(
                        viewModel: viewModel,
                        store: viewModel.store,
                        guidance: EditionAssemblyProvider.configuration.guidanceConfiguration
                            .localMarketingPolicyEnabled
                            ? EditionAssemblyProvider.configuration.guidanceCoordinator : nil,
                        isInvitationHostActive: selectedPage == .overview,
                        hostWindow: hostWindow,
                        invitationOwnerWindowID: sceneState.id,
                        onRequestAuthorization: permissionGuide == nil ? nil : { showsPermissionGuide = true }
                    )
                    .opacity(selectedPage == .overview ? 1 : 0)
                    .allowsHitTesting(selectedPage == .overview)
                    .accessibilityIdentifier("page-overview")

                    EditionAssemblyProvider.configuration.detailContribution(
                        EditionCompositionContext(
                            mainWindowID: sceneState.id,
                            mainWindow: hostWindow,
                            mainWindowState: sceneState.editionWindowState,
                            scannerViewModel: viewModel,
                            macVendorDatabaseManager: macVendorDatabaseManager,
                            isMACVendorDatabaseAvailable: macVendorDatabaseSummary != nil,
                            selectedPage: Binding(
                                get: { sceneState.selectedPage },
                                set: { sceneState.selectedPage = $0 }
                            ),
                            secondaryToolbarSelections: $secondaryToolbarSelections,
                            bleEnabled: $bleEnabled,
                            openMainWindow: { _ in }
                        ))

                    EditionAppShell.channelsPageContent {
                        ChannelQualityView(
                            channels: viewModel.channelRecommendations,
                            mode: channelViewMode
                        )
                    }
                    .opacity(selectedPage == .channels ? 1 : 0)
                    .allowsHitTesting(selectedPage == .channels)
                    .accessibilityIdentifier("page-channels")

                    if selectedPage == .interfaces {
                        InterfacesView(
                            interfaces: viewModel.networkInfo,
                            scannerViewModel: viewModel,
                            throughputMonitor: viewModel.throughputMonitor,
                            mode: interfaceViewMode
                        )
                        .accessibilityIdentifier("page-interfaces")
                    }

                    Group {
                        #if PRO_STATIC_CAPTURE
                            NetworkDiagnosticsView(
                                viewModel: networkDiagnosticsViewModel,
                                guidance: EditionAssemblyProvider.configuration.guidanceCoordinator,
                                isInvitationHostActive: selectedPage == .networkDiagnostics,
                                hostWindow: hostWindow,
                                ownerWindowID: sceneState.id,
                                captureRunButtonTarget: networkDiagnosticsRunButtonTarget
                            )
                            .modifier(CaptureDemoNetworkSelfCheckCursorLayer())
                        #else
                            NetworkDiagnosticsView(
                                viewModel: networkDiagnosticsViewModel,
                                guidance: EditionAssemblyProvider.configuration.guidanceCoordinator,
                                isInvitationHostActive: selectedPage == .networkDiagnostics,
                                hostWindow: hostWindow,
                                ownerWindowID: sceneState.id
                            )
                        #endif
                    }
                    .opacity(selectedPage == .networkDiagnostics ? 1 : 0)
                    .allowsHitTesting(selectedPage == .networkDiagnostics)
                    .accessibilityIdentifier("page-networkDiagnostics")
                    #if PRO_STATIC_CAPTURE
                        .onAppear {
                            guard ProDemoLaunch.isNetworkSelfCheckDemo else { return }
                            ProEditionTargetHooks.registerNetworkDiagnosticsViewModel(networkDiagnosticsViewModel)
                            networkDiagnosticsViewModel.stagePrepareCaptureRun(
                                sample: ProDemoLaunch.isGuidesNetworkSelfCheckDemo ? .dnsUnavailable : .healthy
                            )
                            ProDemoLaunch.reportStaticCapturePageReady(for: ProDemoLaunch.networkSelfCheckScenario)
                        }
                    #endif

                    LANDeviceDiscoveryPage(
                        state: sceneState.lanDeviceDiscovery,
                        allowsCustomSubnet: EditionAssemblyProvider.configuration.capabilities
                            .contains(.customLANDiscovery),
                        customSubnetPreview: lanCustomSubnetPreview
                    )
                    .opacity(selectedPage == .lanDeviceDiscovery ? 1 : 0)
                    .allowsHitTesting(selectedPage == .lanDeviceDiscovery)
                    .accessibilityHidden(selectedPage != .lanDeviceDiscovery)
                    .accessibilityIdentifier("page-lanDeviceDiscovery")

                    EditionAppShell.roamingPageContent {
                        RoamingTestView(viewModel: roamingViewModel)
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("page-roaming")
                    .opacity(selectedPage == .roaming ? 1 : 0)
                    .allowsHitTesting(selectedPage == .roaming)

                    EditionAppShell.apRadarPageContent {
                        APRadarView(
                            viewModel: apRadarViewModel,
                            isActive: selectedPage == .apRadar,
                            onRescan: { viewModel.requestImmediateRescan() }
                        )
                    }
                    .opacity(selectedPage == .apRadar ? 1 : 0)
                    .allowsHitTesting(selectedPage == .apRadar)
                    .accessibilityElement(children: .contain)

                    BLEScannerView(viewModel: bleViewModel, bleEnabled: bleEnabled)
                        .opacity(selectedPage == .bleScanner ? 1 : 0)
                        .allowsHitTesting(selectedPage == .bleScanner)
                        .accessibilityIdentifier("page-bleScanner")
                        .accessibilityElement(children: .contain)

                    SettingsView(
                        macVendorDatabaseSummary: macVendorDatabaseSummary,
                        updater: sparkleUpdater,
                        configuration: EditionAssemblyProvider.configuration,
                        locationPermission: viewModel.locationManager,
                        bluetoothPermission: bleViewModel?.bluetoothPermission,
                        bleEnabled: $bleEnabled,
                        onWhatsNew: { whatsNewCoordinator.showSheetFromBadge = true },
                        onLog: { AppLogger.app.info("\($0)") },
                        onRevealLogs: AppLogger.revealInFinder,
                        onClearLogs: AppLogger.clearLogs,
                        onOpenExternalDestination: { destination in
                            guard let url = ExternalLinks.url(for: destination) else { return }
                            guard NSWorkspace.shared.open(url) else { return }
                            if case .appStoreCampaignSettingsAbout = destination {
                                EditionAssemblyProvider.configuration.guidanceCoordinator
                                    .recordSuccessfulStoreOpenIfMarketingEnabled()
                            }
                        },
                        onScanIntervalChange: { viewModel.scanIntervalSeconds = $0 },
                        onRegulatoryRegionChange: viewModel.handleRegulatoryRegionOverrideChange,
                        isActive: selectedPage == .settings,
                        openPermissionGuide: { showsPermissionGuide = true }
                    )
                    .opacity(selectedPage == .settings ? 1 : 0)
                    .allowsHitTesting(selectedPage == .settings)
                    .accessibilityIdentifier("page-settings")
                    .environment(\.guidanceHostWindow, selectedPage == .settings ? hostWindow : nil)

                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: selectedPage)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .overlay(alignment: .bottom) {
                    // OSS `.banner` export strategy only: renders while the
                    // coordinator publishes export feedback; no-op in Pro
                    // (`.preserveExisting` never publishes feedback).
                    if EditionAssemblyProvider.configuration.shouldStartObservationRuntime {
                        ExportSuccessBanner(
                            guidance: EditionAssemblyProvider.configuration.guidanceCoordinator,
                            hostWindow: hostWindow,
                            ownerWindowID: sceneState.id
                        )
                    }
                }
            }
        }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $sidebarVisibility) {
            SidebarView(
                selectedPage: Binding(
                    get: { sceneState.selectedPage },
                    set: { sceneState.selectedPage = $0 }
                ),
                isWiFiAvailable: viewModel.isWiFiAvailable,
                configuration: EditionAssemblyProvider.configuration,
                isUITestMode: UITestMode.isActive
            )
            .navigationSplitViewColumnWidth(min: 160, ideal: 180)
            .background(
                GeometryReader { _ in
                    Color.clear.onAppear {
                        BandChartViewModel.reduceMotion = reduceMotion
                    }
                }
            )
        } detail: {
            Group {
                detailContent
            }
            .background(
                appearance == WiFiLensAppearanceTheme.christmas.rawValue
                    ? ChristmasThemePalette.snow
                    : Color.clear
            )
            .onChange(of: selectedPage) { _, newPage in
                handleSelectedPageChange(newPage)
            }
            .onChange(of: viewModel.wifiPowerState) { _, newState in
                roamingViewModel.handleWiFiPowerStateChange(newState)
                if !EditionAppShell.isControlledDemoSession {
                    apRadarViewModel.handleWiFiPowerStateChange(newState)
                }
            }
            .alert(
                String(
                    localized: "permission.crash_detected_title",
                    comment: "Alert title when previous crash is detected on launch"), isPresented: $showCrashLog
            ) {
                Button(String(localized: "common.action.dismiss", comment: "Dismiss/close alert button"), role: .cancel)
                {}
            } message: {
                ScrollView { Text(crashLogText).font(.caption.monospaced()).textSelection(.enabled) }
                    .frame(maxHeight: 200)
            }
            .navigationTitle(detailNavigationTitle)
            .alert(
                String(
                    localized: "permission.location.services_required_title",
                    comment: "Alert title: Location Services permission needed"),
                isPresented: Binding(
                    get: { permissionGuide == nil && viewModel.locationManager.showDeniedAlert },
                    set: { viewModel.locationManager.showDeniedAlert = $0 }
                )
            ) {
                Button(
                    String(
                        localized: "common.action.open_system_settings", comment: "Button to open macOS System Settings"
                    )
                ) {
                    viewModel.locationManager.openLocationPreferences()
                }
                Button(String(localized: "common.action.cancel", comment: "Cancel button label"), role: .cancel) {}
            } message: {
                Text(
                    String(
                        localized: "permission.location.services_required_message",
                        comment: "Alert message explaining why Location Services is required"))
            }
        }
        .listStyle(.sidebar)
        .toolbar {
            secondaryToolbarContent
        }
        .task {
            #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--r1-headless-acceptance") { return }
            #endif
            // Under `xcodebuild test` the app process hosts the unit test
            // bundle, so the real scanner must not start: CoreWLAN and
            // NetworkInfoService are synchronous XPC calls that can stall the
            // test process. Unit tests inject their own stores and fakes.
            if !ProcessInfo.processInfo.isRunningUnderTestHost {
                if EditionAssemblyProvider.configuration.shouldStartObservationRuntime {
                    var welcomedOnThisLaunch = false
                    if !UITestMode.isActive,
                        EditionAssemblyProvider.configuration.onboardingConfiguration.welcomeEnabled
                    {
                        welcomedOnThisLaunch = onboardingCoordinator.claimWelcome(hostID: sceneState.id)
                    }
                    if !welcomedOnThisLaunch && !EditionAppShell.isControlledDemoSession {
                        whatsNewCoordinator.checkForUpdate()
                    }
                    EditionAssemblyProvider.configuration.shellHooks.startLifecycle(viewModel.observationRuntime)
                    if !EditionAppShell.isControlledDemoSession {
                        EditionAssemblyProvider.configuration.guidanceCoordinator.recordAppActive()
                    }
                    presentBadgeBarIfDue()
                    await viewModel.start(requestLocationPermission: permissionGuide == nil)
                    roamingViewModel.handleWiFiPowerStateChange(viewModel.wifiPowerState)
                    if !UITestMode.isActive && !EditionAppShell.isControlledDemoSession {
                        completedPermissionStartup = true
                        await presentPermissionGuideOnStartupIfNeeded()
                    }
                }
                EditionAssemblyProvider.configuration.shellHooks.mainWindowDidFinishStartup(sceneState.id)
            }
            if EditionAssemblyProvider.configuration.shouldStartObservationRuntime {
                updateMCPServer()
            }
        }
        .task(id: scenePhase) {
            if scenePhase == .active {
                await Task.yield()
                presentChristmasThemeInvitationIfEligible()
            }
            let configuration = EditionAssemblyProvider.configuration
            guard configuration.guidanceConfiguration.localMarketingPolicyEnabled else { return }
            while !Task.isCancelled {
                if let hostWindow, hostWindow.isKeyWindow {
                    let eligible =
                        scenePhase == .active
                        && NSApp.isActive
                        && hostWindow.isVisible
                        && !hostWindow.isMiniaturized
                        && hostWindow.attachedSheet == nil
                    configuration.guidanceCoordinator.recordForegroundUsageTick(
                        isEligible: eligible,
                        isOverviewSelected: selectedPage == .overview,
                        hostID: sceneState.id
                    )
                } else if !NSApp.isActive {
                    configuration.guidanceCoordinator.recordForegroundUsageTick(
                        isEligible: false, isOverviewSelected: false, hostID: sceneState.id
                    )
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .sheet(
            isPresented: Binding(
                get: {
                    EditionAssemblyProvider.configuration.shouldStartObservationRuntime
                        && onboardingCoordinator.welcomeHostID == sceneState.id
                },
                set: { isPresented in
                    if !isPresented, onboardingCoordinator.welcomeHostID == sceneState.id {
                        onboardingCoordinator.releaseWelcome(hostID: sceneState.id)
                    }
                }
            ),
            onDismiss: {
                Task { await presentPermissionGuideOnStartupIfNeeded() }
                #if DEBUG && PRO
                presentRequestedDebugPermissionGuide()
                #endif
            }
        ) {
            WelcomeView(
                configuration: EditionAssemblyProvider.configuration.onboardingConfiguration,
                coordinator: onboardingCoordinator,
                hostID: sceneState.id,
                onStart: { route, selection in
                    sceneState.route(to: route)
                    if let selection {
                        secondaryToolbarSelections.setSelection(selection, for: route)
                    }
                },
                onSuccessfulProOpen: {
                    EditionAssemblyProvider.configuration.guidanceCoordinator
                        .recordSuccessfulStoreOpenIfMarketingEnabled()
                }
            )
        }
        .sheet(isPresented: $showsPermissionGuide) {
            if let permissionGuide {
                permissionGuide.sheet(viewModel.locationManager, bleViewModel?.bluetoothPermission)
            }
        }
        #if DEBUG && PRO
            .onChange(of: debugPermissionGuideRequest?.wrappedValue == true, initial: true) { _, _ in
                presentRequestedDebugPermissionGuide()
            }
            .onChange(of: hostWindow) { _, _ in presentRequestedDebugPermissionGuide() }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
                presentRequestedDebugPermissionGuide()
            }
        #endif
        #if DEBUG
            .onChange(of: onboardingCoordinator.debugShowRequested) { _, requested in
                guard requested,
                    onboardingCoordinator.consumeDebugShowRequest(),
                    EditionAssemblyProvider.configuration.onboardingConfiguration.welcomeEnabled,
                    !UITestMode.isActive,
                    !ProcessInfo.processInfo.isRunningUnderTestHost
                else {
                    return
                }
                _ = onboardingCoordinator.claimWelcome(hostID: sceneState.id)
            }
            .onChange(
                of: EditionAssemblyProvider.configuration.guidanceCoordinator.debugBadgeBarRequested
            ) { _, requested in
                guard requested,
                    EditionAssemblyProvider.configuration.guidanceCoordinator
                    .consumeDebugBadgeBarRequest(),
                    !ProcessInfo.processInfo.isRunningUnderTestHost
                else {
                    return
                }
                openBadgeBar()
            }
        #endif
        .onDisappear {
            onboardingCoordinator.releaseWelcome(hostID: sceneState.id)
        }
        .sheet(
            isPresented: Binding(
                get: {
                    EditionAssemblyProvider.configuration.shouldStartObservationRuntime
                        && (whatsNewCoordinator.shouldShowSheet || whatsNewCoordinator.showSheetFromBadge)
                },
                set: { if !$0 { whatsNewCoordinator.dismiss() } }
            )
        ) {
            WhatsNewSheetView(
                coordinator: whatsNewCoordinator,
                onDismiss: {}
            )
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active, !ProcessInfo.processInfo.isRunningUnderTestHost {
                presentChristmasThemeInvitationIfEligible()
                if !EditionAppShell.isControlledDemoSession {
                    EditionAssemblyProvider.configuration.guidanceCoordinator.recordAppActive()
                }
                if EditionAssemblyProvider.configuration.shouldStartObservationRuntime {
                    apRadarViewModel.handleAppActive()
                    Task { await viewModel.handleSceneDidBecomeActive() }
                }
            } else if newPhase == .background {
                // Ordinary `.inactive` (losing focus) must NOT suspend AP
                // Radar: the user may carry the Mac while the window is not
                // focused. Only backgrounding/sleep stops sound, and it stays
                // suspended until the app returns to `.active`.
                apRadarViewModel.handleAppBackground()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            presentChristmasThemeInvitationIfEligible()
        }
        #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: .debugShowChristmasThemeInvitation)) { notification in
                guard let hostWindow,
                    let targetWindow = notification.object as? NSWindow,
                    targetWindow === hostWindow
                else {
                    return
                }
                showsChristmasThemeInvitation = true
            }
        #endif
        .modifier(
            ChristmasThemeInvitationModifier(
                isPresented: $showsChristmasThemeInvitation,
                preferences: christmasThemePreferences
            )
        )
    }

    private func presentChristmasThemeInvitationIfEligible() {
        guard !showsChristmasThemeInvitation,
            !ProcessInfo.processInfo.isRunningUnderTestHost,
            EditionAssemblyProvider.configuration.shouldStartObservationRuntime,
            !EditionAppShell.isControlledDemoSession,
            let hostWindow,
            NSApp.isActive,
            hostWindow.isVisible,
            !hostWindow.isMiniaturized,
            hostWindow.isKeyWindow,
            hostWindow.attachedSheet == nil
        else {
            return
        }

        if christmasThemePreferences.shouldPresentInvitation(
            at: Date(),
            activation: .userInitiatedForeground
        ) {
            showsChristmasThemeInvitation = true
        }
    }
}

private struct ChristmasThemeInvitationModifier: ViewModifier {
    @Binding var isPresented: Bool
    let preferences: ChristmasThemePreferences

    func body(content: Content) -> some View {
        content.overlay {
            if isPresented {
                ZStack {
                    Rectangle()
                        .fill(.black.opacity(0.24))
                        .ignoresSafeArea()
                        .onTapGesture {
                            preferences.resolveInvitation(.keepCurrentTheme)
                            isPresented = false
                        }

                    ChristmasThemeInvitationCard(
                        onSwitch: {
                            preferences.resolveInvitation(.switchToChristmas)
                            isPresented = false
                        },
                        onKeep: {
                            preferences.resolveInvitation(.keepCurrentTheme)
                            isPresented = false
                        }
                    )
                    .shadow(color: .black.opacity(0.28), radius: 24, y: 12)
                }
                .transition(.opacity)
            }
        }
    }
}

private struct ChristmasThemeInvitationCard: View {
    let onSwitch: () -> Void
    let onKeep: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Rectangle()
                    .fill(ChristmasThemePalette.deepEvergreen)
                    .frame(width: 440, height: 160)
                    .overlay {
                        LinearGradient(
                            colors: [.clear, ChristmasThemePalette.deepEvergreen.opacity(0.18)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }

                Image("ChristmasInvitationWreath")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 444, height: 164, alignment: .center)
                    .clipped()
                    .offset(y: 2)
                    .compositingGroup()

                Image(systemName: "wifi")
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(ChristmasThemePalette.gold)
                    .shadow(color: .black.opacity(0.32), radius: 5, x: 0, y: 2)
            }
            .frame(width: 440, height: 160)
            .accessibilityHidden(true)

            VStack(spacing: 16) {
                Text(
                    String(
                        localized: "seasonal.christmas.invitation.title",
                        comment: "Christmas theme invitation title")
                )
                .font(.system(size: 24, weight: .semibold, design: .serif))
                .foregroundStyle(ChristmasThemePalette.deepEvergreen)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

                Text(
                    String(
                        localized: "seasonal.christmas.invitation.message",
                        comment: "Brief explanation of the Christmas theme invitation")
                )
                .font(.body)
                .foregroundStyle(ChristmasThemePalette.deepEvergreen.opacity(0.78))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 360)

                HStack(spacing: 12) {
                    Button(action: onKeep) {
                        Text(
                            String(
                                localized: "seasonal.christmas.invitation.keep",
                                comment: "Keep the current theme from the Christmas invitation")
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                    }
                    .buttonStyle(.bordered)
                    .tint(ChristmasThemePalette.evergreen)
                    .controlSize(.large)

                    Button(action: onSwitch) {
                        Label(
                            String(
                                localized: "seasonal.christmas.invitation.switch",
                                comment: "Choose the Christmas theme from its invitation"),
                            systemImage: "gift.fill"
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ChristmasThemePalette.cranberry)
                    .controlSize(.large)
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .padding(.bottom, 24)
        }
        .frame(width: 440)
        .background(ChristmasThemePalette.card, in: RoundedRectangle(cornerRadius: 22))
        .clipShape(RoundedRectangle(cornerRadius: 22))
    }
}

#if DEBUG
    #Preview("Christmas invitation") {
        ChristmasThemeInvitationCard(onSwitch: {}, onKeep: {})
            .frame(width: 440)
            .background(ChristmasThemePalette.card, in: RoundedRectangle(cornerRadius: 22))
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .padding(24)
            .background(ChristmasThemePalette.snow)
            .preferredColorScheme(.light)
    }
#endif

extension ProcessInfo {
    /// True while the app process hosts a unit test bundle. `xcodebuild test`
    /// sets this environment variable for the injected test host, so app
    /// startup must not begin real scanning or observation in that process.
    fileprivate var isRunningUnderTestHost: Bool {
        environment["XCTestConfigurationFilePath"] != nil
    }
}

private struct WindowAccessor: NSViewRepresentable {
    let defaultSize: CGSize
    let onResolveWindow: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            configure(view.window)
            onResolveWindow(view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            configure(nsView.window)
            onResolveWindow(nsView.window)
        }
    }

    private func configure(_ window: NSWindow?) {
        guard let window else { return }
        window.setFrameAutosaveName("WiFiLensMainWindow")
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .visible
        MainWindowSizing.applyMinimumSize(to: window)

        EditionAssemblyProvider.configuration.shellHooks.configureMainWindow(window)

        guard let visibleFrame = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame else {
            return
        }

        // P0 regression guard:
        // Restored NSWindow frames are not trusted blindly because App Review hit a
        // case where a saved frame + content-driven sizing pushed the main window
        // behind the Dock and broke full-screen transitions. We always normalize
        // against the current screen's visibleFrame before the user sees the window.
        guard
            WindowFramePolicy.shouldNormalizeLiveWindowFrame(
                currentFrame: window.frame,
                screenFrame: window.screen?.frame ?? NSScreen.main?.frame,
                visibleFrame: visibleFrame,
                isFullScreen: window.styleMask.contains(.fullScreen)
            )
        else {
            return
        }

        let normalized = WindowFramePolicy.normalizedFrame(
            restoredFrame: window.frame,
            visibleFrame: visibleFrame,
            defaultSize: defaultSize
        )
        if normalized != window.frame {
            window.setFrame(normalized, display: true)
        }
    }
}

@MainActor
@Observable
final class MainWindowSceneState {
    let id: UUID
    let editionWindowState: AnyObject
    let lanDeviceDiscovery = LANDeviceDiscoveryWindowState()
    var selectedPage: SidebarPage

    init(
        id: UUID = UUID(),
        editionWindowState: AnyObject? = nil,
        selectedPage: SidebarPage? = nil
    ) {
        self.id = id
        self.editionWindowState =
            editionWindowState ?? EditionAssemblyProvider.configuration.shellHooks.makeMainWindowState()
        self.selectedPage = selectedPage ?? EditionAssemblyProvider.configuration.initialMainWindowRoute
    }

    func route(to page: SidebarPage) {
        selectedPage = page
    }
}

struct MainWindowRegistrationClaim {
    fileprivate enum Outcome: Equatable {
        case new
        case existing
        case rejected
    }

    fileprivate let key: ObjectIdentifier?
    fileprivate let registrationID: UUID?
    fileprivate let outcome: Outcome

    var isNewRegistration: Bool { outcome == .new }
    var isExistingRegistration: Bool { outcome == .existing }
    var isRejected: Bool { outcome == .rejected }
}

enum MainWindowRegistrationResult: Equatable {
    case registered
    case alreadyRegistered
    case rejected
    case editionRejected
    case completionRejected

    var isAccepted: Bool {
        self == .registered || self == .alreadyRegistered
    }
}

@MainActor
final class MainWindowLifecycleCoordinator {
    private final class Registration {
        weak var window: NSWindow?
        weak var sceneState: MainWindowSceneState?
        let sceneID: UUID
        let registrationID = UUID()
        let onActivate: @MainActor @Sendable (UUID) -> Void
        let onClose: @MainActor @Sendable (UUID) -> Void
        var observers: [NSObjectProtocol] = []
        var isCommitted = false
        var activationPending = false

        init(
            window: NSWindow,
            sceneState: MainWindowSceneState?,
            sceneID: UUID,
            onActivate: @escaping @MainActor @Sendable (UUID) -> Void,
            onClose: @escaping @MainActor @Sendable (UUID) -> Void
        ) {
            self.window = window
            self.sceneState = sceneState
            self.sceneID = sceneID
            self.onActivate = onActivate
            self.onClose = onClose
        }
    }

    private var registrations: [ObjectIdentifier: Registration] = [:]
    private(set) weak var activeWindow: NSWindow?
    private var openSceneAction: (() -> Void)?
    private var pendingRoute: SidebarPage?
    private var pendingExternalActivation = false
    private let isActiveAtRegistration: @MainActor (NSWindow) -> Bool

    var hasWindows: Bool { !registrations.isEmpty }

    init(
        isActiveAtRegistration: @escaping @MainActor (NSWindow) -> Bool = {
            $0.isKeyWindow || $0.isMainWindow
        }
    ) {
        self.isActiveAtRegistration = isActiveAtRegistration
    }

    func installOpenSceneAction(_ action: @escaping () -> Void) {
        openSceneAction = action
    }

    func claim(
        _ window: NSWindow,
        sceneState: MainWindowSceneState,
        onActivate: @escaping @MainActor @Sendable (UUID) -> Void = { _ in },
        onClose: @escaping @MainActor @Sendable (UUID) -> Void = { _ in }
    ) -> MainWindowRegistrationClaim {
        let key = ObjectIdentifier(window)
        if let existing = registrations[key] {
            guard existing.sceneState === sceneState else {
                return MainWindowRegistrationClaim(
                    key: nil,
                    registrationID: nil,
                    outcome: .rejected
                )
            }
            return MainWindowRegistrationClaim(
                key: key,
                registrationID: existing.registrationID,
                outcome: .existing
            )
        }

        let registration = Registration(
            window: window,
            sceneState: sceneState,
            sceneID: sceneState.id,
            onActivate: onActivate,
            onClose: onClose
        )
        registrations[key] = registration
        installObservers(for: registration, key: key, window: window)
        if isActiveAtRegistration(window) { registration.activationPending = true }
        return MainWindowRegistrationClaim(
            key: key,
            registrationID: registration.registrationID,
            outcome: .new
        )
    }

    @discardableResult
    func complete(_ claim: MainWindowRegistrationClaim) -> Bool {
        guard claim.outcome != .rejected, let key = claim.key,
            let registrationID = claim.registrationID,
            let registration = registrations[key],
            registration.registrationID == registrationID
        else { return false }
        guard !registration.isCommitted else { return true }
        if let route = pendingRoute, let sceneState = registration.sceneState {
            pendingRoute = nil
            sceneState.route(to: route)
        }
        registration.isCommitted = true
        if registration.activationPending, let window = registration.window {
            activateRegistration(for: key, window: window)
        }
        if pendingExternalActivation, let window = registration.window {
            pendingExternalActivation = false
            focus(window)
        }
        return true
    }

    func abort(_ claim: MainWindowRegistrationClaim) {
        guard claim.outcome == .new, let key = claim.key,
            let registrationID = claim.registrationID,
            let registration = registrations[key],
            registration.registrationID == registrationID,
            !registration.isCommitted
        else { return }
        removeRegistration(for: key)
    }

    @discardableResult
    func register(
        _ window: NSWindow,
        sceneState: MainWindowSceneState,
        registerEdition: () -> Bool,
        rollbackEdition: () -> Void,
        onActivate: @escaping @MainActor @Sendable (UUID) -> Void = { _ in },
        onClose: @escaping @MainActor @Sendable (UUID) -> Void = { _ in }
    ) -> MainWindowRegistrationResult {
        let claim = claim(
            window,
            sceneState: sceneState,
            onActivate: onActivate,
            onClose: onClose
        )
        if claim.isRejected { return .rejected }
        if claim.isExistingRegistration {
            return complete(claim) ? .alreadyRegistered : .completionRejected
        }

        guard registerEdition() else {
            abort(claim)
            return .editionRejected
        }
        guard complete(claim) else {
            rollbackEdition()
            abort(claim)
            return .completionRejected
        }
        return .registered
    }

    func routeActiveWindow(to page: SidebarPage) {
        registration(for: activeWindow)?.sceneState?.route(to: page)
    }

    func requestMainWindow(route: SidebarPage?) {
        if let registration = registration(for: activeWindow), let sceneState = registration.sceneState {
            if let route { sceneState.route(to: route) }
            return
        }
        pendingRoute = route
        openSceneAction?()
    }

    /// Shows the main window for a duplicate launch, including an accessory instance with no window.
    func activateMainWindow() {
        if NSApp.activationPolicy() == .accessory {
            NSApp.setActivationPolicy(.regular)
        }
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        NSApp.activate(ignoringOtherApps: true)

        if let window = activeWindow {
            focus(window)
            return
        }

        pendingExternalActivation = true
        requestMainWindow(route: .overview)
    }

    func sceneState(for window: NSWindow) -> MainWindowSceneState? {
        registrations[ObjectIdentifier(window)]?.sceneState
    }

    private func installObservers(for registration: Registration, key: ObjectIdentifier, window: NSWindow) {
        let activate: @MainActor @Sendable () -> Void = { [weak self, weak window] in
            guard let self, let window else { return }
            self.activateRegistration(for: key, window: window)
        }
        registration.observers = [
            NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main
            ) { _ in
                MainActor.assumeIsolated { activate() }
            },
            NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeMainNotification, object: window, queue: .main
            ) { _ in
                MainActor.assumeIsolated { activate() }
            },
            NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.closeRegistration(for: key) }
            },
        ]
    }

    private func activateRegistration(for key: ObjectIdentifier, window: NSWindow) {
        guard let registration = registrations[key] else { return }
        guard registration.isCommitted else {
            registration.activationPending = true
            return
        }
        activeWindow = window
        registration.activationPending = false
        registration.onActivate(registration.sceneID)
    }

    private func focus(_ window: NSWindow) {
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.orderFrontRegardless()
        window.makeMain()
        window.makeKey()
        window.makeKeyAndOrderFront(nil)
    }

    private func closeRegistration(for key: ObjectIdentifier) {
        guard let registration = registrations[key] else { return }
        removeRegistration(for: key)
        if registration.isCommitted {
            registration.onClose(registration.sceneID)
        }
    }

    private func registration(for window: NSWindow?) -> Registration? {
        guard let window else { return nil }
        return registrations[ObjectIdentifier(window)]
    }

    private func removeRegistration(for key: ObjectIdentifier) {
        guard let registration = registrations.removeValue(forKey: key) else { return }
        registration.observers.forEach(NotificationCenter.default.removeObserver)
        if activeWindow === registration.window {
            activeWindow = nil
        }
    }
}

/// Aggregates route visibility for process-shared scanners without owning any
/// per-edition or per-window feature state.
@MainActor
final class MainWindowRouteResourceCoordinator {
    private var routes: [UUID: SidebarPage] = [:]
    private var setSpectrumActive: @MainActor (Bool) -> Void
    private var startBLE: @MainActor () async -> Void
    private var stopBLE: @MainActor () -> Void
    private var bleStartTask: Task<Void, Never>?
    private var spectrumResourceIDs: [ObjectIdentifier] = []
    private var bleResourceID: ObjectIdentifier?

    init(
        setSpectrumActive: @escaping @MainActor (Bool) -> Void = { _ in },
        setBLEActive: @escaping @MainActor (Bool) -> Void = { _ in }
    ) {
        self.setSpectrumActive = setSpectrumActive
        self.startBLE = { setBLEActive(true) }
        self.stopBLE = { setBLEActive(false) }
    }

    func bind(spectrumViewModels: [BandChartViewModel], bleViewModel: BLEViewModel?) {
        let nextSpectrumIDs = spectrumViewModels.map(ObjectIdentifier.init)
        if nextSpectrumIDs != spectrumResourceIDs {
            if !spectrumResourceIDs.isEmpty { setSpectrumActive(false) }
            spectrumResourceIDs = nextSpectrumIDs
            setSpectrumActive = { [spectrumViewModels] active in
                spectrumViewModels.forEach { $0.isViewVisible = active }
            }
            setSpectrumActive(hasSpectrumLease)
        }

        let nextBLEID = bleViewModel.map(ObjectIdentifier.init)
        if nextBLEID != bleResourceID {
            bleStartTask?.cancel()
            bleStartTask = nil
            if bleResourceID != nil { stopBLE() }
            bleResourceID = nextBLEID
            startBLE = { [weak bleViewModel] in
                guard let bleViewModel, !bleViewModel.isScanning else { return }
                await bleViewModel.startScanning()
            }
            stopBLE = { [weak bleViewModel] in
                if bleViewModel?.isScanning == true {
                    bleViewModel?.stopScanning()
                }
            }
            publishBLEState(hasBLELease)
        }
    }

    func register(windowID: UUID, route: SidebarPage) {
        guard routes[windowID] == nil else { return }
        transition(windowID: windowID, to: route)
    }

    func update(windowID: UUID, route: SidebarPage) {
        guard routes[windowID] != nil else { return }
        transition(windowID: windowID, to: route)
    }

    func release(windowID: UUID) {
        guard routes[windowID] != nil else { return }
        let hadSpectrumLease = hasSpectrumLease
        let hadBLELease = hasBLELease
        routes.removeValue(forKey: windowID)
        publishEdges(hadSpectrumLease: hadSpectrumLease, hadBLELease: hadBLELease)
    }

    private func transition(windowID: UUID, to route: SidebarPage) {
        let hadSpectrumLease = hasSpectrumLease
        let hadBLELease = hasBLELease
        routes[windowID] = route
        publishEdges(hadSpectrumLease: hadSpectrumLease, hadBLELease: hadBLELease)
    }

    private func publishEdges(hadSpectrumLease: Bool, hadBLELease: Bool) {
        if hadSpectrumLease != hasSpectrumLease {
            setSpectrumActive(hasSpectrumLease)
        }
        if hadBLELease != hasBLELease {
            publishBLEState(hasBLELease)
        }
    }

    private func publishBLEState(_ isActive: Bool) {
        bleStartTask?.cancel()
        bleStartTask = nil
        guard isActive else {
            stopBLE()
            return
        }

        let resourceID = bleResourceID
        let startBLE = startBLE
        let stopBLE = stopBLE
        bleStartTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled,
                self.hasBLELease,
                self.bleResourceID == resourceID
            else { return }
            await startBLE()
            guard !Task.isCancelled,
                self.hasBLELease,
                self.bleResourceID == resourceID
            else {
                stopBLE()
                return
            }
        }
    }

    private var hasSpectrumLease: Bool {
        routes.values.contains(.spectrum)
    }

    private var hasBLELease: Bool {
        routes.values.contains(.bleScanner)
    }
}

enum MainWindowRouteIntent: Equatable {
    case preserveCurrentPage
    case navigate(SidebarPage)
}

enum MainWindowActivationAction: Equatable {
    case keepCurrentPolicy
    case switchToRegular
    case switchToAccessory
}

enum ResolvedMainWindowFocusIntent: Equatable {
    case noFollowUpFocus
    case focusResolvedWindow
}

enum MainWindowOpenSource: Equatable {
    case app
    case menuBar
}

func routeIntent(for route: SidebarPage?) -> MainWindowRouteIntent {
    guard let route else { return .preserveCurrentPage }
    return .navigate(route)
}

func closeAction(menuBarEnabled: Bool) -> MainWindowActivationAction {
    menuBarEnabled ? .switchToAccessory : .keepCurrentPolicy
}

func reopenAction(menuBarEnabled: Bool, currentPolicy: NSApplication.ActivationPolicy) -> MainWindowActivationAction {
    guard menuBarEnabled, currentPolicy == .accessory else { return .keepCurrentPolicy }
    return .switchToRegular
}

func resolvedWindowFocusIntent(hasExistingMainWindow: Bool) -> ResolvedMainWindowFocusIntent {
    hasExistingMainWindow ? .noFollowUpFocus : .focusResolvedWindow
}

@MainActor
func performApplicationTermination(
    stopRuntime: @MainActor () async -> Void,
    terminateEdition: @MainActor () async -> Void
) async -> Bool {
    await stopRuntime()
    guard !Task.isCancelled else { return false }
    await terminateEdition()
    return true
}

@MainActor
final class ApplicationTerminationCoordinator: NSObject, NSApplicationDelegate {
    typealias TerminationStep = @MainActor () async -> Void
    typealias DeadlineWait = @MainActor (Duration) async throws -> Void

    static let defaultTerminationDeadline: Duration = .seconds(3)

    private var stopRuntime: TerminationStep = {}
    private var terminateEdition: TerminationStep = {}
    private let terminationDeadline: Duration
    private let waitForDeadline: DeadlineWait
    private let reply: @MainActor (Bool) -> Void
    private var terminationTask: Task<Void, Never>?
    private var deadlineTask: Task<Void, Never>?
    private var hasReplied = false
    private var externalActivationHandler: (@MainActor () -> Void)?
    private var externalActivationObserver: NSObjectProtocol?

    override convenience init() {
        self.init(
            terminationDeadline: Self.defaultTerminationDeadline,
            reply: { NSApp.reply(toApplicationShouldTerminate: $0) }
        )
    }

    init(
        terminationDeadline: Duration = defaultTerminationDeadline,
        waitForDeadline: @escaping DeadlineWait = { duration in
            try await Task.sleep(for: duration)
        },
        reply: @escaping @MainActor (Bool) -> Void
    ) {
        self.terminationDeadline = terminationDeadline
        self.waitForDeadline = waitForDeadline
        self.reply = reply
        super.init()
    }

    func configure(
        stopRuntime: @escaping TerminationStep,
        terminateEdition: @escaping TerminationStep
    ) {
        guard terminationTask == nil, !hasReplied else { return }
        self.stopRuntime = stopRuntime
        self.terminateEdition = terminateEdition
    }

    func configureExternalActivation(handler: @escaping @MainActor () -> Void) {
        guard externalActivationObserver == nil, let bundleIdentifier = Bundle.main.bundleIdentifier else { return }
        externalActivationHandler = handler
        externalActivationObserver = DistributedNotificationCenter.default().addObserver(
            forName: mainWindowActivationNotification(for: bundleIdentifier),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.externalActivationHandler?()
            }
        }
    }

    func requestTermination() -> NSApplication.TerminateReply {
        guard terminationTask == nil, !hasReplied else { return .terminateLater }
        let stopRuntime = stopRuntime
        let terminateEdition = terminateEdition
        let waitForDeadline = waitForDeadline
        terminationTask = Task { @MainActor [weak self] in
            let completed = await performApplicationTermination(
                stopRuntime: stopRuntime,
                terminateEdition: terminateEdition
            )
            guard completed else { return }
            self?.finishTermination(cancelOperation: false)
        }
        deadlineTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await waitForDeadline(terminationDeadline)
            } catch {
                return
            }
            finishTermination(cancelOperation: true)
        }
        return .terminateLater
    }

    private func finishTermination(cancelOperation: Bool) {
        guard !hasReplied else { return }
        hasReplied = true
        if cancelOperation {
            terminationTask?.cancel()
        } else {
            deadlineTask?.cancel()
        }
        reply(true)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        requestTermination()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        sender.activationPolicy() != .accessory
    }
}

@MainActor
@Observable
private final class AppRuntime {
    let viewModel: ScannerViewModel
    let macVendorDatabaseManager: MACVendorDatabaseManager
    let macVendorDatabaseSummary: MACVendorBundledDatabaseSummary?
    let roamingViewModel: RoamingTestViewModel
    let apRadarViewModel: APRadarViewModel
    var bleViewModel: BLEViewModel?
    let onboardingCoordinator: OnboardingCoordinator
    let whatsNewCoordinator = WhatsNewCoordinator.shared
    let sparkleUpdater: SparkleUpdater
    var showCrashLog = false
    var crashLogText = ""

    init(database: MACVendorBundledDatabase?) {
        let configuration = EditionAssemblyProvider.configuration
        let onboardingCoordinator = EditionAssemblyProvider.onboardingCoordinator
        if !UITestMode.isActive,
            !EditionAppShell.isControlledDemoSession,
            !ProcessInfo.processInfo.isRunningUnderTestHost
        {
            // Existing-install detection must precede Sparkle's first write.
            onboardingCoordinator.migrateExistingInstallationIfNeeded()
        }
        self.onboardingCoordinator = onboardingCoordinator
        sparkleUpdater = SparkleUpdater()

        let vendorResolver = MACVendorResolver(database: database)
        let databaseSummary = database?.summary
        macVendorDatabaseSummary = databaseSummary
        let observationRuntime = configuration.shellHooks.makeObservationRuntime(WiFiObservationStore.shared)
        let supportsLANInventory = configuration.capabilities.contains(.customLANDiscovery)
            && !EditionAppShell.isControlledDemoSession && !UITestMode.isActive
        let scannerViewModel = ScannerViewModel(
            observationRuntime: observationRuntime,
            vendorResolver: vendorResolver,
            requiresLiveWiFiAuthorization: configuration.requiresLiveWiFiAuthorization,
            supportsLANInventory: supportsLANInventory
        )
        viewModel = scannerViewModel
        roamingViewModel = configuration.shellHooks.makeRoamingViewModel(scannerViewModel)
        apRadarViewModel = APRadarViewModel(observationRuntime: observationRuntime)
        macVendorDatabaseManager = MACVendorDatabaseManager(
            resolver: vendorResolver,
            service: MACVendorDatabaseService(),
            initialAvailability: databaseSummary.map { .installed($0.legacyDatabaseSummary) } ?? .notInstalled
        )
        let bleOn =
            UserDefaults.standard.bool(forKey: "bleEnabled")
            && configuration.shouldStartObservationRuntime
            && !EditionAppShell.isControlledDemoSession
            && !UITestMode.isActive
        bleViewModel = bleOn ? BLEViewModel() : nil

        AppLogger.bootstrap()
        if let log = EditionAppShell.startProductDiagnostics() {
            crashLogText = log
            showCrashLog = true
        }
    }
}

@MainActor
@Observable
private final class AppStartupCoordinator {
    private(set) var runtime: AppRuntime?
    private(set) var failure: String?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var isTerminating = false

    func start() {
        guard runtime == nil, task == nil, !isTerminating else { return }
        failure = nil
        task = Task {
            defer { task = nil }
            do {
                let configuration = EditionAssemblyProvider.configuration
                if !ProcessInfo.processInfo.isRunningUnderTestHost {
                    try await configuration.shellHooks.prepareForStartup()
                }
                let database = await Self.loadVendorDatabase()
                try Task.checkCancellation()
                guard !isTerminating else { return }
                let runtime = AppRuntime(database: database)
                self.runtime = runtime
                #if DEBUG
                    let arguments = ProcessInfo.processInfo.arguments
                    let isHeadless =
                        arguments.contains("--r1-headless-acceptance")
                        || arguments.contains("--r1-location-authorization-check")
                    if isHeadless {
                        configuration.shellHooks.startLifecycle(runtime.viewModel.observationRuntime)
                    }
                #else
                    let isHeadless = false
                #endif
                AppLogger.app.info("WiFi Lens launched\(UITestMode.isActive ? " (UI test mode)" : "")")
                if configuration.shouldStartObservationRuntime,
                    !EditionAppShell.isControlledDemoSession,
                    !UITestMode.isActive,
                    !ProcessInfo.processInfo.isRunningUnderTestHost,
                    !isHeadless
                {
                    Task { await WiFiLinkStateCenter.shared.start() }
                }
            } catch is CancellationError {
                return
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    @concurrent
    nonisolated private static func loadVendorDatabase() async -> MACVendorBundledDatabase? {
        MACVendorBundledDatabase.load()
    }

    func stopForTermination() async {
        isTerminating = true
        task?.cancel()
        await task?.value
        if let runtime { await runtime.viewModel.stopForTermination() }
    }
}

private struct OverviewStartupSkeleton: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false

    private var fill: Color { Color.primary.opacity(0.045) }
    private var innerFill: Color { Color.primary.opacity(0.055) }

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(red: 0.10, green: 0.12, blue: 0.20), .clear]
                    : [Color(red: 0.94, green: 0.95, blue: 0.98), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 360)
            .frame(maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 16) {
                    Circle()
                        .fill(fill)
                        .frame(width: 240, height: 240)

                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(fill)
                        .frame(height: 96)
                        .overlay(alignment: .leading) {
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(innerFill)
                                    .frame(width: 28, height: 28)
                                VStack(alignment: .leading, spacing: 8) {
                                    Capsule().fill(innerFill).frame(width: 120, height: 12)
                                    Capsule().fill(innerFill.opacity(0.7)).frame(width: 190, height: 8)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 18)
                        }

                    HStack(spacing: 12) {
                        ForEach(0..<3, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(fill)
                                .frame(height: 96)
                                .overlay {
                                    VStack(spacing: 10) {
                                        Circle().fill(innerFill).frame(width: 22, height: 22)
                                        Capsule().fill(innerFill).frame(width: 54, height: 8)
                                    }
                                }
                        }
                    }

                    ForEach(0..<2, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(fill)
                            .frame(height: 68)
                            .overlay(alignment: .leading) {
                                HStack(spacing: 12) {
                                    Circle().fill(innerFill).frame(width: 24, height: 24)
                                    VStack(alignment: .leading, spacing: 7) {
                                        Capsule().fill(innerFill).frame(width: 150, height: 10)
                                        Capsule().fill(innerFill.opacity(0.7)).frame(width: 240, height: 8)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 18)
                            }
                    }
                }
                .padding(16)
                .padding(.top, 24)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
                .opacity(isPulsing ? 1 : 0.72)
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            isPulsing = true
        }
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 1.2).repeatForever(autoreverses: true),
            value: isPulsing
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            String(
                localized: "startup.preparing.title",
                comment: "App startup progress message while preparing Wi-Fi tools")
        )
        .accessibilityIdentifier("startup-preparing")
    }
}

private struct MainWindowLaunchView<Content: View>: View {
    let startup: AppStartupCoordinator
    let installMainWindowOpenAction: (@escaping () -> Void) -> Void
    let registerMainWindow: @MainActor (NSWindow?, MainWindowSceneState) -> Void
    let updateMainWindowRoute: @MainActor (UUID, SidebarPage) -> Void
    @ViewBuilder let content: (AppRuntime, MainWindowSceneState, NSWindow?) -> Content

    @Environment(\.openWindow) private var openWindow
    @State private var sceneState = MainWindowSceneState()
    @State private var hostWindow: NSWindow?
    @State private var sidebarVisibility =
        EditionAppShell.shouldStartWithCollapsedSidebar
        ? NavigationSplitViewVisibility.detailOnly : .automatic

    var body: some View {
        Group {
            if let runtime = startup.runtime {
                content(runtime, sceneState, hostWindow)
            } else {
                NavigationSplitView(columnVisibility: $sidebarVisibility) {
                    SidebarView(
                        selectedPage: $sceneState.selectedPage,
                        isWiFiAvailable: true,
                        configuration: EditionAssemblyProvider.configuration,
                        isUITestMode: UITestMode.isActive
                    )
                    .navigationSplitViewColumnWidth(min: 160, ideal: 180)
                    .allowsHitTesting(false)
                } detail: {
                    if let failure = startup.failure {
                        ContentUnavailableView {
                            Label(
                                String(localized: "startup.failure.title", comment: "App startup failure title"),
                                systemImage: "exclamationmark.triangle"
                            )
                        } description: {
                            Text(failure).textSelection(.enabled)
                        } actions: {
                            Button(String(localized: "common.action.retry", comment: "Retry a failed operation")) {
                                startup.start()
                            }
                            .keyboardShortcut(.defaultAction)
                            Button(String(localized: "common.action.quit", comment: "Quit the application")) {
                                NSApp.terminate(nil)
                            }
                        }
                        .accessibilityIdentifier("startup-failure")
                    } else {
                        OverviewStartupSkeleton()
                    }
                }
                .listStyle(.sidebar)
                .navigationTitle("")
            }
        }
        .mainWindowMinimumSize()
        .background(
            WindowAccessor(
                defaultSize: MainWindowSizing.defaultSize,
                onResolveWindow: { window in
                    hostWindow = window
                    registerMainWindow(window, sceneState)
                }
            )
        )
        .onChange(of: sceneState.selectedPage) { _, page in
            updateMainWindowRoute(sceneState.id, page)
        }
        .task {
            installMainWindowOpenAction { openWindow(id: WiFiLensApp.mainWindowSceneID) }
            startup.start()
        }
    }
}

private func mainWindowActivationNotification(for bundleIdentifier: String) -> Notification.Name {
    Notification.Name("\(bundleIdentifier).main-window.activation")
}

@main
private enum WiFiLensAppEntry {
    @MainActor
    static func main() {
        do {
            guard let bundleIdentifier = Bundle.main.bundleIdentifier,
                let supportDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
                    .first
            else {
                throw NSError(
                    domain: NSCocoaErrorDomain,
                    code: NSFileNoSuchFileError,
                    userInfo: [
                        NSLocalizedDescriptionKey: String(
                            localized: "startup.instance.unavailable",
                            comment: "Unable to find the application identity or support directory")
                    ]
                )
            }

            let current = NSRunningApplication.current
            let isTestHost = ProcessInfo.processInfo.isRunningUnderTestHost
            let activationNotification = mainWindowActivationNotification(for: bundleIdentifier)

            // Older versions do not hold the lock; reject a previously launched instance as well.
            if !isTestHost {
                let existing = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
                    .first { application in
                        guard application.processIdentifier != current.processIdentifier, !application.isTerminated
                        else {
                            return false
                        }
                        guard let otherDate = application.launchDate, let currentDate = current.launchDate else {
                            return true
                        }
                        return otherDate < currentDate
                            || (otherDate == currentDate && application.processIdentifier < current.processIdentifier)
                    }
                if let existing {
                    DistributedNotificationCenter.default().post(name: activationNotification, object: nil)
                    _ = existing.activate()
                    return
                }
            }

            // Hosted unit tests run inside the app bundle but must not block a running app.
            let instanceKind = isTestHost ? "test-host" : "main"
            let lockURL = supportDirectory.appendingPathComponent(
                ".\(bundleIdentifier).\(instanceKind)-instance.lock"
            )
            guard let lock = try ApplicationInstanceLock(at: lockURL) else {
                if !isTestHost {
                    DistributedNotificationCenter.default().post(name: activationNotification, object: nil)
                    let existing = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
                        .first { $0.processIdentifier != current.processIdentifier && !$0.isTerminated }
                    _ = existing?.activate()
                }
                return
            }
            // SwiftUI's main loop returns only when the application finishes.
            withExtendedLifetime(lock) {
                WiFiLensApp.main()
            }
        } catch {
            let application = NSApplication.shared
            application.setActivationPolicy(.regular)
            _ = NSRunningApplication.current.activate()
            let alert = NSAlert(error: error)
            alert.messageText = String(localized: "startup.failure.title", comment: "App startup failure title")
            alert.runModal()
            exit(EXIT_FAILURE)
        }
    }
}

struct WiFiLensApp: App {
    static let mainWindowSceneID = "WiFiLensMainWindowScene"

    @NSApplicationDelegateAdaptor(ApplicationTerminationCoordinator.self)
    private var terminationCoordinator
    @State private var startup: AppStartupCoordinator
    @State private var mainWindowLifecycle: MainWindowLifecycleCoordinator
    @State private var routeResources = MainWindowRouteResourceCoordinator()
    @State private var pendingResolvedMainWindowFocus = false
    #if DEBUG && PRO
    @State private var debugPermissionGuideRequested = false
    #endif
    @AppStorage("mcpEnabled") private var mcpEnabled: Bool = false
    @AppStorage("mcpPort") private var mcpPort: Int = AppEnvironment.current.defaultMCPPort
    @State private var mcpLifecycleTask: Task<Void, Never>? = nil
    @AppStorage("appearance") private var appearance: String = "system"
    @AppStorage("bleEnabled") private var bleEnabled: Bool = false
    @AppStorage("menuBarEnabled") private var menuBarEnabled: Bool = true

    /// UI tests launch the app with `-ApplePersistenceIgnoreState YES` as a
    /// launch argument to disable window state restoration.
    init() {
        if EditionAppShell.opensMainWindowAtLaunch {
            // Controlled Capture sessions need a fresh main window even when
            // this local-only host previously saved a no-window state.
            UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])
        }

        let startup = AppStartupCoordinator()
        _startup = State(initialValue: startup)
        let lifecycle = MainWindowLifecycleCoordinator()
        _mainWindowLifecycle = State(initialValue: lifecycle)
        terminationCoordinator.configure(
            stopRuntime: { await startup.stopForTermination() },
            terminateEdition: { await EditionAssemblyProvider.configuration.shellHooks.prepareForTermination() }
        )
        terminationCoordinator.configureExternalActivation {
            lifecycle.activateMainWindow()
        }
        #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("--r1-headless-acceptance")
                || arguments.contains("--r1-location-authorization-check")
            {
                startup.start()
            }
        #endif
    }

    var body: some Scene {
        // Single-window policy: `Window`, not `WindowGroup`, so macOS never offers
        // File ▸ New Window. A second main window would give the user two
        // independent scan views over the shared app-level view models. Window
        // ownership in the guidance state still matters across close and reopen,
        // because a reopened window registers a fresh scene id.
        Window(AppEnvironment.current.displayName, id: Self.mainWindowSceneID) { mainWindowContent }
            // Keep a default launch size only. The app window must remain a normal
            // resizable macOS window; do not add `.windowResizability(.contentSize)`.
            .defaultSize(
                width: MainWindowSizing.defaultSize.width,
                height: MainWindowSizing.defaultSize.height
            )
            .onChange(of: appearance) { _, newValue in
                guard let app = NSApp else { return }
                let target: NSAppearance?
                switch newValue {
                case "light": target = NSAppearance(named: .aqua)
                case "dark": target = NSAppearance(named: .darkAqua)
                default:
                    let name = app.effectiveAppearance.name
                    target =
                        name == .darkAqua || name == .vibrantDark
                        ? NSAppearance(named: .darkAqua)
                        : NSAppearance(named: .aqua)
                }
                guard let target else { return }
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.4
                    ctx.allowsImplicitAnimation = true
                    for window in app.windows {
                        window.animator().appearance = target
                    }
                }
            }
            .onChange(of: bleEnabled) { _, enabled in
                guard let runtime = startup.runtime,
                    EditionAssemblyProvider.configuration.shouldStartObservationRuntime,
                    !EditionAppShell.isControlledDemoSession
                else { return }
                if enabled {
                    runtime.bleViewModel = BLEViewModel()
                } else {
                    runtime.bleViewModel?.stopScanning()
                    runtime.bleViewModel = nil
                }
                routeResources.bind(
                    spectrumViewModels: runtime.viewModel.allBandViewModels,
                    bleViewModel: runtime.bleViewModel
                )
            }
            .onChange(of: mcpEnabled) { _, enabled in
                if EditionAssemblyProvider.configuration.shouldStartObservationRuntime { updateMCPServer() }
            }
            .onChange(of: mcpPort) { _, _ in
                if EditionAssemblyProvider.configuration.shouldStartObservationRuntime, mcpEnabled { updateMCPServer() }
            }
            .commands {
                CommandGroup(before: .toolbar) {
                    Button(String(localized: "nav.overview", comment: "Navigate to Overview page")) {
                        showMainWindow(route: .overview)
                    }
                    .keyboardShortcut("1", modifiers: .command)

                    Button(String(localized: "nav.spectrum", comment: "Navigate to Spectrum page")) {
                        showMainWindow(route: .spectrum)
                    }
                    .keyboardShortcut("2", modifiers: .command)

                    Button(String(localized: "nav.channels", comment: "Navigate to Channels page")) {
                        showMainWindow(route: .channels)
                    }
                    .keyboardShortcut("3", modifiers: .command)

                    Button(String(localized: "nav.interfaces", comment: "Navigate to Interfaces page")) {
                        showMainWindow(route: .interfaces)
                    }
                    .keyboardShortcut("4", modifiers: .command)

                    Button(String(localized: "nav.roaming_test", comment: "Navigate to Roaming page")) {
                        showMainWindow(route: .roaming)
                    }
                    .keyboardShortcut("5", modifiers: .command)

                    Button(String(localized: "nav.ble_scanner", comment: "Navigate to BLE Scanner page")) {
                        showMainWindow(route: .bleScanner)
                    }
                    .keyboardShortcut("6", modifiers: .command)

                    Button(String(localized: "nav.timeline", comment: "Navigate to Timeline page")) {
                        showMainWindow(route: .timeline)
                    }
                    .keyboardShortcut("7", modifiers: .command)
                }

                CommandGroup(after: .toolbar) {
                    Menu(String(localized: "common.action.export", comment: "Export menu item or button")) {
                        Button(
                            String(
                                localized: "export.snapshot_image", comment: "Export chart snapshot as single PNG image"
                            )
                        ) {
                            exportSnapshotImage()
                        }
                        .keyboardShortcut("e", modifiers: [.command, .shift])

                        switch EditionAssemblyProvider.configuration.markdownExportCommandContribution {
                        case .available(let export):
                            Button(
                                String(
                                    localized: "export.snapshot_markdown",
                                    comment: "Export as self-contained Markdown report")
                            ) {
                                if let viewModel = startup.runtime?.viewModel { export(viewModel) }
                            }
                            .keyboardShortcut("m", modifiers: [.command, .shift])
                        case .lockedPreview:
                            Button {
                            } label: {
                                Label {
                                    Text(
                                        String(
                                            localized: "export.snapshot_markdown", comment: "Export as Markdown report")
                                    )
                                } icon: {
                                    Image(systemName: "lock.fill")
                                        .foregroundStyle(.yellow)
                                }
                            }
                            .disabled(true)
                            .help(
                                String(
                                    localized: "pro.markdown.unavailable",
                                    comment: "Tooltip for unavailable Markdown export"))
                        }

                        Divider()

                        ForEach(startup.runtime?.viewModel.bandViewModels ?? [], id: \.band.id) { vm in
                            Button(
                                String(
                                    format: String(
                                        localized: "spectrum.export.csv_fmt",
                                        comment: "CSV export menu item with band name"), vm.band.displayName)
                            ) {
                                exportCSV(for: vm)
                            }
                        }
                    }
                    .disabled(startup.runtime?.viewModel.bandViewModels.isEmpty ?? true)
                }

                CommandGroup(replacing: .appSettings) {
                    Button {
                        showMainWindow(route: .settings)
                    } label: {
                        Label(
                            String(localized: "common.action.settings", comment: "Settings button or menu item"),
                            systemImage: "gearshape")
                    }
                    .keyboardShortcut(",", modifiers: .command)
                }

                #if OSS
                    CommandGroup(after: .appInfo) {
                        Button(
                            String(localized: "common.action.check_for_updates", comment: "Check for updates menu item")
                        ) {
                            startup.runtime?.sparkleUpdater.checkForUpdates()
                        }
                    }
                #endif

                #if DEBUG
                    #if PRO
                        EditionAppShell.debugCommands(
                            showMainWindow: { showMainWindow(route: $0) },
                            showChristmasThemeInvitation: {
                                openMainWindow()
                                guard let mainWindow = mainWindowLifecycle.activeWindow else { return }
                                NotificationCenter.default.post(
                                    name: .debugShowChristmasThemeInvitation,
                                    object: mainWindow
                                )
                            },
                            showPermissionGuide: {
                                openMainWindow()
                                debugPermissionGuideRequested = true
                            }
                        )
                    #else
                        EditionAppShell.debugCommands(
                            showMainWindow: { showMainWindow(route: $0) },
                            showChristmasThemeInvitation: {
                                openMainWindow()
                                guard let mainWindow = mainWindowLifecycle.activeWindow else { return }
                                NotificationCenter.default.post(
                                    name: .debugShowChristmasThemeInvitation,
                                    object: mainWindow
                                )
                            }
                        )
                    #endif
                #endif

            }

        EditionAppShell.menuBarScene(
            openMainWindow: { route in showMainWindow(route: route, source: .menuBar) },
            terminate: { NSApp.terminate(nil) }
        )
    }

    private var mainWindowContent: some View {
        MainWindowLaunchView(
            startup: startup,
            installMainWindowOpenAction: mainWindowLifecycle.installOpenSceneAction,
            registerMainWindow: registerMainWindow,
            updateMainWindowRoute: { windowID, route in
                routeResources.update(windowID: windowID, route: route)
            }
        ) { runtime, sceneState, hostWindow in
            @Bindable var runtime = runtime
            AppRootView(
                viewModel: runtime.viewModel,
                macVendorDatabaseManager: runtime.macVendorDatabaseManager,
                macVendorDatabaseSummary: runtime.macVendorDatabaseSummary,
                roamingViewModel: runtime.roamingViewModel,
                apRadarViewModel: runtime.apRadarViewModel,
                bleViewModel: runtime.bleViewModel,
                showCrashLog: $runtime.showCrashLog,
                crashLogText: $runtime.crashLogText,
                onboardingCoordinator: runtime.onboardingCoordinator,
                whatsNewCoordinator: runtime.whatsNewCoordinator,
                sparkleUpdater: runtime.sparkleUpdater,
                updateMCPServer: updateMCPServer,
                sceneState: sceneState,
                hostWindow: hostWindow
            )
            #if DEBUG && PRO
                .environment(\.debugPermissionGuideRequest, $debugPermissionGuideRequested)
            #endif
        }
        .environment(\.wiFiLensAppearanceTheme, WiFiLensAppearanceTheme(rawValue: appearance) ?? .system)
        .environment(
            \.wiFiLensAccentColor,
            appearance == WiFiLensAppearanceTheme.christmas.rawValue ? ChristmasThemePalette.accent : .accentColor
        )
        .preferredColorScheme(colorScheme)
        .tint(
            appearance == WiFiLensAppearanceTheme.christmas.rawValue
                ? ChristmasThemePalette.accent
                : nil
        )
        .background(
            appearance == WiFiLensAppearanceTheme.christmas.rawValue
                ? ChristmasThemePalette.snow
                : Color.clear
        )
    }

    private var colorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        case WiFiLensAppearanceTheme.christmas.rawValue: return .light
        default: return systemColorScheme
        }
    }

    private var systemColorScheme: ColorScheme? {
        // SwiftUI may resolve the window's appearance before AppKit has an application.
        guard let app = NSApp else { return nil }
        let name = app.effectiveAppearance.name
        if name == .darkAqua || name == .vibrantDark || name == .accessibilityHighContrastDarkAqua
            || name == .accessibilityHighContrastVibrantDark
        {
            return .dark
        }
        return .light
    }

    private var menuBarWindowManagementEnabled: Bool {
        EditionAssemblyProvider.configuration.menuBarWindowManagementEnabled && menuBarEnabled
    }

    @MainActor
    private func showMainWindow(route: SidebarPage? = nil, source: MainWindowOpenSource = .app) {
        if source == .menuBar {
            dismissTransientMenuBarWindowIfNeeded()
            Task { @MainActor in
                await Task.yield()
                openMainWindow(route: route)
            }
            return
        }

        openMainWindow(route: route)
    }

    @MainActor
    private func openMainWindow(route: SidebarPage? = nil) {
        switch reopenAction(menuBarEnabled: menuBarWindowManagementEnabled, currentPolicy: NSApp.activationPolicy()) {
        case .switchToRegular:
            NSApp.setActivationPolicy(.regular)
        case .keepCurrentPolicy, .switchToAccessory:
            break
        }

        let hasExistingMainWindow = mainWindowLifecycle.hasWindows
        pendingResolvedMainWindowFocus =
            (resolvedWindowFocusIntent(hasExistingMainWindow: hasExistingMainWindow) == .focusResolvedWindow)

        NSApp.activate(ignoringOtherApps: true)

        if let mainWindow = mainWindowLifecycle.activeWindow {
            if let route {
                mainWindowLifecycle.routeActiveWindow(to: route)
            }
            bringMainWindowToFront(mainWindow)
            return
        }

        mainWindowLifecycle.requestMainWindow(route: route)
    }

    @MainActor
    private func dismissTransientMenuBarWindowIfNeeded() {
        guard let keyWindow = NSApp.keyWindow else { return }
        guard keyWindow !== mainWindowLifecycle.activeWindow else { return }
        keyWindow.close()
    }

    @MainActor
    private func registerMainWindow(_ window: NSWindow?, sceneState: MainWindowSceneState) {
        guard let window else { return }

        if let runtime = startup.runtime, EditionAssemblyProvider.configuration.shouldStartObservationRuntime {
            routeResources.bind(
                spectrumViewModels: runtime.viewModel.allBandViewModels,
                bleViewModel: runtime.bleViewModel
            )
        }

        let registration = mainWindowLifecycle.register(
            window,
            sceneState: sceneState,
            registerEdition: {
                routeResources.register(windowID: sceneState.id, route: sceneState.selectedPage)
                guard
                    EditionAssemblyProvider.configuration.shellHooks.registerMainWindowState(
                        sceneState.editionWindowState,
                        sceneState.id
                    )
                else {
                    routeResources.release(windowID: sceneState.id)
                    return false
                }
                return true
            },
            rollbackEdition: {
                routeResources.release(windowID: sceneState.id)
                EditionAssemblyProvider.configuration.shellHooks.unregisterMainWindowState(
                    sceneState.editionWindowState,
                    sceneState.id
                )
            },
            onActivate: { windowID in
                EditionAssemblyProvider.configuration.guidanceCoordinator
                    .endInvitationOwnedByOtherHost(activeHostID: windowID)
                EditionAssemblyProvider.configuration.shellHooks.mainWindowDidBecomeActive(windowID)
            },
            onClose: { windowID in
                startup.runtime?.viewModel.unregisterMCPInventory(sceneState.lanDeviceDiscovery)
                sceneState.lanDeviceDiscovery.endWindowSession()
                EditionAssemblyProvider.configuration.guidanceCoordinator.closeInvitationHost(forHostID: windowID)
                routeResources.release(windowID: windowID)
                EditionAssemblyProvider.configuration.shellHooks.mainWindowWillClose(windowID)
                handleMainWindowWillClose()
            }
        )
        guard registration.isAccepted else { return }
        if EditionAssemblyProvider.configuration.capabilities.contains(.customLANDiscovery),
            !EditionAppShell.isControlledDemoSession, !UITestMode.isActive {
            startup.runtime?.viewModel.registerMCPInventory(sceneState.lanDeviceDiscovery)
        }

        guard pendingResolvedMainWindowFocus else { return }

        pendingResolvedMainWindowFocus = false
        bringMainWindowToFront(window)
    }

    @MainActor
    private func bringMainWindowToFront(_ window: NSWindow) {
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        NSApp.activate(ignoringOtherApps: true)
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.orderFrontRegardless()
        window.makeMain()
        window.makeKey()
        window.makeKeyAndOrderFront(nil)
    }

    @MainActor
    private func handleMainWindowWillClose() {
        pendingResolvedMainWindowFocus = false

        guard !mainWindowLifecycle.hasWindows else { return }
        switch closeAction(menuBarEnabled: menuBarWindowManagementEnabled) {
        case .switchToAccessory:
            NSApp.setActivationPolicy(.accessory)
        case .keepCurrentPolicy, .switchToRegular:
            break
        }
    }

    @MainActor
    private func updateMCPServer() {
        guard let viewModel = startup.runtime?.viewModel else { return }
        // Serialize stop→start on a single lifecycle task so only one start() is
        // ever in flight: NWListener releases its port asynchronously, so rapid
        // setting toggles must not race a fresh start against a pending stop.
        mcpLifecycleTask?.cancel()
        let previous = mcpLifecycleTask
        mcpLifecycleTask = Task { @MainActor in
            if let previous {
                // Wait for the superseded chain to fully unwind before touching
                // the server. result never throws, so a cancelled predecessor is
                // still awaited to completion.
                _ = await previous.result
            }
            guard !Task.isCancelled else { return }
            viewModel.stopMCPServer()
            guard mcpEnabled else { return }
            guard !Task.isCancelled else { return }
            do {
                try await viewModel.startMCPServer(port: UInt16(mcpPort))
            } catch is CancellationError {
                // Superseded by a newer lifecycle request while starting.
            } catch {
                AppLogger.mcp.error("MCP server failed to start: \(error)")
            }
        }
    }

    @MainActor
    private func exportSnapshotImage() {
        guard let viewModel = startup.runtime?.viewModel else { return }
        let ownerWindowID = mainWindowLifecycle.activeWindow.flatMap {
            mainWindowLifecycle.sceneState(for: $0)?.id
        }
        ExportService.exportImage(
            viewModel: viewModel,
            configuration: EditionAssemblyProvider.configuration,
            invitationOwnerWindowID: ownerWindowID
        )
    }

    @MainActor
    private func exportCSV(for vm: BandChartViewModel) {
        let ts = ISO8601DateFormatter().string(from: Date())
        var csv = "timestamp,band,channel,rssi,ssid,bssid,phy_mode,channel_width,k,r,v,hidden_ssid\n"
        for s in vm.displayedSeriesData {
            let escaped = s.ssid.replacingOccurrences(of: "\"", with: "\"\"")
            csv += "\(ts),\(vm.band.displayName),\(s.channel),\(s.rssi),\"\(escaped)\",\(s.bssid),"
            csv += "\(s.phyMode),\(s.channelWidth),"
            csv += "\(s.supportsK),\(s.supportsR),\(s.supportsV),"
            csv += "\(s.isHiddenSSID)\n"
        }
        guard let data = csv.data(using: .utf8) else { return }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue =
            "\(vm.band.displayName.lowercased().replacingOccurrences(of: " ", with: "-"))_wifi.csv"
        panel.begin { response in
            if response == .OK, let url = panel.url {
                try? data.write(to: url)
            }
        }
    }
}

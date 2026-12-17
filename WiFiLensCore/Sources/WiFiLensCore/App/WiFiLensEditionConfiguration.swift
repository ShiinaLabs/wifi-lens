import AppKit
import SwiftUI

public enum WiFiLensEditionIdentity: String, Sendable {
    case openSource
    case pro
}

public enum WiFiLensEditionCapability: String, Hashable, Sendable {
    case timeline
    case analysis
    case wifiCalling
    case ble
    case markdownExport
    case menuBar
    case customLANDiscovery
}

public enum ExportSuccessPresentation: Equatable, Sendable {
    case banner
    case preserveExisting
}

public enum MarkdownExportCommandContribution {
    case available(@MainActor (ScannerViewModel) -> Void)
    case lockedPreview
}

public struct EditionCompositionContext {
    public let mainWindowID: UUID
    public let mainWindow: NSWindow?
    public let mainWindowState: AnyObject
    public let scannerViewModel: ScannerViewModel
    public let macVendorDatabaseManager: MACVendorDatabaseManager
    public let isMACVendorDatabaseAvailable: Bool
    public let selectedPage: Binding<SidebarPage>
    public let secondaryToolbarSelections: Binding<SecondaryToolbarSelections>
    public let bleEnabled: Binding<Bool>
    public let openMainWindow: (SidebarPage?) -> Void

    public init(
        mainWindowID: UUID,
        mainWindow: NSWindow? = nil,
        mainWindowState: AnyObject,
        scannerViewModel: ScannerViewModel,
        macVendorDatabaseManager: MACVendorDatabaseManager,
        isMACVendorDatabaseAvailable: Bool,
        selectedPage: Binding<SidebarPage>,
        secondaryToolbarSelections: Binding<SecondaryToolbarSelections>,
        bleEnabled: Binding<Bool>,
        openMainWindow: @escaping (SidebarPage?) -> Void
    ) {
        self.mainWindowID = mainWindowID
        self.mainWindow = mainWindow
        self.mainWindowState = mainWindowState
        self.scannerViewModel = scannerViewModel
        self.macVendorDatabaseManager = macVendorDatabaseManager
        self.isMACVendorDatabaseAvailable = isMACVendorDatabaseAvailable
        self.selectedPage = selectedPage
        self.secondaryToolbarSelections = secondaryToolbarSelections
        self.bleEnabled = bleEnabled
        self.openMainWindow = openMainWindow
    }
}

/// An edition may replace the system-permission entry points while keeping
/// the scanner's actual authorization checks and permission managers.
@MainActor
public struct WiFiLensPermissionGuide {
    public let shouldPresentOnStartup: @MainActor (LocationPermissionManager, BluetoothPermissionManager?) async -> Bool
    public let sheet: @MainActor (LocationPermissionManager, BluetoothPermissionManager?) -> AnyView
    public let settingsSection:
        (@MainActor (LocationPermissionManager, BluetoothPermissionManager?, @escaping @MainActor () -> Void) -> AnyView)?

    public init(
        shouldPresentOnStartup: @escaping @MainActor (LocationPermissionManager, BluetoothPermissionManager?) async -> Bool,
        sheet: @escaping @MainActor (LocationPermissionManager, BluetoothPermissionManager?) -> AnyView,
        settingsSection: (@MainActor (
            LocationPermissionManager, BluetoothPermissionManager?, @escaping @MainActor () -> Void
        ) -> AnyView)? = nil
    ) {
        self.shouldPresentOnStartup = shouldPresentOnStartup
        self.sheet = sheet
        self.settingsSection = settingsSection
    }
}

/// Shared macOS permission guide layout. Editions supply their rows and actions.
public struct WiFiLensPermissionGuidePanel<Rows: View, Footer: View>: View {
    private let title: String
    private let description: String
    private let note: String?
    private let rows: Rows
    private let footer: Footer

    public init(
        title: String, description: String, note: String? = nil,
        @ViewBuilder rows: () -> Rows, @ViewBuilder footer: () -> Footer
    ) {
        self.title = title
        self.description = description
        self.note = note
        self.rows = rows()
        self.footer = footer()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(description).foregroundStyle(.secondary)
            }
            .padding(20)
            Divider()
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 14) { rows }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 14)
            }
            Divider()
            if let note {
                Label(note, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .accessibilityIdentifier("permission-guide-error")
            }
            HStack { footer }.padding(14)
        }
        .frame(width: 704, height: 550)
        .accessibilityIdentifier("permission-guide")
    }
}

public struct WiFiLensPermissionGuideSection<Rows: View>: View {
    private let title: String
    private let rows: Rows

    public init(_ title: String, @ViewBuilder rows: () -> Rows) {
        self.title = title
        self.rows = rows()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 4)
            rows
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

public struct WiFiLensPermissionGuideRow<Status: View, Action: View>: View {
    private let title: String
    private let description: String
    private let icon: String
    private let status: Status
    private let action: Action

    public init(
        title: String, description: String, icon: String,
        @ViewBuilder status: () -> Status, @ViewBuilder action: () -> Action
    ) {
        self.title = title
        self.description = description
        self.icon = icon
        self.status = status()
        self.action = action()
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(Color.accentColor)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Text(description)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            HStack(spacing: 8) {
                status
                Color.clear.frame(width: 92, height: 24).overlay { action }
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.vertical, 7)
    }
}

/// Optional guidance only: the app neither queries nor changes firewall policy.
public struct WiFiLensFirewallDiscoveryGuideRow: View {
    public init() {}

    public var body: some View {
        let title = String(
            format: String(localized: "permission_guide.title_format"),
            locale: Locale.current,
            String(localized: "permission_guide.host.firewall_discovery"),
            String(localized: "permission_guide.optional_suffix")
        )
        WiFiLensPermissionGuideRow(
            title: title,
            description: String(localized: "permission_guide.host.firewall_discovery.detail")
                + "\n" + String(localized: "permission_guide.host.firewall_discovery.settings_path"),
            icon: "shield"
        ) {
            EmptyView()
        } action: {
            EmptyView()
        }
        .accessibilityIdentifier("permission-guide-firewall-discovery")
    }
}

public enum WiFiLensPermissionGuideStatus {
    case authorized, pending, denied, restricted, unverified

    private var appearance: (symbol: String, tint: Color) {
        switch self {
        case .authorized: ("checkmark.circle.fill", .green)
        case .pending: ("circle.dashed", .orange)
        case .denied: ("xmark.circle", .red)
        case .restricted: ("lock.circle", .secondary)
        case .unverified: ("questionmark.circle", .secondary)
        }
    }

    public func icon(label: String) -> some View {
        Image(systemName: appearance.symbol)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(appearance.tint)
            .frame(width: 22, height: 24)
            .help(Text(label))
            .accessibilityLabel(Text(label))
    }
}

/// Product assembly supplied by an app shell. AppKit scenes and capture
/// instrumentation remain owned by the outer shell; this value describes the
/// product behavior and feature contributions the shared app host needs.
@MainActor
public struct WiFiLensEditionShellHooks {
    public let markdownExportCommandContribution: MarkdownExportCommandContribution
    public let makeMainWindowState: @MainActor () -> AnyObject
    public let makeObservationRuntime: @MainActor (WiFiObservationStore) -> WiFiObservationRuntime
    public let makeRoamingViewModel: @MainActor (ScannerViewModel) -> RoamingTestViewModel
    public let makeOnboardingExistingInstallationDetector: () -> any ExistingInstallationDetecting
    public let configureMainWindow: @MainActor (NSWindow) -> Void
    public let mainWindowDidFinishStartup: @MainActor (UUID) -> Void
    public let registerMainWindowState: @MainActor (AnyObject, UUID) -> Bool
    public let unregisterMainWindowState: @MainActor (AnyObject, UUID) -> Void
    public let startLifecycle: @MainActor (WiFiObservationRuntime) -> Void
    /// Completes edition-owned preparation before the full main-window content is created.
    public let prepareForStartup: @MainActor () async throws -> Void
    public let prepareForTermination: @MainActor () async -> Void
    public let mainWindowDidBecomeActive: @MainActor (UUID) -> Void
    public let mainWindowWillClose: @MainActor (UUID) -> Void
    public let detailContribution: @MainActor (EditionCompositionContext) -> AnyView
    public let settingsContribution: @MainActor () -> AnyView
    public let permissionGuide: WiFiLensPermissionGuide?

    public init(
        markdownExportCommandContribution: MarkdownExportCommandContribution,
        makeMainWindowState: @escaping @MainActor () -> AnyObject,
        makeObservationRuntime: @escaping @MainActor (WiFiObservationStore) -> WiFiObservationRuntime,
        makeRoamingViewModel: @escaping @MainActor (ScannerViewModel) -> RoamingTestViewModel,
        makeOnboardingExistingInstallationDetector: @escaping () -> any ExistingInstallationDetecting,
        configureMainWindow: @escaping @MainActor (NSWindow) -> Void,
        mainWindowDidFinishStartup: @escaping @MainActor (UUID) -> Void,
        registerMainWindowState: @escaping @MainActor (AnyObject, UUID) -> Bool,
        unregisterMainWindowState: @escaping @MainActor (AnyObject, UUID) -> Void,
        startLifecycle: @escaping @MainActor (WiFiObservationRuntime) -> Void,
        prepareForTermination: @escaping @MainActor () async -> Void,
        mainWindowDidBecomeActive: @escaping @MainActor (UUID) -> Void,
        mainWindowWillClose: @escaping @MainActor (UUID) -> Void,
        detailContribution: @escaping @MainActor (EditionCompositionContext) -> AnyView,
        settingsContribution: @escaping @MainActor () -> AnyView,
        prepareForStartup: @escaping @MainActor () async throws -> Void = {},
        permissionGuide: WiFiLensPermissionGuide? = nil
    ) {
        self.markdownExportCommandContribution = markdownExportCommandContribution
        self.makeMainWindowState = makeMainWindowState
        self.makeObservationRuntime = makeObservationRuntime
        self.makeRoamingViewModel = makeRoamingViewModel
        self.makeOnboardingExistingInstallationDetector = makeOnboardingExistingInstallationDetector
        self.configureMainWindow = configureMainWindow
        self.mainWindowDidFinishStartup = mainWindowDidFinishStartup
        self.registerMainWindowState = registerMainWindowState
        self.unregisterMainWindowState = unregisterMainWindowState
        self.startLifecycle = startLifecycle
        self.prepareForStartup = prepareForStartup
        self.prepareForTermination = prepareForTermination
        self.mainWindowDidBecomeActive = mainWindowDidBecomeActive
        self.mainWindowWillClose = mainWindowWillClose
        self.detailContribution = detailContribution
        self.settingsContribution = settingsContribution
        self.permissionGuide = permissionGuide
    }
}

@MainActor
public struct WiFiLensEditionConfiguration {
    public let identity: WiFiLensEditionIdentity
    public let capabilities: Set<WiFiLensEditionCapability>
    public let analysisSidebarPages: [SidebarPage]
    /// Whether this edition presents the Analysis destinations as locked previews.
    /// The group then carries an invitation badge; the pages themselves come from
    /// the edition that implements them.
    public let analysisSidebarIsLockedPreview: Bool
    /// Badge styles an edition attaches to individual destinations. Editions supply these at
    /// construction so the decision stays with the edition that makes it.
    public let sidebarBadgeOverrides: [SidebarPage: SidebarBadge.Style]
    /// Pages whose badges are intentionally hidden, overriding capability defaults and styles.
    public let hiddenSidebarBadgePages: Set<SidebarPage>
    public let shouldStartObservationRuntime: Bool
    public let requiresLiveWiFiAuthorization: Bool
    public let initialMainWindowRoute: SidebarPage
    public let timelineToolbarDescriptor: SecondaryToolbarDescriptor?
    public let spectrumToolbarDescriptor: SecondaryToolbarDescriptor
    public let networkExperienceToolbarDescriptor: SecondaryToolbarDescriptor?
    public let exportSuccessPresentation: ExportSuccessPresentation
    public let onboardingConfiguration: OnboardingConfiguration
    public let guidanceConfiguration: GuidanceConfiguration
    public let guidanceCoordinator: GuidanceCoordinator
    public let shellHooks: WiFiLensEditionShellHooks
    public var markdownExportCommandContribution: MarkdownExportCommandContribution {
        shellHooks.markdownExportCommandContribution
    }
    public var detailContribution: @MainActor (EditionCompositionContext) -> AnyView {
        shellHooks.detailContribution
    }
    public var settingsContribution: @MainActor () -> AnyView {
        shellHooks.settingsContribution
    }
    public let menuBarWindowManagementEnabled: Bool

    func sidebarBadgeStyle(for page: SidebarPage) -> SidebarBadge.Style? {
        guard !hiddenSidebarBadgePages.contains(page) else { return nil }
        if let override = sidebarBadgeOverrides[page] {
            return override
        }
        switch page {
        case .wifiCallingTest:
            return capabilities.contains(.wifiCalling) ? .preview : .pro
        default:
            return nil
        }
    }

    var analysisSidebarBadgeStyle: SidebarBadge.Style? {
        guard analysisSidebarIsLockedPreview else { return nil }
        return capabilities.contains(.analysis) ? .preview : .pro
    }

    public init(
        identity: WiFiLensEditionIdentity,
        capabilities: Set<WiFiLensEditionCapability>,
        shouldStartObservationRuntime: Bool,
        requiresLiveWiFiAuthorization: Bool,
        analysisSidebarIsLockedPreview: Bool,
        initialMainWindowRoute: SidebarPage,
        timelineToolbarDescriptor: SecondaryToolbarDescriptor?,
        spectrumToolbarDescriptor: SecondaryToolbarDescriptor,
        exportSuccessPresentation: ExportSuccessPresentation,
        onboardingConfiguration: OnboardingConfiguration,
        guidanceConfiguration: GuidanceConfiguration,
        guidanceCoordinator: GuidanceCoordinator,
        shellHooks: WiFiLensEditionShellHooks,
        menuBarWindowManagementEnabled: Bool,
        analysisSidebarPages: [SidebarPage] = [.networkExperience, .problemHistory],
        sidebarBadgeOverrides: [SidebarPage: SidebarBadge.Style] = [:],
        networkExperienceToolbarDescriptor: SecondaryToolbarDescriptor? = nil,
        hiddenSidebarBadgePages: Set<SidebarPage> = []
    ) {
        self.identity = identity
        self.capabilities = capabilities
        self.analysisSidebarPages = analysisSidebarPages
        self.sidebarBadgeOverrides = sidebarBadgeOverrides
        self.hiddenSidebarBadgePages = hiddenSidebarBadgePages
        self.shouldStartObservationRuntime = shouldStartObservationRuntime
        self.requiresLiveWiFiAuthorization = requiresLiveWiFiAuthorization
        self.analysisSidebarIsLockedPreview = analysisSidebarIsLockedPreview
        self.initialMainWindowRoute = initialMainWindowRoute
        self.timelineToolbarDescriptor = timelineToolbarDescriptor
        self.spectrumToolbarDescriptor = spectrumToolbarDescriptor
        self.networkExperienceToolbarDescriptor = networkExperienceToolbarDescriptor
        self.exportSuccessPresentation = exportSuccessPresentation
        self.onboardingConfiguration = onboardingConfiguration
        self.guidanceConfiguration = guidanceConfiguration
        self.guidanceCoordinator = guidanceCoordinator
        self.shellHooks = shellHooks
        self.menuBarWindowManagementEnabled = menuBarWindowManagementEnabled
    }
}

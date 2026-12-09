import AppKit
import SwiftUI

@MainActor
public struct SettingsView: View {
    let macVendorDatabaseSummary: MACVendorBundledDatabaseSummary?
    let updater: any WiFiLensUpdateChecking
    let configuration: WiFiLensEditionConfiguration
    let locationPermission: LocationPermissionManager
    let bluetoothPermission: BluetoothPermissionManager?
    let onWhatsNew: () -> Void
    let onLog: (String) -> Void
    let onRevealLogs: () -> Void
    let onClearLogs: () -> Void
    let onOpenExternalDestination: (ExternalDestination) -> Void
    let onScanIntervalChange: (Int) -> Void
    let onRegulatoryRegionChange: (String) -> Void
    /// True while this is the selected sidebar page. Pages stay mounted in the
    /// detail ZStack, so page switches must be observed explicitly to stop a
    /// running sound preview.
    let isActive: Bool
    let openPermissionGuide: (@MainActor () -> Void)?
    @Binding var bleEnabled: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// One-shot preview player for the selected AP Radar pulse sound. Created
    /// lazily on first use so opening Settings never touches the audio stack.
    @State private var soundPreviewer: APRadarSoundPreviewer?
    @State private var showsOpenSourceLicenses = false

    @State private var autoCheck: Bool
    @AppStorage("scanIntervalSeconds") private var scanInterval: Int = 3
    @AppStorage("regulatoryRegionOverride") private var regionOverride: String = "auto"
    @AppStorage("mcpEnabled") private var mcpEnabled: Bool = false
    @AppStorage("mcpPort") private var mcpPort: Int = AppEnvironment.current.defaultMCPPort
    @AppStorage("appearance") private var appearance: String = "system"
    @AppStorage(ChristmasThemePreferences.invitationHandledStorageKey) private var christmasInvitationHandled = false
    @AppStorage(OverviewVisualStyle.storageKey) private var overviewVisualStyleRaw = OverviewVisualStyle.system.rawValue
    @AppStorage("hideTitleBadge") private var hideTitleBadge = true
    @AppStorage("menuBarEnabled") private var menuBarEnabled = true
    @AppStorage("apRadarSoundPreset") private var apRadarSoundPresetRaw = APRadarSoundPreset.softPulse.rawValue
    @AppStorage("apRadarGeigerUnlocked") private var apRadarGeigerUnlocked = false

    private var overviewVisualStyleSelection: Binding<String> {
        Binding(
            get: { OverviewVisualStyle.fromPersistedValue(overviewVisualStyleRaw).rawValue },
            set: { overviewVisualStyleRaw = OverviewVisualStyle.fromPersistedValue($0).rawValue }
        )
    }

    public init(
        macVendorDatabaseSummary: MACVendorBundledDatabaseSummary?,
        updater: any WiFiLensUpdateChecking,
        configuration: WiFiLensEditionConfiguration,
        locationPermission: LocationPermissionManager,
        bluetoothPermission: BluetoothPermissionManager?,
        bleEnabled: Binding<Bool>,
        onWhatsNew: @escaping () -> Void,
        onLog: @escaping (String) -> Void,
        onRevealLogs: @escaping () -> Void,
        onClearLogs: @escaping () -> Void,
        onOpenExternalDestination: @escaping (ExternalDestination) -> Void,
        onScanIntervalChange: @escaping (Int) -> Void = { _ in },
        onRegulatoryRegionChange: @escaping (String) -> Void = { _ in },
        isActive: Bool = true,
        openPermissionGuide: (@MainActor () -> Void)? = nil
    ) {
        self.macVendorDatabaseSummary = macVendorDatabaseSummary
        self.updater = updater
        self.configuration = configuration
        self.locationPermission = locationPermission
        self.bluetoothPermission = bluetoothPermission
        self.onWhatsNew = onWhatsNew
        self.onLog = onLog
        self.onRevealLogs = onRevealLogs
        self.onClearLogs = onClearLogs
        self.onOpenExternalDestination = onOpenExternalDestination
        self.onScanIntervalChange = onScanIntervalChange
        self.onRegulatoryRegionChange = onRegulatoryRegionChange
        self.isActive = isActive
        self.openPermissionGuide = openPermissionGuide
        _bleEnabled = bleEnabled
        _autoCheck = State(initialValue: updater.automaticallyChecksForUpdates)
    }

    private var standardPermissionsSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: "location.fill")
                        .foregroundColor(.blue)
                        .frame(width: 20)
                    Text(
                        String(
                            localized: "settings.permissions.location_label",
                            comment: "Location Services permission row label")
                    )
                    .font(.body)
                    Spacer()
                    PermissionStatusBadge(isAuthorized: locationPermission.isAuthorizedForSSID)
                        .accessibilityIdentifier("permission-location-badge")
                }
                PermissionDescriptionText(
                    String(
                        localized: "settings.permissions.location_desc",
                        comment: "Description of why Location Services is needed"))
                Button(
                    String(
                        localized: "common.action.open_location_settings",
                        comment: "Button to open Location Services settings")
                ) {
                    locationPermission.openLocationPreferences()
                }
                .buttonStyle(.link)
                .font(.callout)
            }
            .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .foregroundColor(.blue)
                        .frame(width: 20)
                    Text(
                        String(
                            localized: "settings.permissions.bluetooth_label",
                            comment: "Bluetooth permission row label")
                    )
                    .font(.body)
                    Spacer()
                    PermissionStatusBadge(isAuthorized: bluetoothPermission?.isAuthorized ?? false)
                        .accessibilityIdentifier("permission-bluetooth-badge")
                        .opacity(bluetoothPermission != nil ? 1.0 : 0.5)
                }
                PermissionDescriptionText(
                    String(
                        localized: "settings.permissions.bluetooth_desc",
                        comment: "Description of why Bluetooth is needed")
                )
                Button(
                    String(
                        localized: "common.action.open_bluetooth_settings",
                        comment: "Button to open Bluetooth settings")
                ) {
                    bluetoothPermission?.openBluetoothPreferences()
                }
                .buttonStyle(.link)
                .font(.callout)
                .disabled(bluetoothPermission == nil)
                .opacity(bluetoothPermission == nil ? 0.5 : 1.0)
            }
            .padding(.vertical, 4)
            if let openPermissionGuide {
                Button(String(localized: "permission_guide.manage", comment: "Open the in-app permission guide")) {
                    openPermissionGuide()
                }
                .accessibilityIdentifier("manage-permissions")
            }
        } header: {
            Text(
                String(
                    localized: "settings.section.permissions",
                    comment: "System permissions subsection header in settings"))
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: bleEnabled)
    }

    public var body: some View {
        ScrollView {
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                Form {
                    // MARK: - General
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(String(localized: "settings.app.title", comment: "App name in Settings about section"))
                                .font(.headline)
                            Text(
                                String(
                                    localized: "settings.app.description", comment: "Short app description in Settings")
                            )
                            .font(.caption)
                            .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 4)
                    }

                    // MARK: - What's New
                    Section {
                        Button {
                            onWhatsNew()
                        } label: {
                            HStack {
                                Image(systemName: "sparkles")
                                Text(
                                    String(
                                        localized: "settings.whatsnew.review", comment: "Review What's New in Settings")
                                )
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("settings-whatsnew-review")
                    } header: {
                        Text(
                            String(localized: "settings.whatsnew.header", comment: "What's New settings section header")
                        )
                    }

                    // MARK: - Appearance
                    Section {
                        Picker(
                            String(localized: "settings.appearance.theme_label", comment: "Theme picker label"),
                            selection: $appearance.animation(reduceMotion ? nil : .snappy(duration: 0.2))
                        ) {
                            Text(String(localized: "common.label.system", comment: "Follow system setting option")).tag(
                                "system")
                            Text(String(localized: "common.label.light", comment: "Light appearance theme option")).tag(
                                "light")
                            Text(String(localized: "common.label.dark", comment: "Dark appearance theme option")).tag(
                                "dark")
                            if ChristmasThemePreferences.isChristmasThemeSelectable(
                                invitationHandled: christmasInvitationHandled,
                                selectedTheme: WiFiLensAppearanceTheme(rawValue: appearance) ?? .system
                            ) {
                                Label(
                                    String(
                                        localized: "settings.appearance.theme_christmas",
                                        comment: "Christmas appearance theme option"),
                                    systemImage: "gift.fill"
                                ).tag(WiFiLensAppearanceTheme.christmas.rawValue)
                            }
                        }
                        .pickerStyle(.segmented)
                        .tint(appearance == WiFiLensAppearanceTheme.christmas.rawValue ? ChristmasThemePalette.evergreen : nil)
                        .wiFiLensThemeSurface(.control, in: Capsule(), fallback: Color.clear)
                        .accessibilityIdentifier("settings-theme-picker")
                        Picker(
                            String(
                                localized: "settings.appearance.overview_style_label",
                                comment: "Overview hero visual style picker label"),
                            selection: overviewVisualStyleSelection.animation(
                                reduceMotion ? nil : .snappy(duration: 0.2))
                        ) {
                            Text(
                                String(
                                    localized: "settings.appearance.overview_style.system",
                                    comment: "Follow system Reduce Motion option for the overview hero")
                            ).tag(OverviewVisualStyle.system.rawValue)
                            Text(
                                String(
                                    localized: "settings.appearance.overview_style.globe",
                                    comment: "Force 3D globe option for the overview hero")
                            ).tag(OverviewVisualStyle.globe.rawValue)
                            Text(
                                String(
                                    localized: "settings.appearance.overview_style.world_map",
                                    comment: "Force static world map option for the overview hero")
                            ).tag(OverviewVisualStyle.worldMap.rawValue)
                        }
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("settings-overview-visual-style-picker")
                        Text(
                            String(
                                localized: "settings.appearance.overview_style_description",
                                comment: "Description of overview hero visual style and Reduce Motion behavior")
                        )
                        .font(.caption)
                        .foregroundColor(.secondary)
                        if configuration.identity == .pro {
                            Toggle(
                                String(
                                    localized: "settings.appearance.hide_badge",
                                    comment: "Toggle to hide the title badge"), isOn: $hideTitleBadge)
                        }
                    } header: {
                        Text(
                            String(
                                localized: "settings.appearance.header", comment: "Appearance settings section header"))
                    }

                    // MARK: - Scanner
                    Section(String(localized: "settings.scan.header", comment: "Scan interval settings section header"))
                    {
                        Picker(
                            String(
                                localized: "settings.scan.interval_label", comment: "Scan refresh interval picker label"
                            ), selection: $scanInterval.animation(reduceMotion ? nil : .snappy(duration: 0.2))
                        ) {
                            Text(
                                String(localized: "settings.scan.interval_1s", comment: "1 second scan interval option")
                            ).tag(1)
                            Text(
                                String(localized: "settings.scan.interval_2s", comment: "2 second scan interval option")
                            ).tag(2)
                            Text(
                                String(localized: "settings.scan.interval_3s", comment: "3 second scan interval option")
                            ).tag(3)
                            Text(
                                String(localized: "settings.scan.interval_5s", comment: "5 second scan interval option")
                            ).tag(5)
                            Text(
                                String(
                                    localized: "settings.scan.interval_10s", comment: "10 second scan interval option")
                            ).tag(10)
                        }
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("settings-scan-interval-picker")
                        .onChange(of: scanInterval) { _, newValue in
                            onScanIntervalChange(newValue)
                        }

                        Text(
                            String(
                                localized: "settings.scan.interval_description",
                                comment:
                                    "Description clarifying the scan interval only affects the live spectrum view, not recording"
                            )
                        )
                        .font(.caption)
                        .foregroundColor(.secondary)

                        Picker(
                            String(localized: "settings.region.header", comment: "Regulatory region picker label"),
                            selection: $regionOverride.animation(reduceMotion ? nil : .snappy(duration: 0.2))
                        ) {
                            Text(
                                String(
                                    localized: "settings.region.auto_detect",
                                    comment: "Auto-detect regulatory region option")
                            ).tag("auto")
                            Text(
                                String(localized: "settings.region.us_fcc", comment: "US FCC regulatory region option")
                            ).tag("US")
                            Text(
                                String(
                                    localized: "settings.region.jp_mic", comment: "Japan MIC regulatory region option")
                            ).tag("JP")
                            Text(
                                String(
                                    localized: "settings.region.cn_srrc", comment: "China SRRC regulatory region option"
                                )
                            ).tag("CN")
                            Text(
                                String(
                                    localized: "settings.region.eu_etsi", comment: "EU ETSI regulatory region option")
                            ).tag("EU")
                        }
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("settings-region-picker")
                        .onChange(of: regionOverride) { _, newValue in
                            onRegulatoryRegionChange(newValue)
                        }

                        Text(
                            String(
                                localized: "settings.region.description",
                                comment: "Description of how regional regulation filtering works")
                        )
                        .font(.caption)
                        .foregroundColor(.secondary)
                    }

                    // MARK: - AP Radar

                    Section {
                        Picker(
                            String(
                                localized: "settings.apRadar.preset_label",
                                comment: "AP Radar pulse sound preset picker label"),
                            selection: $apRadarSoundPresetRaw.animation(reduceMotion ? nil : .snappy(duration: 0.2))
                        ) {
                            Text(
                                String(
                                    localized: "settings.apRadar.preset.softPulse", comment: "Soft pulse preset name")
                            ).tag(APRadarSoundPreset.softPulse.rawValue)
                            Text(String(localized: "settings.apRadar.preset.tick", comment: "Tick preset name")).tag(
                                APRadarSoundPreset.tick.rawValue)
                            Text(String(localized: "settings.apRadar.preset.blip", comment: "Radar blip preset name"))
                                .tag(APRadarSoundPreset.blip.rawValue)
                            if apRadarGeigerUnlocked {
                                Text(
                                    String(
                                        localized: "settings.apRadar.preset.geiger",
                                        comment: "Hidden Geiger counter preset name")
                                ).tag(APRadarSoundPreset.geiger.rawValue)
                            }
                        }
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("settings-apradar-preset-picker")

                        Text(
                            String(
                                localized: "settings.apRadar.preset_description",
                                comment: "Description of the AP Radar pulse sound presets")
                        )
                        .font(.caption)
                        .foregroundColor(.secondary)

                        Button {
                            toggleSoundPreview()
                        } label: {
                            Label(
                                String(
                                    localized: "settings.apRadar.preview",
                                    comment: "Button to preview the selected AP Radar pulse sound"),
                                systemImage: soundPreviewer?.isPlaying == true ? "stop.fill" : "speaker.wave.2.fill"
                            )
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.accentColor)
                        .accessibilityIdentifier("settings-apradar-preview-button")

                        if apRadarGeigerUnlocked {
                            Label {
                                Text(
                                    String(
                                        localized: "settings.apRadar.preset.geiger_hint",
                                        comment: "Hint shown after the Geiger preset is unlocked")
                                )
                                .font(.caption)
                                .foregroundColor(.secondary)
                            } icon: {
                                Image(systemName: "gift")
                                    .foregroundColor(.orange)
                            }
                        }
                    } header: {
                        Text(String(localized: "settings.apRadar.header", comment: "AP Radar settings section header"))
                    }

                    MACVendorDatabaseSettingsSection(summary: macVendorDatabaseSummary)

                    configuration.settingsContribution()

                    // MARK: - Permissions

                    if let settingsSection = configuration.shellHooks.permissionGuide?.settingsSection,
                        let openPermissionGuide
                    {
                        settingsSection(locationPermission, bluetoothPermission, openPermissionGuide)
                    } else {
                        standardPermissionsSection
                    }

                    // MARK: - MCP
                    Section {
                        Toggle(
                            String(
                                localized: "settings.mcp.enable_toggle", comment: "Toggle to enable the MCP HTTP server"
                            ), isOn: $mcpEnabled
                        )
                        .accessibilityIdentifier("settings-mcp-toggle")
                        Text(
                            String(
                                localized: "settings.mcp.description", comment: "Description of the MCP server feature")
                        )
                        .font(.caption)
                        .foregroundColor(.secondary)
                        HStack {
                            Text(String(localized: "settings.mcp.port_label", comment: "MCP server port field label"))
                            TextField("", value: $mcpPort, format: .number)
                                .frame(width: 80)
                                .accessibilityLabel(
                                    String(localized: "settings.mcp.port_label", comment: "MCP server port field label")
                                )
                                .accessibilityIdentifier("settings-mcp-port-field")
                            Stepper("", value: $mcpPort, in: 1024...65535)
                                .labelsHidden()
                        }

                        Button {
                            copySetupPrompt()
                        } label: {
                            Label(
                                String(
                                    localized: "settings.mcp.setup_prompt_button",
                                    comment: "Button to copy a universal AI client MCP setup prompt"),
                                systemImage: "doc.on.doc"
                            )
                        }
                        .disabled(!mcpEnabled || UInt16(exactly: mcpPort) == nil)
                        .accessibilityIdentifier("settings-mcp-copy-prompt-button")
                    } header: {
                        Text(String(localized: "settings.mcp.header", comment: "MCP settings section header"))
                    }

                    // MARK: - Updates
                    if configuration.identity == .openSource {
                        Section {
                            Toggle(
                                String(
                                    localized: "settings.updates.auto_check",
                                    comment: "Toggle for automatic update checking"), isOn: $autoCheck
                            )
                            .accessibilityIdentifier("settings-auto-check-toggle")
                            .onChange(of: autoCheck) { _, newValue in
                                updater.automaticallyChecksForUpdates = newValue
                                onLog("Sparkle auto-check \(newValue ? "enabled" : "disabled")")
                            }
                            HStack {
                                Button(
                                    String(
                                        localized: "common.action.check_now", comment: "Check now button for updates")
                                ) {
                                    updater.checkForUpdates()
                                    onLog("Sparkle manual update check triggered")
                                }
                                .accessibilityIdentifier("settings-check-now-button")
                                Spacer()
                            }
                        } header: {
                            Text(
                                String(localized: "settings.updates.header", comment: "Updates settings section header")
                            )
                        }
                    }

                    // MARK: - Diagnostics
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(
                                String(
                                    localized: "settings.diagnostics.logs_description",
                                    comment:
                                        "Explanation that logs are local-only, not collected, and under user control")
                            )
                            .font(.caption)
                            .foregroundColor(.secondary)
                            HStack(spacing: 12) {
                                Button(
                                    String(
                                        localized: "common.action.reveal_logs",
                                        comment: "Button to reveal log files in Finder")
                                ) {
                                    onRevealLogs()
                                }
                                .accessibilityIdentifier("settings-reveal-logs-button")

                                Button(role: .destructive) {
                                    onClearLogs()
                                } label: {
                                    Text(
                                        String(
                                            localized: "settings.diagnostics.clear_logs",
                                            comment: "Button to delete all local log files"))
                                }
                                .accessibilityIdentifier("settings-clear-logs-button")
                            }
                        }
                    } header: {
                        Text(
                            String(
                                localized: "settings.diagnostics.header", comment: "Diagnostics settings section header"
                            ))
                    }

                    // MARK: - Privacy

                    Section {
                        HStack {
                            Button(
                                String(
                                    localized: "settings.privacy.view_policy", comment: "Button to view privacy policy")
                            ) {
                                open(.privacyPolicy)
                            }
                            .accessibilityIdentifier("settings-privacy-policy-button")
                            Spacer()
                        }
                    } header: {
                        Text(String(localized: "settings.privacy.header", comment: "Privacy settings section header"))
                    }

                    // MARK: - About

                    Section {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Image(systemName: "info.circle")
                                    .foregroundColor(.accentColor)
                                    .frame(width: 20)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(
                                        String(localized: "settings.about.title", comment: "App name in About section")
                                    )
                                    .font(.headline)
                                    Text(
                                        String(
                                            format: String(
                                                localized: "settings.about.version_fmt",
                                                comment: "App version format string"),
                                            Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
                                                as? String ?? "1.0",
                                            Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
                                                ?? "1")
                                    )
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                }
                            }

                            Divider()

                            aboutLinkRow(
                                icon: "bag.fill",
                                title: String(localized: "settings.about.app_store", comment: "App Store link"),
                                destination: .appStoreCampaignSettingsAbout)
                            aboutLinkRow(
                                icon: "safari",
                                title: String(localized: "settings.about.website", comment: "Product website link"),
                                destination: .website)
                            aboutLinkRow(
                                icon: "chevron.left.forwardslash.chevron.right",
                                title: String(localized: "settings.about.github", comment: "GitHub repository link"),
                                destination: .github)
                            aboutLinkRow(
                                icon: "bubble.left.and.bubble.right.fill",
                                title: String(
                                    localized: "settings.about.x", comment: "X (formerly Twitter) account link"),
                                destination: .xAccount)
                            aboutLinkRow(
                                customIcon: "Discord",
                                title: String(localized: "settings.about.discord", comment: "Discord community link"),
                                destination: .discord)
                            aboutLinkRow(
                                icon: "person.fill.checkmark",
                                title: String(localized: "settings.about.developer", comment: "Developer profile link"),
                                destination: .developerProfile)

                            Divider()

                            Button {
                                showsOpenSourceLicenses = true
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "doc.text")
                                        .foregroundColor(.accentColor)
                                        .frame(width: 20)
                                    Text(
                                        String(
                                            localized: "settings.about.licenses",
                                            comment: "Open source licenses settings row and page title")
                                    )
                                    .foregroundColor(.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("settings-open-source-licenses")
                        }
                        .padding(.vertical, 4)
                    } header: {
                        Text(String(localized: "settings.about.header", comment: "About section header"))
                    }
                }
                .formStyle(.grouped)
                .scrollContentBackground(
                    appearance == WiFiLensAppearanceTheme.christmas.rawValue ? .hidden : .visible
                )
                .background(
                    appearance == WiFiLensAppearanceTheme.christmas.rawValue
                        ? ChristmasThemePalette.snow
                        : Color.clear
                )
                .frame(maxWidth: 520)
                .padding(.vertical, 16)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            appearance == WiFiLensAppearanceTheme.christmas.rawValue
                ? ChristmasThemePalette.snow
                : Color.clear
        )
        .accessibilityIdentifier("settings-scroll-view")
        .sheet(isPresented: $showsOpenSourceLicenses) {
            OpenSourceLicensesView(identity: configuration.identity)
        }
        .onAppear {
            refreshPermissionStatuses()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                refreshPermissionStatuses()
            }
        }
        .onChange(of: isActive) { _, active in
            if !active {
                soundPreviewer?.stop()
            }
        }
        .onChange(of: apRadarSoundPresetRaw) { _, _ in
            // A running preview belongs to the previously selected preset.
            soundPreviewer?.stop()
        }
        .onDisappear {
            soundPreviewer?.stop()
        }
    }

    private func toggleSoundPreview() {
        let previewer: APRadarSoundPreviewer
        if let existing = soundPreviewer {
            previewer = existing
        } else {
            previewer = APRadarSoundPreviewer()
            soundPreviewer = previewer
        }
        let preset = APRadarSoundPreset.fromStoredValue(apRadarSoundPresetRaw)
        previewer.toggle(preset: preset)
    }

    private func copySetupPrompt() {
        guard let port = UInt16(exactly: mcpPort) else { return }
        let prompt = MCPServer.setupPrompt(port: port)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(prompt, forType: .string)
    }

    private func refreshPermissionStatuses() {
        guard configuration.requiresLiveWiFiAuthorization else { return }
        locationPermission.refreshStatus()
        bluetoothPermission?.refreshStatus()
    }

    private func aboutLinkRow(icon: String, title: String, destination: ExternalDestination) -> some View {
        aboutLinkRow(iconView: Image(systemName: icon), title: title, destination: destination)
    }

    private func aboutLinkRow(customIcon name: String, title: String, destination: ExternalDestination) -> some View {
        aboutLinkRow(iconView: Image(name), title: title, destination: destination)
    }

    private func aboutLinkRow(iconView: Image, title: String, destination: ExternalDestination) -> some View {
        Button {
            open(destination)
        } label: {
            HStack(spacing: 8) {
                iconView
                    .foregroundColor(.accentColor)
                    .frame(width: 20)
                Text(title)
                    .foregroundColor(.primary)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .buttonStyle(.plain)
    }

    private func open(_ destination: ExternalDestination) {
        onOpenExternalDestination(destination)
    }
}

private struct PermissionStatusBadge: View {
    let isAuthorized: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var statusText: String {
        isAuthorized
            ? String(localized: "common.label.granted", comment: "Permission granted status")
            : String(localized: "common.label.required", comment: "Required status label")
    }

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(isAuthorized ? Color.green : Color.orange)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: isAuthorized)
            ZStack {
                Text(String(localized: "common.label.granted", comment: "Permission granted status"))
                    .opacity(isAuthorized ? 1 : 0)
                Text(String(localized: "common.label.required", comment: "Required status label"))
                    .opacity(isAuthorized ? 0 : 1)
            }
            .font(.caption)
            .foregroundColor(.secondary)
            .contentTransition(.opacity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: isAuthorized)
        }
        .accessibilityLabel(statusText)
    }
}

private struct PermissionDescriptionText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

public struct BLEFeatureSettingsRow: View {
    @AppStorage("bleEnabled") private var bleEnabled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: "antenna.radiowaves.left.and.right").foregroundColor(.blue).frame(width: 20)
                Text(
                    String(localized: "settings.features.ble_label", comment: "Bluetooth analysis feature toggle label")
                ).font(.body)
                Spacer()
                Toggle(
                    "",
                    isOn: Binding(
                        get: { bleEnabled },
                        set: { newValue in
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) { bleEnabled = newValue }
                        }
                    )
                )
                .labelsHidden()
                .accessibilityLabel(
                    String(localized: "settings.features.ble_label", comment: "Bluetooth analysis feature toggle label")
                )
                .accessibilityIdentifier("settings-ble-toggle")
            }
            Text(
                String(
                    localized: "settings.features.ble_description", comment: "Description of Bluetooth analysis feature"
                )
            )
            .font(.callout).foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }
}

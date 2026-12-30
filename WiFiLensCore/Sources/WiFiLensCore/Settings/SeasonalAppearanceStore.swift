import Foundation
import Observation
import SwiftUI

/// An application-owned local descriptor, not a downloadable event or a plugin.
public struct SeasonalThemeDescriptor: Identifiable, Sendable {
    public let id: String
    public let pickerLabelKey: String
    public let icon: String
    public let palette: WiFiLensSeasonalPalette
    public let legacyAppearanceValue: String?
    let overviewDecoration: (@MainActor @Sendable (CGSize) -> AnyView)?
    let sidebarDecoration: (@MainActor @Sendable (CGSize) -> AnyView)?
    public let invitationBanner: (@MainActor @Sendable () -> AnyView)?

    public var pickerLabel: String { String(localized: String.LocalizationValue(pickerLabelKey)) }
}

public struct SeasonalInvitationCopy: Sendable {
    public let titleKey: String
    public let messageKey: String
    public let keepKey: String
    public let activateKey: String

    public var title: String { String(localized: String.LocalizationValue(titleKey)) }
    public var message: String { String(localized: String.LocalizationValue(messageKey)) }
    public var keep: String { String(localized: String.LocalizationValue(keepKey)) }
    public var activate: String { String(localized: String.LocalizationValue(activateKey)) }
}

/// Theme identity survives across recurring activities; occurrence identity does not.
public struct SeasonalOccurrence: Identifiable, Sendable {
    public let id: String
    public let themeID: String
    public let window: SeasonalInvitationWindow
    public let priority: Int
    public let invitation: SeasonalInvitationCopy
    let legacyHandledStorageKey: String?
}

public struct SeasonalAppearanceCatalog: Sendable {
    public let themes: [SeasonalThemeDescriptor]
    public let occurrences: [SeasonalOccurrence]

    enum ValidationError: Error, Equatable {
        case invalidIdentity
        case duplicateIdentity
        case unknownTheme
        case invalidWindow
        case ambiguousLegacyValue
    }

    init(themes: [SeasonalThemeDescriptor], occurrences: [SeasonalOccurrence]) throws {
        let themeIDs = themes.map(\.id)
        let occurrenceIDs = occurrences.map(\.id)
        guard
            (themeIDs + occurrenceIDs).allSatisfy({
                !$0.isEmpty && $0 == $0.trimmingCharacters(in: .whitespacesAndNewlines)
            })
        else { throw ValidationError.invalidIdentity }
        guard Set(themeIDs).count == themeIDs.count, Set(occurrenceIDs).count == occurrenceIDs.count else {
            throw ValidationError.duplicateIdentity
        }
        guard occurrences.allSatisfy({ themeIDs.contains($0.themeID) }) else {
            throw ValidationError.unknownTheme
        }
        guard occurrences.allSatisfy({ $0.window.bounds(timeZone: .gmt) != nil }) else {
            throw ValidationError.invalidWindow
        }
        let legacyValues = themes.compactMap(\.legacyAppearanceValue)
        let legacyKeys = occurrences.compactMap(\.legacyHandledStorageKey)
        guard Set(legacyValues).count == legacyValues.count,
            Set(legacyKeys).count == legacyKeys.count,
            legacyValues.allSatisfy({ !$0.isEmpty && WiFiLensBaseAppearance(rawValue: $0) == nil }),
            legacyKeys.allSatisfy({ !$0.isEmpty && $0 != "appearance" && $0 != "seasonalAppearance.v1" })
        else { throw ValidationError.ambiguousLegacyValue }
        self.themes = themes
        self.occurrences = occurrences
    }

    func theme(id: String?) -> SeasonalThemeDescriptor? {
        themes.first { $0.id == id }
    }

    func occurrence(id: String) -> SeasonalOccurrence? {
        occurrences.first { $0.id == id }
    }

    func eligibleOccurrences(at date: Date, timeZone: TimeZone) -> [SeasonalOccurrence] {
        occurrences.compactMap { occurrence -> (SeasonalOccurrence, Date)? in
            guard let range = occurrence.window.bounds(timeZone: timeZone), range.contains(date) else { return nil }
            return (occurrence, range.lowerBound)
        }
        .sorted { lhs, rhs in
            if lhs.0.priority != rhs.0.priority { return lhs.0.priority > rhs.0.priority }
            if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
            return lhs.0.id < rhs.0.id
        }
        .map { $0.0 }
    }

    /// Register a new theme/occurrence here, rather than adding product branches.
    public static let production = try! SeasonalAppearanceCatalog(
        themes: [Christmas2026Appearance.theme],
        occurrences: [Christmas2026Appearance.occurrence]
    )
}

public enum SeasonalAppearanceChoice: Hashable, Sendable {
    case base(WiFiLensBaseAppearance)
    case seasonal(String)
}

public struct SeasonalInvitationClaim: Equatable, Sendable {
    fileprivate let token: UUID
    public let owner: UUID
    public let occurrenceID: String
}

public struct SeasonalInvitationPresentation: Sendable {
    public let claim: SeasonalInvitationClaim
    public let occurrence: SeasonalOccurrence
    public let theme: SeasonalThemeDescriptor
}

/// A single MainActor source of truth for both editions, all views, and the
/// lifetime of an invitation. A user action updates one versioned preference
/// record, and legacy keys are mirrored only for old binaries.
@MainActor
@Observable
public final class SeasonalAppearanceStore {
    public static let shared = SeasonalAppearanceStore(defaults: .standard, catalog: .production)
    static let storageKey = "seasonalAppearance.v1"
    static let legacyAppearanceKey = "appearance"

    private struct State: Codable, Equatable {
        var version = 1
        var base: WiFiLensBaseAppearance = .system
        var selectedThemeID: String?
        var handledOccurrenceIDs: Set<String> = []
        var unlockedThemeIDs: Set<String> = []
    }

    public let catalog: SeasonalAppearanceCatalog
    private let defaults: UserDefaults
    private var state: State
    private var pending: SeasonalInvitationClaim?
    private let persistenceSupported: Bool

    public init(defaults: UserDefaults, catalog: SeasonalAppearanceCatalog = .production) {
        self.catalog = catalog
        self.defaults = defaults
        let storedData = defaults.data(forKey: Self.storageKey)
        if let storedData, let saved = try? JSONDecoder().decode(State.self, from: storedData), saved.version == 1 {
            state = saved
            persistenceSupported = true
        } else {
            state = Self.importLegacy(defaults: defaults, catalog: catalog)
            // A future or unknown payload must not be overwritten by a downgraded app.
            persistenceSupported = storedData == nil
        }
        if catalog.theme(id: state.selectedThemeID) == nil {
            state.selectedThemeID = nil
        }
        persist()
    }

    public var appearance: WiFiLensAppearanceTheme {
        WiFiLensAppearanceTheme(basePreference: state.base, seasonalTheme: catalog.theme(id: state.selectedThemeID))
    }

    public var pickerChoice: SeasonalAppearanceChoice {
        if let selected = appearance.seasonalTheme?.id { return .seasonal(selected) }
        return .base(state.base)
    }

    public var selectableThemes: [SeasonalThemeDescriptor] {
        catalog.themes.filter { state.unlockedThemeIDs.contains($0.id) || state.selectedThemeID == $0.id }
    }

    /// Preserve the existing three/four-segment control, but avoid overflowing
    /// the fixed-width settings form as additional seasonal choices unlock.
    public var prefersMenuPicker: Bool { selectableThemes.count > 1 }

    public func isHandled(_ occurrenceID: String) -> Bool {
        state.handledOccurrenceIDs.contains(occurrenceID)
    }

    public func select(_ choice: SeasonalAppearanceChoice) {
        switch choice {
        case .base(let base):
            state.base = base
            state.selectedThemeID = nil
        case .seasonal(let id):
            guard selectableThemes.contains(where: { $0.id == id }) else { return }
            state.selectedThemeID = id
        }
        persist()
    }

    /// Only a real foreground activation may claim. A single claim reserved for
    /// its owner prevents duplicate windows or a stale callback consuming a later event.
    @discardableResult
    public func claimInvitation(
        for owner: UUID, at date: Date, isForegroundActivation: Bool, timeZone: TimeZone = .current
    ) -> SeasonalInvitationClaim? {
        guard isForegroundActivation, pending == nil else { return nil }
        for occurrence in catalog.eligibleOccurrences(at: date, timeZone: timeZone) {
            switch SeasonalInvitationPolicy.decision(
                isForegroundActivation: isForegroundActivation,
                wasHandled: isHandled(occurrence.id),
                isWithinWindow: true,
                isSelected: state.selectedThemeID == occurrence.themeID
            ) {
            case .skip:
                continue
            case .consume:
                markHandled(occurrence)
                persist()
            case .present:
                let claim = SeasonalInvitationClaim(token: UUID(), owner: owner, occurrenceID: occurrence.id)
                pending = claim
                return claim
            }
        }
        return nil
    }

    public func presentation(for owner: UUID) -> SeasonalInvitationPresentation? {
        guard let claim = pending, claim.owner == owner,
            let occurrence = catalog.occurrence(id: claim.occurrenceID),
            let theme = catalog.theme(id: occurrence.themeID)
        else { return nil }
        return SeasonalInvitationPresentation(claim: claim, occurrence: occurrence, theme: theme)
    }

    @discardableResult
    public func resolve(_ claim: SeasonalInvitationClaim, activate: Bool) -> Bool {
        guard pending == claim, let occurrence = catalog.occurrence(id: claim.occurrenceID) else { return false }
        pending = nil
        if activate { state.selectedThemeID = occurrence.themeID }
        markHandled(occurrence)
        persist()
        return true
    }

    /// Losing the host releases only the claim. It does not record a choice.
    public func release(owner: UUID) {
        if pending?.owner == owner { pending = nil }
    }

    private func markHandled(_ occurrence: SeasonalOccurrence) {
        state.handledOccurrenceIDs.insert(occurrence.id)
        state.unlockedThemeIDs.insert(occurrence.themeID)
    }

    private static func importLegacy(defaults: UserDefaults, catalog: SeasonalAppearanceCatalog) -> State {
        var imported = State()
        if let raw = defaults.string(forKey: legacyAppearanceKey) {
            if let base = WiFiLensBaseAppearance(rawValue: raw) {
                imported.base = base
            } else if let seasonal = catalog.themes.first(where: { $0.legacyAppearanceValue == raw }) {
                imported.selectedThemeID = seasonal.id
                // Old seasonal selections overwrote the base. System is a documented fallback;
                // required scheme remains supplied by the unchanged seasonal palette.
            }
        }
        for occurrence in catalog.occurrences {
            if let key = occurrence.legacyHandledStorageKey, defaults.bool(forKey: key) {
                imported.handledOccurrenceIDs.insert(occurrence.id)
                imported.unlockedThemeIDs.insert(occurrence.themeID)
            }
        }
        return imported
    }

    private func persist() {
        guard persistenceSupported, let data = try? JSONEncoder().encode(state) else { return }
        defaults.set(data, forKey: Self.storageKey)
        defaults.set(
            catalog.theme(id: state.selectedThemeID)?.legacyAppearanceValue ?? state.base.rawValue,
            forKey: Self.legacyAppearanceKey
        )
        for occurrence in catalog.occurrences {
            if let legacyKey = occurrence.legacyHandledStorageKey {
                defaults.set(isHandled(occurrence.id), forKey: legacyKey)
            }
        }
    }

    #if DEBUG
        public func debugClaim(occurrenceID: String, owner: UUID) {
            guard catalog.occurrence(id: occurrenceID) != nil, pending == nil else { return }
            pending = SeasonalInvitationClaim(token: UUID(), owner: owner, occurrenceID: occurrenceID)
        }

        public func debugActivate(occurrenceID: String) {
            guard let occurrence = catalog.occurrence(id: occurrenceID) else { return }
            state.selectedThemeID = occurrence.themeID
            markHandled(occurrence)
            persist()
        }

        public func debugReset(occurrenceID: String) {
            guard let occurrence = catalog.occurrence(id: occurrenceID) else { return }
            if pending?.occurrenceID == occurrenceID { pending = nil }
            state.handledOccurrenceIDs.remove(occurrenceID)
            let anotherHandledOccurrence = catalog.occurrences.contains {
                $0.themeID == occurrence.themeID && isHandled($0.id)
            }
            if !anotherHandledOccurrence { state.unlockedThemeIDs.remove(occurrence.themeID) }
            if state.selectedThemeID == occurrence.themeID || state.selectedThemeID == nil {
                state.selectedThemeID = nil
                state.base = .system
            }
            persist()
        }
    #endif
}

/// The host supplies only a placement, and the registered artwork owns layout.
struct SeasonalDecoration: View {
    enum Placement: Equatable { case overview, sidebar }

    @Environment(\.wiFiLensAppearanceTheme) private var appearance
    let placement: Placement

    var body: some View {
        if let theme = appearance.seasonalTheme,
            let artwork = placement == .overview ? theme.overviewDecoration : theme.sidebarDecoration
        {
            GeometryReader { geometry in
                artwork(geometry.size)
            }
            .wiFiLensStaticDecoration()
        }
    }
}

#if DEBUG
    /// Shared local-only commands; the editions never need per-theme menu wiring.
    @MainActor
    public struct SeasonalDebugMenu: View {
        private let store = SeasonalAppearanceStore.shared
        private let showInvitation: (String) -> Void

        public init(showInvitation: @escaping (String) -> Void) {
            self.showInvitation = showInvitation
        }

        public var body: some View {
            Menu("Seasonal Themes") {
                ForEach(store.catalog.occurrences) { occurrence in
                    Menu(occurrence.id) {
                        Button("Show Invitation Now") { showInvitation(occurrence.id) }
                        Button("Activate Theme") { store.debugActivate(occurrenceID: occurrence.id) }
                        Button("Reset Event State") { store.debugReset(occurrenceID: occurrence.id) }
                    }
                }
            }
        }
    }
#endif

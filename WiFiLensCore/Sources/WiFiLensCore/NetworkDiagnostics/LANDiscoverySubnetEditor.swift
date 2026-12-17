import AppKit
import SwiftUI

struct LANDiscoverySubnetDraft: Identifiable, Equatable, Sendable {
    let id = UUID()
    var address = LANDiscoveryIPv4Input()
    var prefix = ""

    static func acceptsPrefix(_ text: String) -> Bool {
        text.isEmpty || (text.utf8.count <= 2 && text.utf8.allSatisfy { (48...57).contains($0) }
            && Int(text).map { (0...32).contains($0) } == true)
    }

    enum Resolution: Equatable {
        case empty, missingAddress, missingPrefix, unsupportedPrefix, notPrivate
        case subnet(LANDiscoverySubnet)

        var subnet: LANDiscoverySubnet? {
            guard case .subnet(let subnet) = self else { return nil }
            return subnet
        }
    }

    var resolution: Resolution {
        if address.isEmpty && prefix.isEmpty { return .empty }
        guard let address = address.address else { return .missingAddress }
        guard let prefix = Int(prefix), Self.acceptsPrefix(self.prefix) else { return .missingPrefix }
        guard (22...32).contains(prefix) else { return .unsupportedPrefix }
        guard let subnet = LANDiscoverySubnet("\(address)/\(prefix)") else { return .notPrivate }
        return .subnet(subnet)
    }
}

struct LANDiscoveryCustomPlan: Sendable {
    static let rowLimit = 8
    /// Enough for five explicitly entered /24s, without increasing any single range limit.
    static let addressLimit = 1_280

    let subnets: [LANDiscoverySubnet]
    /// Groups follow editor order. Overlap is reused, not replaced by a broader CIDR.
    let addressGroups: [[UInt32]]

    struct Preview: Equatable {
        let resolution: LANDiscoverySubnetDraft.Resolution
        var overlap = false
    }

    struct Evaluation {
        let preview: [UUID: Preview]
        let addressCount: Int
        let plan: LANDiscoveryCustomPlan?

        var exceedsCapacity: Bool { addressCount > LANDiscoveryCustomPlan.addressLimit }
    }

    static func evaluate(_ drafts: [LANDiscoverySubnetDraft]) -> Evaluation {
        guard !drafts.isEmpty, drafts.count <= rowLimit else {
            return .init(preview: [:], addressCount: 0, plan: nil)
        }
        var preview: [UUID: Preview] = [:]
        var subnets: [LANDiscoverySubnet] = []
        var addressGroups: [[UInt32]] = []
        var accepted = Set<UInt32>()
        var allValid = true
        for draft in drafts {
            let resolution = draft.resolution
            guard let subnet = resolution.subnet else {
                preview[draft.id] = .init(resolution: resolution)
                allValid = false
                continue
            }
            let newAddresses = subnet.hosts.filter { accepted.insert($0).inserted }
            preview[draft.id] = .init(resolution: resolution, overlap: newAddresses.count < subnet.hosts.count)
            if !subnets.contains(subnet) { subnets.append(subnet) }
            if !newAddresses.isEmpty { addressGroups.append(newAddresses) }
        }
        return .init(preview: preview, addressCount: accepted.count,
            plan: allValid && accepted.count <= addressLimit ? .init(subnets: subnets, addressGroups: addressGroups) : nil)
    }
}

struct LANDiscoverySubnetEditor: View {
    private enum Metrics {
        static let addressWidth: CGFloat = 151
        static let prefixWidth: CGFloat = 76
        static let actionWidth: CGFloat = 24
        static let fieldHeight: CGFloat = 24
        static let spacing: CGFloat = 10
        static let inset: CGFloat = 3
        static let rowStride: CGFloat = 31
    }

    @Binding var drafts: [LANDiscoverySubnetDraft]
    let evaluation: LANDiscoveryCustomPlan.Evaluation
    let availableHeight: CGFloat
    enum IssueField: Equatable { case address, prefix }

    struct RowIssue {
        let index: Int
        let id: UUID
        let message: String.LocalizationValue
        let field: IssueField
    }

    private struct RevealRequest: Equatable {
        var rowID: UUID
        var alignBottom: Bool
        var field: IssueField? = nil
        let id = UUID()
    }

    @State private var revealRow: RevealRequest?
    @State private var headerHeight: CGFloat = 14
    @State private var footerHeight: CGFloat = 22

    static func availableHeight(
        pageHeight: CGFloat, commandHeight: CGFloat, summaryHeight: CGFloat, hasDevices: Bool
    ) -> CGFloat {
        // The result split needs room for both its table and inspector. The
        // editor adapts to the measured command and summary, never the reverse.
        let resultsSpace: CGFloat = hasDevices ? 220 : 145
        return max(0, pageHeight - commandHeight - summaryHeight - resultsSpace - 12)
    }

    static func rowsViewportHeight(draftCount: Int, availableHeight: CGFloat, chromeHeight: CGFloat) -> CGFloat {
        guard draftCount > 0 else { return 0 }
        let wholeRows = ((availableHeight - chromeHeight - 3) / Metrics.rowStride).rounded(.down)
        let count = min(CGFloat(draftCount), 3, max(1, wholeRows))
        return Metrics.rowStride * count + 3
    }

    static func footerIssue(in drafts: [LANDiscoverySubnetDraft]) -> RowIssue? {
        // Keep the jump to the first blocking row available at any scroll
        // position. A single row is already visible and needs no jump action.
        guard drafts.count > 1 else { return nil }
        for (index, draft) in drafts.enumerated() {
            let reason: (String.LocalizationValue, IssueField)
            switch draft.resolution {
            case .subnet: continue
            case .empty, .missingAddress: reason = ("lan_discovery.ipv4_required", .address)
            case .missingPrefix: reason = ("lan_discovery.prefix_required", .prefix)
            case .unsupportedPrefix: reason = ("lan_discovery.prefix_scope_limit", .prefix)
            case .notPrivate: reason = ("lan_discovery.private_scope_required", .address)
            }
            return RowIssue(index: index, id: draft.id, message: reason.0, field: reason.1)
        }
        return nil
    }

    var body: some View {
        let viewportHeight = Self.rowsViewportHeight(draftCount: drafts.count,
            availableHeight: availableHeight, chromeHeight: headerHeight + footerHeight + 16)
        VStack(alignment: .leading, spacing: 5) {
            header
                .padding(.horizontal, Metrics.inset)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach($drafts) { $draft in
                            row($draft)
                                .id(draft.id)
                        }
                    }
                    .padding(.horizontal, Metrics.inset)
                    .padding(.vertical, Metrics.inset)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.visible)
                .onChange(of: revealRow) { _, request in
                    guard let request else { return }
                    proxy.scrollTo(request.rowID, anchor: request.alignBottom ? .bottom : nil)
                }
            }
            .frame(height: viewportHeight)
            footer(issue: Self.footerIssue(in: drafts))
                .padding(.horizontal, Metrics.inset)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
        }
        .frame(maxWidth: 540, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var header: some View {
        HStack(spacing: Metrics.spacing) {
            Text("lan_discovery.ipv4_address")
                .frame(width: Metrics.addressWidth, alignment: .leading)
            Text("lan_discovery.prefix_column")
                .frame(width: Metrics.prefixWidth, alignment: .leading)
            Text("lan_discovery.normalized_subnet")
                .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear
                .frame(width: Metrics.actionWidth, height: 1)
                .accessibilityHidden(true)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private func footer(issue: RowIssue?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button {
                    guard drafts.count < LANDiscoveryCustomPlan.rowLimit else { return }
                    let draft = LANDiscoverySubnetDraft()
                    drafts.append(draft)
                    revealRow = .init(rowID: draft.id, alignBottom: true)
                } label: {
                    Label("lan_discovery.add_subnet", systemImage: "plus")
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .disabled(drafts.count >= LANDiscoveryCustomPlan.rowLimit)
                .accessibilityIdentifier("lan-discovery-add-subnet")

                Spacer(minLength: 4)
                if drafts.count >= LANDiscoveryCustomPlan.rowLimit {
                    Text(String.localizedStringWithFormat(
                        String(localized: "lan_discovery.max_subnet_rows"), LANDiscoveryCustomPlan.rowLimit
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                }
                if evaluation.addressCount > 0 && !evaluation.exceedsCapacity {
                    Text(String.localizedStringWithFormat(
                        String(localized: "lan_discovery.scope_capacity"),
                        evaluation.addressCount, LANDiscoveryCustomPlan.addressLimit
                    ))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("lan-discovery-capacity")
                }
            }
            if evaluation.exceedsCapacity {
                warning(String.localizedStringWithFormat(
                    String(localized: "lan_discovery.scope_over_capacity"),
                    evaluation.addressCount, LANDiscoveryCustomPlan.addressLimit
                ))
                .accessibilityIdentifier("lan-discovery-capacity")
            }
            if let issue {
                Button {
                    revealRow = .init(rowID: issue.id, alignBottom: false, field: issue.field)
                } label: {
                    Label {
                        Text(verbatim: String.localizedStringWithFormat(
                            String(localized: "lan_discovery.edit_row_issue"),
                            issue.index + 1, String(localized: issue.message)
                        ))
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                    } icon: {
                        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                    }
                }
                .font(.caption)
                .buttonStyle(.borderless)
                .accessibilityIdentifier("lan-discovery-hidden-row-issue")
            }
        }
    }

    private func row(_ draft: Binding<LANDiscoverySubnetDraft>) -> some View {
        let id = draft.wrappedValue.id
        return HStack(spacing: Metrics.spacing) {
            LANDiscoveryIPv4Field(value: draft.address, focusRequest: focusRequest(for: id, field: .address)) {
                revealRow = .init(rowID: id, alignBottom: false)
            }
                .frame(width: Metrics.addressWidth, height: Metrics.fieldHeight)
            LANDiscoveryPrefixField(value: draft.prefix, focusRequest: focusRequest(for: id, field: .prefix)) {
                revealRow = .init(rowID: id, alignBottom: false)
            }
                .frame(width: 56, height: Metrics.fieldHeight)
                .frame(width: Metrics.prefixWidth, alignment: .leading)
            Group {
                if let preview = evaluation.preview[id] { resolution(preview) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            RemoveSubnetButton {
                guard drafts.count > 1 else { return }
                drafts.removeAll { $0.id == id }
            }
            .frame(width: Metrics.actionWidth)
            .disabled(drafts.count == 1)
        }
        .frame(height: 28, alignment: .leading)
    }

    private func focusRequest(for rowID: UUID, field: IssueField) -> UUID? {
        guard let revealRow, revealRow.rowID == rowID, revealRow.field == field else { return nil }
        return revealRow.id
    }

    @ViewBuilder
    private func resolution(_ preview: LANDiscoveryCustomPlan.Preview) -> some View {
        switch preview.resolution {
        case .empty:
            Text(verbatim: "—")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        case .missingAddress:
            Text("lan_discovery.ipv4_required").font(.caption).foregroundStyle(.secondary).lineLimit(2)
        case .missingPrefix:
            Text("lan_discovery.prefix_required").font(.caption).foregroundStyle(.secondary).lineLimit(2)
        case .unsupportedPrefix:
            warning(String(localized: "lan_discovery.prefix_scope_limit"))
        case .notPrivate:
            warning(String(localized: "lan_discovery.private_scope_required"))
        case .subnet(let subnet):
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: subnet.label)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .help(subnet.label)
                if preview.overlap {
                    Text("lan_discovery.scope_overlap")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help(Text("lan_discovery.scope_overlap"))
                }
            }
        }
    }

    private func warning(_ message: String) -> some View {
        Label {
            Text(verbatim: message)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .help(message)
        } icon: {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(Color(nsColor: .systemOrange))
                .accessibilityHidden(true)
        }
        .font(.caption)
    }

    private struct RemoveSubnetButton: View {
        let action: () -> Void
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            Button(action: action) {
                Label("lan_discovery.remove_subnet", systemImage: "minus")
                    .labelStyle(.iconOnly)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isEnabled ? HierarchicalShapeStyle.secondary : .quaternary)
                    .frame(width: 24, height: 24)
                    .background(.primary.opacity(isEnabled && isHovered ? 0.08 : 0), in: .rect(cornerRadius: 5))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .help(Text("lan_discovery.remove_subnet"))
            .accessibilityIdentifier("lan-discovery-remove-subnet")
        }
    }
}

/// AppKit validates the proposed editor value before it is displayed.
private struct LANDiscoveryPrefixField: NSViewRepresentable {
    @Binding var value: String
    var focusRequest: UUID?
    let onFocus: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    func makeNSView(context: Context) -> LANDiscoveryPrefixControl {
        LANDiscoveryPrefixControl(frame: .zero)
    }

    func updateNSView(_ control: LANDiscoveryPrefixControl, context: Context) {
        control.onChange = { value = $0 }
        control.onFocus = onFocus
        control.update(value: value, enabled: isEnabled)
        control.handleFocusRequest(focusRequest)
    }
}

final class LANDiscoveryPrefixControl: NSTextField, NSTextFieldDelegate {
    var onChange: ((String) -> Void)?
    var onFocus: (() -> Void)?
    private var lastFocusRequest: UUID?

    override init(frame: NSRect) {
        super.init(frame: frame)
        isBezeled = true
        bezelStyle = .roundedBezel
        isEditable = true
        isSelectable = true
        cell?.usesSingleLineMode = true
        formatter = PrefixFormatter()
        delegate = self
        font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        placeholderString = "24"
        setAccessibilityIdentifier("lan-discovery-prefix")
        setAccessibilityLabel(String(localized: "lan_discovery.prefix_length"))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func update(value: String, enabled: Bool) {
        isEnabled = enabled
        guard LANDiscoverySubnetDraft.acceptsPrefix(value) else { return }
        if let editor = currentEditor() {
            guard editor.string != value else { return }
            editor.string = value
            editor.selectedRange = NSRange(location: value.utf16.count, length: 0)
        } else if stringValue != value {
            stringValue = value
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let value = currentEditor()?.string, LANDiscoverySubnetDraft.acceptsPrefix(value) else { return }
        onChange?(value)
    }

    func handleFocusRequest(_ request: UUID?) {
        guard isEnabled, let request, lastFocusRequest != request else { return }
        lastFocusRequest = request
        Task { @MainActor [weak self] in
            guard let self, isEnabled, lastFocusRequest == request else { return }
            selectText(nil)
        }
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { revealWhenFocused() }
        return accepted
    }

    override func selectText(_ sender: Any?) {
        super.selectText(sender)
        revealWhenFocused()
    }

    private func revealWhenFocused() {
        Task { @MainActor [weak self] in
            guard let self, currentEditor() != nil else { return }
            onFocus?()
        }
    }

    private final class PrefixFormatter: Formatter {
        override func string(for obj: Any?) -> String? { obj as? String }

        override func getObjectValue(
            _ obj: AutoreleasingUnsafeMutablePointer<AnyObject?>?, for string: String,
            errorDescription error: AutoreleasingUnsafeMutablePointer<NSString?>?
        ) -> Bool {
            guard LANDiscoverySubnetDraft.acceptsPrefix(string) else { return false }
            obj?.pointee = string as NSString
            return true
        }

        override func isPartialStringValid(
            _ partialString: String, newEditingString: AutoreleasingUnsafeMutablePointer<NSString?>?,
            errorDescription error: AutoreleasingUnsafeMutablePointer<NSString?>?
        ) -> Bool {
            LANDiscoverySubnetDraft.acceptsPrefix(partialString)
        }
    }
}

struct LANDiscoveryRangeProgress: Identifiable {
    let subnet: LANDiscoverySubnet
    let total: Int
    private(set) var checked = 0
    private(set) var completed = 0

    var id: String { subnet.label }

    mutating func record(address: UInt32, completed: Bool) {
        guard subnet.hosts.contains(address) else { return }
        checked += 1
        if completed { self.completed += 1 }
    }
}

import AppKit
import SwiftUI

/// Editing state is independent of the native field editor and of scan targets.
struct LANDiscoveryIPv4Input: Equatable, Sendable {
    struct Cursor: Equatable, Sendable {
        let index: Int
        let offset: Int
        var selectOctet = false
        var advancedWhileTyping = false
    }

    private(set) var octets = Array(repeating: "", count: 4)

    init() {}

    init?(address: String) {
        let pieces = address.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard pieces.count == 4, pieces.allSatisfy({ !$0.isEmpty && Self.accepts($0) }) else { return nil }
        self.octets = pieces.compactMap { UInt8($0) }.map(String.init)
    }

    var isEmpty: Bool { octets.allSatisfy(\.isEmpty) }

    var address: String? {
        let values = octets.compactMap { UInt8($0) }
        return values.count == 4 ? values.map(String.init).joined(separator: ".") : nil
    }

    static func accepts(_ value: String) -> Bool {
        value.isEmpty || (value.utf8.count <= 3 && value.utf8.allSatisfy { (48...57).contains($0) } && UInt8(value) != nil)
    }

    mutating func replace(at index: Int, with value: String) {
        guard octets.indices.contains(index), Self.accepts(value) else { return }
        octets[index] = value
    }

    mutating func insert(_ text: String, at index: Int, selection: NSRange) -> Cursor? {
        guard octets.indices.contains(index) else { return nil }
        if text == "." {
            guard index < 3 else { return .init(index: index, offset: octets[index].utf16.count) }
            if octets[index].isEmpty { return .init(index: index, offset: 0) }
            return .init(index: index + 1, offset: 0, selectOctet: true)
        }
        if text.contains(".") {
            guard let pasted = Self(address: text) else { return nil }
            self = pasted
            return .init(index: 3, offset: octets[3].utf16.count)
        }
        guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        let original = octets[index]
        guard let range = Range(selection, in: original) else { return nil }
        let candidate = original.replacingCharacters(in: range, with: text)
        let caret = selection.location + text.utf16.count
        let appendedDigit = text.utf8.count == 1 && selection.length == 0 && selection.location == original.utf16.count

        if !Self.accepts(candidate) {
            // Carry a digit after 25 only during continuous entry into an
            // empty octet. An invalid edit must not overwrite an existing neighbor.
            guard appendedDigit, index < 3, original == "25", octets[index + 1].isEmpty else { return nil }
            octets[index + 1] = text
            return .init(index: index + 1, offset: text.utf16.count)
        }
        octets[index] = candidate
        if index < 3, caret == candidate.utf16.count, text.utf8.count == 1,
            candidate.count == 3 || candidate.count == 2 && (UInt8(candidate) ?? 0) > 25 {
            return .init(index: index + 1, offset: 0, selectOctet: true, advancedWhileTyping: true)
        }
        return .init(index: index, offset: caret)
    }
}

/// Four native number editors share a single bezel and focus indication.
struct LANDiscoveryIPv4Field: NSViewRepresentable {
    @Binding var value: LANDiscoveryIPv4Input
    var focusRequest: UUID?
    let onFocus: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    func makeNSView(context: Context) -> LANDiscoveryIPv4Control {
        LANDiscoveryIPv4Control(frame: .zero)
    }

    func updateNSView(_ control: LANDiscoveryIPv4Control, context: Context) {
        control.onChange = { value = $0 }
        control.onFocus = onFocus
        control.update(value: value, enabled: isEnabled)
        control.handleFocusRequest(focusRequest)
    }
}

final class LANDiscoveryIPv4Control: NSView, NSTextFieldDelegate {
    private let stack = NSStackView()
    private var fields: [NSTextField] = []
    private var value = LANDiscoveryIPv4Input()
    private(set) var focusedIndex: Int?
    private var automaticFocusIndex: Int?
    private var lastFocusRequest: UUID?
    private var applyingChange = false
    private var enabled = true
    var onChange: ((LANDiscoveryIPv4Input) -> Void)?
    var onFocus: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.distribution = .fill
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(String(localized: "lan_discovery.ipv4_address"))
        setAccessibilityIdentifier("lan-discovery-ipv4")

        for index in 0..<4 {
            if index > 0 {
                let dot = NSTextField(labelWithString: ".")
                dot.textColor = .secondaryLabelColor
                dot.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
                dot.setContentHuggingPriority(.required, for: .horizontal)
                dot.setAccessibilityElement(false)
                stack.addArrangedSubview(dot)
            }
            let field = NSTextField(frame: .zero)
            let cell = OctetCell(textCell: "")
            cell.editor.onInsert = { [weak self] text, selection in
                self?.insert(text, at: index, selection: selection)
            }
            cell.editor.onFocusChange = { [weak self] focused in
                guard let self else { return }
                if focused {
                    updateFocus(index)
                } else if focusedIndex == index {
                    updateFocus(nil)
                }
            }
            field.cell = cell
            field.isEditable = true
            field.isSelectable = true
            field.cell?.usesSingleLineMode = true
            field.alignment = .center
            field.isBordered = false
            field.isBezeled = false
            field.drawsBackground = false
            field.focusRingType = .none
            field.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            field.setAccessibilityPlaceholderValue("0")
            field.delegate = self
            field.setAccessibilityLabel(String.localizedStringWithFormat(
                String(localized: "lan_discovery.ipv4_octet"), index + 1
            ))
            field.setAccessibilityIdentifier("lan-discovery-ipv4-octet-\(index + 1)")
            stack.addArrangedSubview(field)
            if let first = fields.first { field.widthAnchor.constraint(equalTo: first.widthAnchor).isActive = true }
            fields.append(field)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize { .init(width: 151, height: 24) }

    func handleFocusRequest(_ request: UUID?) {
        guard enabled, let request, lastFocusRequest != request else { return }
        lastFocusRequest = request
        Task { @MainActor [weak self] in
            guard let self, enabled, lastFocusRequest == request else { return }
            let index = value.octets.firstIndex(where: \.isEmpty) ?? 0
            _ = focus(.init(index: index, offset: 0, selectOctet: true))
        }
    }

    func showsPlaceholder(at index: Int) -> Bool {
        value.octets[index].isEmpty && focusedIndex != index
    }

    private func updateFocus(_ index: Int?) {
        guard focusedIndex != index else { return }
        let enteringAddress = focusedIndex == nil && index != nil
        focusedIndex = index
        needsDisplay = true
        if enteringAddress {
            Task { @MainActor [weak self] in
                guard let self, focusedIndex != nil else { return }
                onFocus?()
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let bezel = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 5, yRadius: 5)
        let focus = focusedIndex != nil && enabled
        (enabled ? NSColor.textBackgroundColor : .controlBackgroundColor).setFill()
        bezel.fill()
        (focus ? NSColor.keyboardFocusIndicatorColor : .separatorColor).setStroke()
        bezel.lineWidth = focus ? 1.5 : 1
        bezel.stroke()
        // Draw hints outside the live editor: changing its native placeholder
        // while it gains or loses focus can restart AppKit's editing session.
        for (index, field) in fields.enumerated() where showsPlaceholder(at: index) {
            let zero = NSAttributedString(string: "0", attributes: [
                .foregroundColor: enabled ? NSColor.placeholderTextColor : .disabledControlTextColor,
                .font: field.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
            ])
            let size = zero.size()
            let rect = convert(field.bounds, from: field)
            zero.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    func update(value: LANDiscoveryIPv4Input, enabled: Bool) {
        let previous = self.value
        self.value = value
        if previous != value { needsDisplay = true }
        for (index, field) in fields.enumerated() where previous.octets[index] != value.octets[index] {
            if let editor = field.currentEditor() as? NSTextView {
                // An AppKit notification already reflected ordinary user edits.
                if editor.string != value.octets[index] {
                    editor.string = value.octets[index]
                    editor.setSelectedRange(.init(location: editor.string.utf16.count, length: 0))
                }
            } else {
                field.stringValue = value.octets[index]
            }
        }
        if self.enabled != enabled {
            self.enabled = enabled
            fields.forEach { $0.isEnabled = enabled }
            needsDisplay = true
        }
    }

    func controlTextDidBeginEditing(_ notification: Notification) {
        if let index = fieldIndex(notification.object) { updateFocus(index) }
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        if focusedIndex == fieldIndex(notification.object) { updateFocus(nil) }
    }

    func controlTextDidChange(_ notification: Notification) {
        guard !applyingChange, let index = fieldIndex(notification.object),
            let editor = fields[index].currentEditor() as? NSTextView else { return }
        let text = editor.string
        guard LANDiscoveryIPv4Input.accepts(text) else {
            editor.string = value.octets[index]
            editor.setSelectedRange(.init(location: editor.string.utf16.count, length: 0))
            return
        }
        automaticFocusIndex = nil
        value.replace(at: index, with: text)
        needsDisplay = true
        onChange?(value)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard let index = fieldIndex(control) else { return false }
        let selected = textView.selectedRange()
        let length = textView.string.utf16.count
        automaticFocusIndex = nil
        switch command {
        case #selector(NSResponder.moveLeft(_:)) where index > 0 && selected.length == 0 && selected.location == 0:
            return focus(.init(index: index - 1, offset: value.octets[index - 1].utf16.count))
        case #selector(NSResponder.moveRight(_:)) where index < 3 && selected.length == 0 && selected.location == length:
            return focus(.init(index: index + 1, offset: 0))
        case #selector(NSResponder.deleteBackward(_:)) where index > 0 && selected.length == 0 && selected.location == 0:
            let previous = index - 1
            var edited = value
            edited.replace(at: previous, with: String(value.octets[previous].dropLast()))
            apply(edited, movingTo: .init(index: previous, offset: edited.octets[previous].utf16.count))
            return true
        case #selector(NSResponder.insertTab(_:)) where index < 3:
            return focus(.init(index: index + 1, offset: 0, selectOctet: true))
        case #selector(NSResponder.insertBacktab(_:)) where index > 0:
            return focus(.init(index: index - 1, offset: 0, selectOctet: true))
        default:
            return false
        }
    }

    private func fieldIndex(_ object: Any?) -> Int? {
        guard let field = object as? NSTextField else { return nil }
        return fields.firstIndex { $0 === field }
    }

    private func insert(_ text: String, at index: Int, selection: NSRange) {
        guard enabled else { return }
        let afterAutomaticAdvance = automaticFocusIndex == index
        automaticFocusIndex = nil
        // A dot typed immediately after an automatic advance belongs to the
        // boundary we just crossed, not to the unedited next octet.
        if text == ".", afterAutomaticAdvance { return }
        var edited = value
        guard let cursor = edited.insert(text, at: index, selection: selection) else {
            NSSound.beep()
            return
        }
        apply(edited, movingTo: cursor)
        if cursor.advancedWhileTyping { automaticFocusIndex = cursor.index }
    }

    private func apply(_ edited: LANDiscoveryIPv4Input, movingTo cursor: LANDiscoveryIPv4Input.Cursor) {
        applyingChange = true
        defer { applyingChange = false }
        let previous = value
        value = edited
        for (index, field) in fields.enumerated() where previous.octets[index] != edited.octets[index] {
            let replacement = edited.octets[index]
            if let editor = field.currentEditor() as? NSTextView {
                let range = NSRange(location: 0, length: editor.string.utf16.count)
                if editor.shouldChangeText(in: range, replacementString: replacement) {
                    editor.replaceCharacters(in: range, with: replacement)
                    editor.didChangeText()
                }
            } else {
                field.stringValue = replacement
            }
        }
        if previous != edited {
            needsDisplay = true
            onChange?(value)
        }
        _ = focus(cursor)
    }

    @discardableResult
    private func focus(_ cursor: LANDiscoveryIPv4Input.Cursor) -> Bool {
        guard window != nil else { return false }
        let field = fields[cursor.index]
        if field.currentEditor() == nil { field.selectText(nil) }
        guard let editor = field.currentEditor() else { return false }
        let length = value.octets[cursor.index].utf16.count
        editor.selectedRange = cursor.selectOctet
            ? NSRange(location: 0, length: length)
            : NSRange(location: min(cursor.offset, length), length: 0)
        updateFocus(cursor.index)
        return true
    }

    private final class OctetCell: NSTextFieldCell {
        let editor = OctetEditor(frame: .zero)

        override func fieldEditor(for controlView: NSView) -> NSTextView? {
            editor.isFieldEditor = true
            editor.isRichText = false
            editor.importsGraphics = false
            editor.allowsUndo = true
            return editor
        }
    }

    private final class OctetEditor: NSTextView {
        var onInsert: ((String, NSRange) -> Void)?
        var onFocusChange: ((Bool) -> Void)?

        override func becomeFirstResponder() -> Bool {
            let accepted = super.becomeFirstResponder()
            if accepted { onFocusChange?(true) }
            return accepted
        }

        override func resignFirstResponder() -> Bool {
            let accepted = super.resignFirstResponder()
            if accepted { onFocusChange?(false) }
            return accepted
        }

        override func insertText(_ insertString: Any, replacementRange: NSRange) {
            let text = (insertString as? String) ?? (insertString as? NSAttributedString)?.string
            guard let text, let onInsert else {
                super.insertText(insertString, replacementRange: replacementRange)
                return
            }
            onInsert(text, replacementRange.location == NSNotFound ? selectedRange() : replacementRange)
        }

        override func readSelection(from pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
            guard let text = pasteboard.string(forType: .string), let onInsert else { return false }
            onInsert(text, selectedRange())
            return true
        }
    }
}

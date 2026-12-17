import AppKit
import SwiftUI

/// A field to write in on a friend's record. SwiftUI's own `TextField` won't do here: it
/// measures every field in the app with something they share, and now and then
/// gives one the height of another (the search box's, or one from before), so
/// the words are cut off. This one measures itself.
struct GiftField: NSViewRepresentable {
    let title: String
    @Binding var text: String
    let font: NSFont
    /// More than one: it wraps, and grows with what's written.
    var lines = 1
    let hasKeys: Bool
    /// It took the keys, or gave them up.
    let onKeys: (Bool) -> Void
    /// Tab (1) and Shift-Tab (-1).
    let onTab: (Int) -> Void

    /// More air between the lines than the font has.
    private static func spaced(_ font: NSFont) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = (font.pointSize * 0.17).rounded()
        return style
    }

    /// As it's written, with that.
    private static func written(_ text: String, _ font: NSFont) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.white, .paragraphStyle: spaced(font)])
    }

    /// The height those words take at that width, one line or more.
    static func height(_ text: String, _ font: NSFont, width: CGFloat, lines: Int) -> CGFloat {
        func height(_ text: String) -> CGFloat {
            let cell = NSTextFieldCell(textCell: text)
            cell.font = font
            cell.wraps = lines > 1
            if lines > 1 { cell.attributedStringValue = written(text, font) }
            return cell.cellSize(forBounds: CGRect(x: 0, y: 0, width: lines > 1 ? width : 10_000, height: 10_000)).height
        }
        guard lines > 1 else { return max(height("X"), text.isEmpty ? 0 : height(text)) }
        // (A line only just begun counts too.)
        let least = height(Array(repeating: "X", count: lines).joined(separator: "\n"))
        return max(least, height(text.hasSuffix("\n") ? text + "X" : text))
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Field, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        return CGSize(width: width, height: Self.height(text, font, width: width, lines: lines))
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field(string: text)
        (field.isBordered, field.drawsBackground, field.focusRingType) = (false, false, .none)
        (field.textColor, field.font) = (.white, font)
        field.cell?.wraps = lines > 1
        field.cell?.isScrollable = lines == 1
        field.lineBreakMode = lines > 1 ? .byWordWrapping : .byClipping
        field.setAccessibilityLabel(title)
        if lines > 1 { field.spacing = Self.spaced(font) }
        field.delegate = context.coordinator
        field.onKeys = { [coordinator = context.coordinator] in coordinator.parent.onKeys($0) }
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        let editor = field.currentEditor() as? NSTextView, isNew = field.font != font
        if isNew { field.font = font }
        // (Chinese and the like, still being put together, is left be.)
        if field.stringValue != text, editor?.hasMarkedText() != true { field.stringValue = text }
        if lines > 1 {
            field.spacing = Self.spaced(font)
            if editor == nil, isNew || field.attributedStringValue != Self.written(text, font) { field.attributedStringValue = Self.written(text, font) }
            field.spaceOut()
        }
        field.wantsKeys = hasKeys
        if hasKeys { field.takeKeys() } else if editor != nil { field.window?.makeFirstResponder(nil) }
    }

    @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: GiftField

        init(_ parent: GiftField) { self.parent = parent }

        func controlTextDidChange(_ note: Notification) {
            (note.object as? Field)?.spaceOut()
            guard let field = note.object as? NSTextField,
                  (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
            parent.text = field.stringValue
            // Only so much fits: what was left out goes from the field too.
            if field.stringValue != parent.text { field.stringValue = parent.text }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.insertTab): parent.onTab(1)
            case #selector(NSResponder.insertBacktab): parent.onTab(-1)
            case #selector(NSResponder.insertNewline) where parent.lines > 1: textView.insertNewlineIgnoringFieldEditor(nil)
            default: return false
            }
            return true
        }
    }

    final class Field: NSTextField {
        var onKeys: (Bool) -> Void = { _ in }
        var wantsKeys = false
        /// Between the lines, where there are several.
        var spacing: NSParagraphStyle?
        /// The window's one editor goes from field to field: its caret is
        /// orange only here.
        private var caretBefore: NSColor?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if wantsKeys { takeKeys() }
        }

        func takeKeys() {
            guard let window, currentEditor() == nil else { return }
            window.makeFirstResponder(self)
        }

        override func becomeFirstResponder() -> Bool {
            guard super.becomeFirstResponder() else { return false }
            if let editor = currentEditor() as? NSTextView {
                caretBefore = caretBefore ?? editor.insertionPointColor
                editor.insertionPointColor = NSColor(GiftInk.orange)
            }
            spaceOut()
            onKeys(true)
            return true
        }

        /// The editor knows only the font: told of the rest.
        func spaceOut() {
            guard let spacing, let editor = currentEditor() as? NSTextView, let words = editor.textStorage, !editor.hasMarkedText() else { return }
            editor.defaultParagraphStyle = spacing
            editor.typingAttributes[.paragraphStyle] = spacing
            words.addAttribute(.paragraphStyle, value: spacing, range: NSRange(location: 0, length: words.length))
        }

        override func textDidEndEditing(_ notification: Notification) {
            super.textDidEndEditing(notification)
            guard currentEditor() == nil else { return } // (Return: still in it)
            if let caretBefore { (notification.object as? NSTextView)?.insertionPointColor = caretBefore }
            caretBefore = nil
            (notification.object as? NSTextView)?.defaultParagraphStyle = nil
            onKeys(false)
        }
    }
}

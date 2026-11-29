import AppKit

/// Formatting in the chat field, as in Slack or ChatGPT: the agents read Markdown, so a style wraps the selection in
/// its Markdown markers (or inserts them around the cursor). Applying a style to text that already has it removes it.
@MainActor
enum MarkdownInput {
    enum Style: CaseIterable, Identifiable {
        case bold, italic, strikethrough, code, codeBlock, link, quote, list
        var id: Self { self }

        var title: String {
            switch self {
            case .bold: L("Bold")
            case .italic: L("Italic")
            case .strikethrough: L("Strikethrough")
            case .code: L("Code")
            case .codeBlock: L("Code block")
            case .link: L("Link")
            case .quote: L("Quote")
            case .list: L("Bulleted list")
            }
        }
        var symbol: String {
            switch self {
            case .bold: "bold"
            case .italic: "italic"
            case .strikethrough: "strikethrough"
            case .code: "chevron.left.forwardslash.chevron.right"
            case .codeBlock: "curlybraces.square"
            case .link: "link"
            case .quote: "text.quote"
            case .list: "list.bullet"
            }
        }
        /// ⌘ plus this letter (⌘⇧ when `shift`); letters only, so the shortcuts work on every keyboard layout.
        var key: Character? {
            switch self {
            case .bold: "b"; case .italic: "i"; case .strikethrough: "x"; case .code: "e"
            case .codeBlock: "c"; case .link: "k"; case .list: "l"; case .quote: nil
            }
        }
        var shift: Bool { [.strikethrough, .codeBlock, .list].contains(self) }
        var shortcut: String? { key.map { (shift ? "⇧⌘" : "⌘") + String($0).uppercased() } }

        static func matching(_ character: Character, shift: Bool) -> Style? {
            allCases.first { $0.key == Character(character.lowercased()) && $0.shift == shift }
        }
    }

    /// Applies the style in the field being edited; false when no text field has the focus.
    @discardableResult
    static func apply(_ style: Style) -> Bool {
        guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.isEditable else { return false }
        apply(style, in: editor)
        return true
    }

    static func apply(_ style: Style, in editor: NSTextView) {
        let text = editor.string as NSString
        let range = editor.selectedRange()
        let selected = text.substring(with: range)
        switch style {
        case .bold: wrap(editor, range, selected, "**", "**")
        case .italic: wrap(editor, range, selected, "_", "_")
        case .strikethrough: wrap(editor, range, selected, "~~", "~~")
        case .code: wrap(editor, range, selected, "`", "`")
        case .codeBlock:
            let before = range.location > 0 && text.character(at: range.location - 1) != 10 ? "\n" : ""
            wrap(editor, range, selected, before + "```\n", "\n```")
        case .link:
            let replacement = "[\(selected.isEmpty ? L("text") : selected)](https://)"
            replace(editor, range, replacement)
            // The address is selected, ready to be typed or pasted.
            editor.setSelectedRange(NSRange(location: range.location + (replacement as NSString).length - 9, length: 8))
        case .quote: prefixLines(editor, text, range, "> ")
        case .list: prefixLines(editor, text, range, "- ")
        }
    }

    private static func replace(_ editor: NSTextView, _ range: NSRange, _ string: String) {
        // Through the text system: undo works and the field's binding is told about the change.
        editor.insertText(string, replacementRange: range)
    }

    private static func wrap(_ editor: NSTextView, _ range: NSRange, _ selected: String, _ open: String, _ close: String) {
        if selected.hasPrefix(open), selected.hasSuffix(close), selected.count >= open.count + close.count {
            let inner = String(selected.dropFirst(open.count).dropLast(close.count))
            replace(editor, range, inner)
            editor.setSelectedRange(NSRange(location: range.location, length: (inner as NSString).length))
            return
        }
        replace(editor, range, open + selected + close)
        let start = range.location + (open as NSString).length
        editor.setSelectedRange(NSRange(location: start, length: (selected as NSString).length))
    }

    /// Prefixes every line touched by the selection (or the cursor's line); removes the prefix when all have it.
    private static func prefixLines(_ editor: NSTextView, _ text: NSString, _ range: NSRange, _ prefix: String) {
        let lines = text.lineRange(for: range)
        var block = text.substring(with: lines)
        let newline = block.hasSuffix("\n")
        if newline { block.removeLast() }
        let parts = block.components(separatedBy: "\n")
        let all = parts.allSatisfy { $0.hasPrefix(prefix) }
        let result = parts.map { all ? String($0.dropFirst(prefix.count)) : prefix + $0 }.joined(separator: "\n") + (newline ? "\n" : "")
        replace(editor, lines, result)
        editor.setSelectedRange(NSRange(location: lines.location + (result as NSString).length - (newline ? 1 : 0), length: 0))
    }
}

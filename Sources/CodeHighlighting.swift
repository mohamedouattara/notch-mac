import Foundation
import SwiftUI

/// A bounded lexer for the language written in a Markdown fence. Text and copy values stay unchanged.
enum CodeHighlighting {
    static let maximumBytes = 24_000

    private enum Language: CaseIterable {
        case swift, python, javascript, sql, shell, json, yaml, html, css

        init?(fence: String) {
            switch fence.lowercased().split(whereSeparator: \.isWhitespace).first {
            case "swift": self = .swift
            case "py", "python", "python3": self = .python
            case "js", "jsx", "javascript", "ts", "tsx", "typescript": self = .javascript
            case "sql", "sqlite", "postgresql", "postgres", "mysql", "snowflake": self = .sql
            case "sh", "shell", "bash", "zsh", "fish": self = .shell
            case "json", "jsonc": self = .json
            case "yaml", "yml": self = .yaml
            case "html", "xml": self = .html
            case "css", "scss": self = .css
            default: return nil
            }
        }

        var comments: String {
            switch self {
            case .swift, .javascript, .json: #"/\*[\s\S]*?\*/|//[^\r\n]*"#
            case .css: #"/\*[\s\S]*?\*/"#
            case .python, .shell, .yaml: #"(?<![\w$])#[^\r\n]*"#
            case .sql: #"/\*[\s\S]*?\*/|--[^\r\n]*"#
            case .html: #"<!--[\s\S]*?-->"#
            }
        }

        var strings: String {
            let quoted = #""(?:\\.|[^"\\\r\n])*+"|'(?:\\.|[^'\\\r\n])*+'"#
            return switch self {
            case .swift, .python: #""""[\s\S]*?"""|'''[\s\S]*?'''|"# + quoted
            case .javascript: #"`(?:\\.|[^`\\])*+`|"# + quoted
            case .sql: #"'(?:''|[^'])*+'|"(?:""|[^"])*+""#
            default: quoted
            }
        }

        var keywords: String {
            switch self {
            case .swift: "let var func return guard if else switch case default for in while break continue do catch try throws async await import struct class enum protocol extension actor init deinit public private static self some any"
            case .python: "def class return import from as for while if elif else try except finally with yield lambda async await pass break continue raise global nonlocal del in not is and or match case assert"
            case .javascript: "const let var function return import export from new class extends async await if else switch case default for of in while break continue try catch throw interface type public private readonly as satisfies typeof"
            case .sql: "select from where join inner left right full outer cross on as with group by having order asc desc limit offset distinct over partition rows range between unbounded preceding following current row case when then else end union all intersect except insert delete update into values set create alter drop table view and or not is in exists like sum count avg max min coalesce rank dense_rank row_number commit rollback begin"
            case .shell: "if then elif else fi for while until do done case esac in function export local readonly return exit set unset source trap echo printf"
            case .json, .yaml, .html, .css: ""
            }
        }

        var identifiers: String {
            switch self {
            case .html: #"</?[A-Za-z][\w:-]*|\b[A-Za-z][\w:-]*(?=\s*=)"#
            case .css: #"\b[a-zA-Z-]+(?=\s*:)|#[a-fA-F\d]{3,8}\b"#
            case .yaml: #"\b[\w-]+(?=\s*:)"#
            case .shell: #"\$\{[^}\r\n]+\}|\$[A-Za-z_]\w*"#
            default: #"\b(?i:true|false|null|nil|none|undefined)\b"#
            }
        }

        var regex: NSRegularExpression? {
            let words = keywords.replacingOccurrences(of: " ", with: "|")
            let keyword: String
            if words.isEmpty { keyword = "(?!)" }
            else if self == .sql { keyword = "\\b(?i:\(words))\\b" }
            else { keyword = "\\b(?:\(words))\\b" }
            let number = #"(?<![\w.])(?:0[xX][\da-fA-F]+|\d[\d_]*(?:\.\d[\d_]*)?(?:[eE][+-]?\d+)?)(?![\w.])"#
            let groups = [comments, strings, keyword, number, identifiers]
            return try? NSRegularExpression(pattern: groups.map { "(\($0))" }.joined(separator: "|"))
        }
    }

    private static let lexers = Dictionary(uniqueKeysWithValues: Language.allCases.compactMap { language in
        language.regex.map { (language, $0) }
    })

    private static func tone(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, light: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(nsColor: .adaptive(light: NSColor(srgbRed: light.0, green: light.1, blue: light.2, alpha: 1),
                                 dark: NSColor(srgbRed: r, green: g, blue: b, alpha: 1)))
    }

    private static let colors: [Color] = [
        // Pastels on the dark island, deeper tones on the light one (same hues).
        tone(0.64, 0.70, 0.78, light: (0.42, 0.46, 0.52)), // comments
        tone(0.56, 0.88, 0.70, light: (0.07, 0.50, 0.25)), // strings
        tone(0.86, 0.68, 0.99, light: (0.55, 0.20, 0.75)), // keywords
        tone(1.00, 0.78, 0.52, light: (0.70, 0.38, 0.00)), // numbers
        tone(0.56, 0.80, 0.99, light: (0.05, 0.38, 0.70)), // constants and identifiers
    ]

    /// Language of a code block without a fence label, from its first lines: commands, JSON, SQL, Swift, Python…
    static func guess(_ code: String) -> String {
        let t = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = t.prefix(400).lowercased()
        if t.hasPrefix("{") || t.hasPrefix("[") { return "json" }
        if t.hasPrefix("<") { return "html" }
        if first.range(of: #"^\s*(select|with|insert|update|delete|create|alter)\b"#, options: .regularExpression) != nil { return "sql" }
        if first.contains("func ") || first.contains("import swiftui") || first.contains("let ") && first.contains(": ") { return "swift" }
        if first.range(of: #"^\s*(def |import |from \w+ import|class \w+:|print\()"#, options: .regularExpression) != nil { return "python" }
        if first.contains("function ") || first.contains("const ") || first.contains("=> ") { return "javascript" }
        if first.range(of: #"^\s*[\w.-]+:\s"#, options: .regularExpression) != nil && !first.contains(";") { return "yaml" }
        return "bash"   // commands and anything else: shell coloring (strings, comments, flags, numbers)
    }

    static func render(_ text: String, language: String) -> AttributedString {
        guard text.utf8.count <= maximumBytes, let language = Language(fence: language), let lexer = lexers[language] else {
            return AttributedString(text)
        }
        var result = AttributedString()
        var next = text.startIndex
        lexer.enumerateMatches(in: text, range: NSRange(text.startIndex..., in: text)) { match, _, _ in
            guard let match, let range = Range(match.range, in: text),
                  let token = colors.indices.first(where: { match.range(at: $0 + 1).location != NSNotFound }) else { return }
            result += AttributedString(String(text[next..<range.lowerBound]))
            var part = AttributedString(String(text[range]))
            part.foregroundColor = colors[token]
            result += part
            next = range.upperBound
        }
        result += AttributedString(String(text[next...]))
        return result
    }
}

import Foundation

public struct HighlightToken: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case plain
        case keyword
        case type
        case string
        case comment
        case number
        case punctuation
        case attribute
    }

    public var text: String
    public var kind: Kind

    public init(text: String, kind: Kind) {
        self.text = text
        self.kind = kind
    }
}

public enum SyntaxHighlighter {
    public struct State: Equatable, Sendable {
        public var blockComment: Bool
        public init(blockComment: Bool = false) {
            self.blockComment = blockComment
        }
    }

    public struct Result: Equatable, Sendable {
        public var tokens: [HighlightToken]
        public var state: State
        public var text: String { tokens.map(\.text).joined() }
    }

    public static func language(forFile path: String) -> String {
        let ext = path.split(separator: ".").last.map { String($0).lowercased() } ?? ""
        let name = path.split(separator: "/").last.map { String($0).lowercased() } ?? ext
        if name == "dockerfile" || name.hasPrefix("dockerfile.") { return "docker" }
        if name == "makefile" { return "shell" }
        switch ext {
        case "swift": return "swift"
        case "m", "mm", "h": return "objc"
        case "js", "mjs", "cjs", "jsx": return "javascript"
        case "ts", "tsx": return "typescript"
        case "py": return "python"
        case "go": return "go"
        case "rs": return "rust"
        case "java": return "java"
        case "kt", "kts": return "kotlin"
        case "c", "cc", "cpp", "cxx", "hpp", "hh": return "cpp"
        case "rb": return "ruby"
        case "php": return "php"
        case "sh", "bash", "zsh": return "shell"
        case "json": return "json"
        case "yml", "yaml": return "yaml"
        case "md", "markdown": return "markdown"
        case "html", "htm": return "html"
        case "css", "scss": return "css"
        case "sql": return "sql"
        case "toml": return "toml"
        case "xml", "plist": return "xml"
        default: return "plain"
        }
    }

    public static func highlight(line: String, language: String, state: State) -> Result {
        if language == "markdown" {
            return Result(tokens: markdown(line), state: State())
        }
        let style = Style.for(language)
        var tokens: [HighlightToken] = []
        var index = line.startIndex
        var block = state.blockComment

        func emit(_ text: String, _ kind: HighlightToken.Kind) {
            guard !text.isEmpty else { return }
            if let last = tokens.last, last.kind == kind {
                tokens[tokens.count - 1].text += text
            } else {
                tokens.append(HighlightToken(text: text, kind: kind))
            }
        }

        if block {
            if let range = line.range(of: "*/") {
                emit(String(line[..<range.upperBound]), .comment)
                index = range.upperBound
                block = false
            } else {
                emit(line, .comment)
                return Result(tokens: tokens, state: State(blockComment: true))
            }
        }

        while index < line.endIndex {
            let start = index
            let rest = line[index...]
            if style.lineSlash, rest.hasPrefix("//") {
                emit(String(rest), .comment)
                break
            }
            if style.lineHash, rest.hasPrefix("#") {
                emit(String(rest), .comment)
                break
            }
            if style.lineSQL, rest.hasPrefix("--") {
                emit(String(rest), .comment)
                break
            }
            if style.blockC, rest.hasPrefix("/*") {
                if let range = line.range(of: "*/", range: line.index(index, offsetBy: 2)..<line.endIndex) {
                    emit(String(line[index..<range.upperBound]), .comment)
                    index = range.upperBound
                } else {
                    emit(String(rest), .comment)
                    block = true
                    break
                }
                continue
            }
            if style.htmlComment, rest.hasPrefix("<!--") {
                if let range = line.range(of: "-->", range: line.index(index, offsetBy: 4)..<line.endIndex) {
                    emit(String(line[index..<range.upperBound]), .comment)
                    index = range.upperBound
                } else {
                    emit(String(rest), .comment)
                    break
                }
                continue
            }

            let character = line[index]
            if character == "\"" || (character == "'" && style.singleQuote) || (character == "`" && style.backtick) {
                let (next, text) = scanString(line: line, from: index, quote: character, triple: style.triple && character == "\"")
                emit(text, .string)
                index = next
                if index == start { index = line.index(after: index) }
                continue
            }
            if character == "#", style.hashAttribute {
                var next = line.index(after: index)
                while next < line.endIndex, isIdent(line[next]) {
                    next = line.index(after: next)
                }
                emit(String(line[index..<next]), .attribute)
                index = next
                continue
            }
            if character.isNumber {
                let next = scanNumber(line: line, from: index)
                emit(String(line[index..<next]), .number)
                index = next
                continue
            }
            if isIdentStart(character) {
                var next = line.index(after: index)
                while next < line.endIndex, isIdent(line[next]) {
                    next = line.index(after: next)
                }
                let word = String(line[index..<next])
                let kind: HighlightToken.Kind
                if style.keywords.contains(word) {
                    kind = .keyword
                } else if style.capTypes, let first = word.first, first.isUppercase {
                    kind = .type
                } else {
                    kind = .plain
                }
                emit(word, kind)
                index = next
                continue
            }
            if character.isASCII == false {
                var next = line.index(after: index)
                while next < line.endIndex, line[next].isASCII == false {
                    next = line.index(after: next)
                }
                emit(String(line[index..<next]), .plain)
                index = next
                continue
            }
            emit(String(character), .punctuation)
            index = line.index(after: index)
        }

        return Result(tokens: tokens, state: State(blockComment: block))
    }

    private static func markdown(_ line: String) -> [HighlightToken] {
        let trimmed = line.drop { $0 == " " || $0 == "\t" }
        if trimmed.hasPrefix("#") {
            return [HighlightToken(text: line, kind: .attribute)]
        }
        var tokens: [HighlightToken] = []
        var index = line.startIndex
        while index < line.endIndex {
            if line[index] == "`" {
                var next = line.index(after: index)
                while next < line.endIndex, line[next] != "`" {
                    next = line.index(after: next)
                }
                if next < line.endIndex {
                    next = line.index(after: next)
                }
                tokens.append(HighlightToken(text: String(line[index..<next]), kind: .string))
                index = next
                continue
            }
            var next = line.index(after: index)
            while next < line.endIndex, line[next] != "`" {
                next = line.index(after: next)
            }
            tokens.append(HighlightToken(text: String(line[index..<next]), kind: .plain))
            index = next
        }
        return tokens.filter { !$0.text.isEmpty }
    }

    private static func scanString(line: String, from index: String.Index, quote: Character, triple: Bool) -> (String.Index, String) {
        let after = line.index(after: index)
        if triple, line[index...].hasPrefix("\"\"\"") {
            let body = line.index(index, offsetBy: 3)
            if let range = line.range(of: "\"\"\"", range: body..<line.endIndex) {
                return (range.upperBound, String(line[index..<range.upperBound]))
            }
            return (line.endIndex, String(line[index...]))
        }
        var cursor = after
        while cursor < line.endIndex {
            if line[cursor] == "\\" {
                cursor = line.index(after: cursor)
                if cursor < line.endIndex { cursor = line.index(after: cursor) }
                continue
            }
            if line[cursor] == quote {
                return (line.index(after: cursor), String(line[index..<line.index(after: cursor)]))
            }
            cursor = line.index(after: cursor)
        }
        return (line.endIndex, String(line[index...]))
    }

    private static func scanNumber(line: String, from index: String.Index) -> String.Index {
        var cursor = index
        if line[index...].hasPrefix("0x") || line[index...].hasPrefix("0X") {
            cursor = line.index(index, offsetBy: 2)
            while cursor < line.endIndex, line[cursor].isHexDigit {
                cursor = line.index(after: cursor)
            }
            return cursor
        }
        while cursor < line.endIndex, line[cursor].isNumber {
            cursor = line.index(after: cursor)
        }
        if cursor < line.endIndex, line[cursor] == "." {
            let dot = line.index(after: cursor)
            if dot < line.endIndex, line[dot].isNumber {
                cursor = dot
                while cursor < line.endIndex, line[cursor].isNumber {
                    cursor = line.index(after: cursor)
                }
            }
        }
        return cursor
    }

    private static func isIdentStart(_ character: Character) -> Bool {
        character.isLetter || character == "_"
    }

    private static func isIdent(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "_" || character == "$"
    }

    private struct Style {
        var lineSlash = false
        var lineHash = false
        var lineSQL = false
        var blockC = false
        var htmlComment = false
        var singleQuote = true
        var backtick = false
        var triple = false
        var hashAttribute = false
        var capTypes = false
        var keywords: Set<String> = []

        static func `for`(_ language: String) -> Style {
            var style = Style()
            switch language {
            case "swift":
                style.lineSlash = true
                style.blockC = true
                style.hashAttribute = true
                style.capTypes = true
                style.keywords = swiftKeywords
            case "javascript", "typescript":
                style.lineSlash = true
                style.blockC = true
                style.backtick = true
                style.capTypes = true
                style.keywords = jsKeywords
            case "go":
                style.lineSlash = true
                style.blockC = true
                style.capTypes = true
                style.keywords = goKeywords
            case "rust":
                style.lineSlash = true
                style.blockC = true
                style.capTypes = true
                style.keywords = rustKeywords
            case "java", "kotlin", "cpp", "objc", "php":
                style.lineSlash = true
                style.blockC = true
                style.capTypes = true
                style.keywords = cFamilyKeywords
            case "css":
                style.lineSlash = true
                style.blockC = true
                style.singleQuote = true
            case "python":
                style.lineHash = true
                style.triple = true
                style.keywords = pythonKeywords
            case "ruby":
                style.lineHash = true
                style.keywords = pythonKeywords
            case "shell", "docker", "yaml", "toml":
                style.lineHash = true
                style.singleQuote = true
            case "json":
                style.singleQuote = false
                style.keywords = ["true", "false", "null"]
            case "sql":
                style.lineSQL = true
                style.blockC = true
                style.keywords = sqlKeywords
            case "html", "xml":
                style.htmlComment = true
                style.singleQuote = true
            default:
                break
            }
            return style
        }
    }
}

private let swiftKeywords: Set<String> = [
    "let", "var", "func", "struct", "class", "enum", "protocol", "extension", "import",
    "return", "if", "else", "guard", "switch", "case", "default", "for", "while", "break",
    "continue", "in", "where", "as", "is", "try", "throw", "throws", "catch", "async",
    "await", "public", "private", "internal", "fileprivate", "open", "static", "final",
    "override", "init", "deinit", "self", "Self", "nil", "true", "false", "some", "any",
    "typealias", "associatedtype", "subscript", "weak", "unowned", "lazy", "inout",
    "mutating", "defer", "repeat", "do", "fallthrough"
]

private let jsKeywords: Set<String> = [
    "const", "let", "var", "function", "return", "if", "else", "for", "while", "switch",
    "case", "break", "continue", "new", "class", "extends", "import", "export", "from",
    "async", "await", "try", "catch", "throw", "typeof", "instanceof", "in", "of",
    "true", "false", "null", "undefined", "this", "super", "default", "interface", "type"
]

private let goKeywords: Set<String> = [
    "func", "package", "import", "var", "const", "type", "struct", "interface", "map",
    "return", "if", "else", "for", "range", "switch", "case", "break", "continue", "go",
    "defer", "select", "chan", "nil", "true", "false"
]

private let rustKeywords: Set<String> = [
    "fn", "let", "mut", "struct", "enum", "impl", "trait", "pub", "use", "mod", "return",
    "if", "else", "match", "for", "while", "loop", "break", "continue", "async", "await",
    "self", "Self", "true", "false", "where", "type", "const", "static", "ref", "move"
]

private let cFamilyKeywords: Set<String> = [
    "class", "struct", "enum", "public", "private", "protected", "static", "void", "int",
    "long", "bool", "return", "if", "else", "for", "while", "switch", "case", "break",
    "continue", "new", "this", "true", "false", "null", "import", "package", "fun", "val",
    "var", "override", "final", "const", "typedef", "namespace", "template", "typename"
]

private let pythonKeywords: Set<String> = [
    "def", "class", "return", "if", "elif", "else", "for", "while", "import", "from",
    "as", "try", "except", "finally", "with", "lambda", "pass", "break", "continue",
    "True", "False", "None", "and", "or", "not", "in", "is", "yield", "async", "await",
    "global", "nonlocal", "raise"
]

private let sqlKeywords: Set<String> = [
    "select", "from", "where", "and", "or", "insert", "into", "values", "update", "set",
    "delete", "create", "table", "drop", "join", "left", "right", "inner", "on", "group",
    "by", "order", "limit", "as", "null", "not", "primary", "key"
]

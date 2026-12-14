import Foundation

public struct MarkdownTaskItem: Equatable, Sendable {
    public var checked: Bool
    public var text: String

    public init(checked: Bool, text: String) {
        self.checked = checked
        self.text = text
    }
}

public enum MarkdownBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case codeBlock(language: String?, code: String)
    case quote(String)
    case bulletList([String])
    case orderedList([String])
    case taskList([MarkdownTaskItem])
    case divider
}

/// 轻量 Markdown 块级解析器，供原生 SwiftUI 渲染标题、列表、代码块和引用。
public enum MarkdownBlocks {
    public static func parse(_ raw: String) -> [MarkdownBlock] {
        var parser = Parser(raw: raw)
        return parser.parse()
    }

    private struct Parser {
        private let lines: [String]
        private var index = 0
        private var blocks: [MarkdownBlock] = []
        private var paragraph: [String] = []
        private var quote: [String] = []
        private var bullets: [String] = []
        private var ordered: [String] = []
        private var tasks: [MarkdownTaskItem] = []

        init(raw: String) {
            let normalized = raw
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
            lines = normalized.components(separatedBy: "\n")
        }

        mutating func parse() -> [MarkdownBlock] {
            while index < lines.count {
                let line = lines[index].trimmingCharacters(in: .whitespaces)
                if line.isEmpty {
                    flushAll()
                    index += 1
                    continue
                }

                if let fence = fenceMarker(line) {
                    flushAll()
                    index += 1
                    var codeLines: [String] = []
                    while index < lines.count {
                        let inner = lines[index]
                        if inner.trimmingCharacters(in: .whitespaces).hasPrefix(fence.marker) {
                            index += 1
                            break
                        }
                        codeLines.append(inner)
                        index += 1
                    }
                    blocks.append(.codeBlock(language: fence.language, code: codeLines.joined(separator: "\n")))
                    continue
                }

                if isDivider(line) {
                    flushAll()
                    blocks.append(.divider)
                    index += 1
                    continue
                }

                if let heading = heading(line) {
                    flushAll()
                    blocks.append(.heading(level: heading.level, text: heading.text))
                    index += 1
                    continue
                }

                if line.hasPrefix(">") {
                    flushParagraph()
                    flushBullets()
                    flushOrdered()
                    flushTasks()
                    var text = String(line.dropFirst())
                    if text.hasPrefix(" ") { text.removeFirst() }
                    quote.append(text)
                    index += 1
                    continue
                } else {
                    flushQuote()
                }

                if let task = taskItem(line) {
                    flushParagraph()
                    flushBullets()
                    flushOrdered()
                    tasks.append(task)
                    index += 1
                    continue
                } else {
                    flushTasks()
                }

                if let bullet = bulletItem(line) {
                    flushParagraph()
                    flushOrdered()
                    flushTasks()
                    bullets.append(bullet)
                    index += 1
                    continue
                } else {
                    flushBullets()
                }

                if let item = orderedItem(line) {
                    flushParagraph()
                    flushTasks()
                    ordered.append(item)
                    index += 1
                    continue
                } else {
                    flushOrdered()
                }

                paragraph.append(line)
                index += 1
            }
            flushAll()
            return blocks
        }

        private mutating func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            blocks.append(.paragraph(paragraph.joined(separator: "\n")))
            paragraph.removeAll()
        }

        private mutating func flushQuote() {
            guard !quote.isEmpty else { return }
            blocks.append(.quote(quote.joined(separator: "\n")))
            quote.removeAll()
        }

        private mutating func flushBullets() {
            guard !bullets.isEmpty else { return }
            blocks.append(.bulletList(bullets))
            bullets.removeAll()
        }

        private mutating func flushOrdered() {
            guard !ordered.isEmpty else { return }
            blocks.append(.orderedList(ordered))
            ordered.removeAll()
        }

        private mutating func flushTasks() {
            guard !tasks.isEmpty else { return }
            blocks.append(.taskList(tasks))
            tasks.removeAll()
        }

        private mutating func flushAll() {
            flushParagraph()
            flushQuote()
            flushBullets()
            flushOrdered()
            flushTasks()
        }

        private func fenceMarker(_ line: String) -> (marker: String, language: String?)? {
            for marker in ["```", "~~~"] where line.hasPrefix(marker) {
                let language = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                return (marker, language.isEmpty ? nil : language)
            }
            return nil
        }

        private func isDivider(_ line: String) -> Bool {
            guard line.count >= 3, let first = line.first, "-*_".contains(first) else { return false }
            return line.allSatisfy { $0 == first }
        }

        private func heading(_ line: String) -> (level: Int, text: String)? {
            var level = 0
            var i = line.startIndex
            while i < line.endIndex, line[i] == "#", level < 6 {
                level += 1
                i = line.index(after: i)
            }
            guard level > 0, i < line.endIndex, line[i] == " " else { return nil }
            let text = String(line[i...]).trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { return nil }
            return (level, text)
        }

        private func taskItem(_ line: String) -> MarkdownTaskItem? {
            let prefixes = ["- [ ] ", "* [ ] ", "+ [ ] "]
            for prefix in prefixes where line.hasPrefix(prefix) {
                return MarkdownTaskItem(checked: false, text: String(line.dropFirst(prefix.count)))
            }
            let donePrefixes = ["- [x] ", "- [X] ", "* [x] ", "* [X] ", "+ [x] ", "+ [X] "]
            for prefix in donePrefixes where line.hasPrefix(prefix) {
                return MarkdownTaskItem(checked: true, text: String(line.dropFirst(prefix.count)))
            }
            return nil
        }

        private func bulletItem(_ line: String) -> String? {
            for prefix in ["- ", "* ", "+ "] where line.hasPrefix(prefix) {
                return String(line.dropFirst(prefix.count))
            }
            return nil
        }

        private func orderedItem(_ line: String) -> String? {
            var i = line.startIndex
            while i < line.endIndex, line[i].isNumber {
                i = line.index(after: i)
            }
            guard i > line.startIndex else { return nil }
            let rest = line[i...]
            if rest.hasPrefix(". ") || rest.hasPrefix(") ") {
                return String(rest.dropFirst(2))
            }
            return nil
        }
    }
}

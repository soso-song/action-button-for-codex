import Foundation

/// Splits an answer into what SwiftUI's own Markdown can show and what it cannot: code, trees and tables.
enum AnswerBlock: Equatable {
    case prose(String)
    case literal(String)
    case table(headers: [String], rows: [[String]])

    static func parse(_ answer: String) -> [Self] {
        let lines = answer.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        var blocks: [Self] = []
        var prose: [String] = []
        func flush() {
            let text = prose.joined(separator: "\n").trimmingCharacters(in: .newlines)
            if !text.isEmpty { blocks.append(.prose(text)) }
            prose.removeAll(keepingCapacity: true)
        }

        var i = 0
        while i < lines.count {
            let line = lines[i]
            if let marker = fence(line) {
                flush()
                let start = i + 1
                i = start
                while i < lines.count {
                    let end = lines[i].trimmingCharacters(in: .whitespaces)
                    if end.hasPrefix(marker), end.dropFirst(marker.count).allSatisfy({ $0 == marker.first }) { break }
                    i += 1
                }
                let code = lines[start..<i].joined(separator: "\n")
                if !code.isEmpty { blocks.append(.literal(code)) }
                if i < lines.count { i += 1 }
            } else if isBranch(line) {
                // A tree without a code fence around it.
                let root = prose.last?.isEmpty == false ? [prose.removeLast()] : []
                flush()
                let start = i
                while i < lines.count && isBranch(lines[i]) { i += 1 }
                blocks.append(.literal((root + lines[start..<i]).joined(separator: "\n")))
            } else if i + 2 < lines.count, line.contains("|"), lines[i + 1].contains("-"),
                      let headers = cells(line), let rule = cells(lines[i + 1]),
                      headers.count == rule.count, rule.allSatisfy(isSeparator),
                      let first = cells(lines[i + 2]), first.count == headers.count {
                flush()
                var rows = [first]
                i += 3
                while i < lines.count, fence(lines[i]) == nil, let row = cells(lines[i]), row.count == headers.count {
                    rows.append(row)
                    i += 1
                }
                blocks.append(.table(headers: headers.map(cellText), rows: rows.map { $0.map(cellText) }))
            } else {
                prose.append(line)
                i += 1
            }
        }
        flush()
        return blocks.isEmpty ? [.literal(answer)] : blocks
    }

    private static func fence(_ line: String) -> String? {
        let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
        guard let char = trimmed.first, char == "`" || char == "~" else { return nil }
        let marks = trimmed.prefix(while: { $0 == char })
        guard marks.count >= 3, char != "`" || !trimmed.dropFirst(marks.count).contains("`") else { return nil }
        return String(marks)
    }

    private static func isBranch(_ line: String) -> Bool {
        let branch = line.drop(while: { $0.isWhitespace || $0 == "│" })
        return branch.hasPrefix("├─") || branch.hasPrefix("└─")
    }

    private static func isSeparator(_ cell: String) -> Bool {
        var dashes = cell[...]
        if dashes.first == ":" { dashes.removeFirst() }
        if dashes.last == ":" { dashes.removeLast() }
        return !dashes.isEmpty && dashes.allSatisfy { $0 == "-" }
    }

    private static func cellText(_ cell: String) -> String {
        if cell.isEmpty { return "—" }
        guard cell.contains("<") else { return cell }
        return cell.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
    }

    // Outer pipes are optional. An escaped pipe or an empty cell must not move a value to another column.
    private static func cells(_ line: String) -> [String]? {
        guard line.contains("|") else { return nil }
        let text = line.trimmingCharacters(in: .whitespaces)
        var result: [String] = []
        var cell = ""
        var escaped = false
        for char in text {
            if char == "|" && !escaped {
                result.append(cell.trimmingCharacters(in: .whitespaces))
                cell = ""
            } else {
                if char == "|" && escaped { cell.removeLast() }
                cell.append(char)
            }
            escaped = char == "\\" && !escaped
        }
        if !cell.isEmpty { result.append(cell.trimmingCharacters(in: .whitespaces)) }
        if text.first == "|" { result.removeFirst() }
        return result.count > 1 ? result : nil
    }
}

import SwiftUI

/// The answer as it appears on top of whatever is on screen. Shortcuts draws the glass around it and the Done button.
/// It looks the same whether the iPhone is in light or dark mode.
struct AnswerCard: View {
    let answer: Answer
    private let inset: CGFloat = 12

    var body: some View {
        TopOnly(tallest: 2500) {
            AnswerBody(answer.text)
            Text("The rest is in the chat on your Mac.").font(.footnote.bold()).foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, inset).background(.black)
        }
        .clipped().padding(.horizontal, 16).padding(.vertical, inset)
        .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(6)
    }
}

/// A very long answer is cut, and a note below it says so. iOS shows nothing at all in a card taller than 8192 pixels.
/// ViewThatFits can't do this here: around the one in a table, it leaves the whole card empty.
private struct TopOnly: Layout {
    let tallest: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = ProposedViewSize(width: proposal.width, height: nil)
        let answer = subviews[0].sizeThatFits(ideal)
        return answer.height <= tallest ? answer
            : CGSize(width: answer.width, height: tallest + subviews[1].sizeThatFits(ideal).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ideal = ProposedViewSize(width: bounds.width, height: nil)
        subviews[0].place(at: bounds.origin, proposal: ideal)
        // Right below the answer. If nothing was cut, that is outside the card and clipped away.
        subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.minY + min(bounds.height, tallest)), proposal: ideal)
    }
}

/// The same answer inside the app, for questions that were asked there.
struct AnswerPage: View {
    let answer: Answer
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                AnswerBody(answer.text, inApp: true).textSelection(.enabled).padding(20)
            }
            .navigationTitle("Answer").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { ShareLink(item: answer.text) }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .tint(.brand)
    }
}

/// Text, code, trees and tables. Links work only inside the app, not on top of other apps.
struct AnswerBody: View {
    private let blocks: [AnswerBlock]
    private let inApp: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme

    init(_ text: String, inApp: Bool = false) {
        blocks = AnswerBlock.parse(text)
        self.inApp = inApp
    }

    // Shortcuts enlarges the system text styles, so its card uses fixed sizes unless larger text is turned on.
    private var bodyFont: Font { inApp || typeSize.isAccessibilitySize ? .subheadline : .system(size: 15) }
    private var smallFont: Font { inApp || typeSize.isAccessibilitySize ? .footnote : .system(size: 13) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(blocks.indices, id: \.self) { index in
                switch blocks[index] {
                case .prose(let source):
                    inline(source).lineSpacing(2)
                case .literal(let code):
                    Text(verbatim: code).font(smallFont.monospaced()).lineSpacing(3)
                case let .table(headers, rows):
                    table(headers, rows)
                }
            }
        }
        .font(bodyFont)
        .foregroundStyle(Color.primary)
        .environment(\.colorScheme, inApp ? scheme : .dark)
        .multilineTextAlignment(.leading)
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func inline(_ source: String) -> Text {
        var parsed = Self.formatted(source)
        if !inApp { parsed.link = nil }
        return Text(parsed)
    }

    /// Bold, italics, inline code and links. Text that is not valid Markdown is shown as it is.
    static func formatted(_ text: String) -> AttributedString {
        let parsed = (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
        return parsed.characters.allSatisfy(\.isWhitespace) ? AttributedString(text) : parsed
    }

    private func field(_ key: String, _ value: String) -> Text {
        let name = inline(key).font(smallFont).foregroundColor(.primary.opacity(0.82))
        return Text("\(name)  \(inline(value))")
    }

    private func table(_ headers: [String], _ rows: [[String]]) -> some View {
        ViewThatFits(in: .horizontal) {
            grid(headers, rows, columns: headers.count)
            if headers.count > 2 {
                grid(headers, rows, columns: headers.count - 1)
            }
            // Not even the short columns fit side by side, so each value gets its own line.
            VStack(alignment: .leading, spacing: 9) {
                ForEach(rows.indices, id: \.self) { row in
                    if row > 0 { Divider() }
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(headers.indices, id: \.self) { col in
                            field(headers[col], rows[row][col])
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    }

    /// With fewer columns than headers, the last one wraps below its row instead.
    private func grid(_ headers: [String], _ rows: [[String]], columns: Int) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                ForEach(0..<columns, id: \.self) { col in
                    inline(headers[col]).fontWeight(.semibold)
                }
            }
            ForEach(rows.indices, id: \.self) { row in
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    ForEach(0..<columns, id: \.self) { col in
                        inline(rows[row][col])
                    }
                }
                if columns < headers.count {
                    // An ideal width of zero keeps this text out of ViewThatFits' decision.
                    field(headers[columns], rows[row][columns])
                        .font(bodyFont).lineSpacing(2)
                        .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .font(smallFont)
    }
}

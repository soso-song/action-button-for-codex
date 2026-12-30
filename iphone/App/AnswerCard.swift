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

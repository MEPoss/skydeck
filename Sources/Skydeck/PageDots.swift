import SwiftUI

/// The page dots of the grid and of the small folder. Under the pointer they sit on a glass capsule.
struct PageDots: View {
    static let height: CGFloat = 24
    let pages: Int
    @Binding var page: Int
    @State var hover = false
    @Environment(\.ink) private var ink

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<pages, id: \.self) { i in
                Circle()
                    .fill(ink.opacity(i == page ? 0.95 : 0.35))
                    .frame(width: 8, height: 8)
                    .frame(width: 20, height: Self.height)   // no dead gaps between the dots
                    .contentShape(Rectangle())
                    .onTapGesture { page = i }
            }
        }
        .padding(.horizontal, 6)
        .contentShape(Capsule())
        .onTapGesture {}   // a click on the rim must not reach the background, which closes
        .glassEffect(hover ? .regular.interactive() : .identity, in: Capsule())
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.2), value: hover)
        .opacity(pages > 1 ? 1 : 0)
    }
}

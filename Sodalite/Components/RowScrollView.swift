import SwiftUI

extension EnvironmentValues {
    @Entry var rowTrailingFocusRoom: CGFloat = 0
}

/// The horizontal scroller under a browse row, and the one place a row's leading margin is split
/// between the scroll view's own frame and the content inside it.
///
/// A `ScrollView` clips to its own bounds. A row that pays its whole margin as padding INSIDE the
/// scroll view therefore clips at the content area's leading edge, and beside the sidebar that edge
/// is the rail: the first card keeps its margin while it rests, and the moment the row scrolls the
/// cards run into the rail with no gap left at all (reported on Home, Live TV and Catalog alike).
/// Paying part of the margin on the scroll view moves the clip line clear of the rail; what stays
/// inside is what the first card needs to grow into when it takes focus.
///
/// Split only beside the sidebar. Without it the clip line is the screen's own safe-area edge, with
/// nothing standing next to it, which is where a tvOS row is supposed to end.
struct RowScrollView<Content: View>: View {
    /// The row's whole leading margin, the same number its heading is padded by.
    let leading: CGFloat
    let trailing: CGFloat
    var vertical: CGFloat = 0
    /// Split overrides for the vertical padding (Run 58, P2): a caller
    /// that needs the two ends to differ — Home's landscape rows, whose
    /// heading-to-card gap the top padding sets — passes one or both;
    /// nil keeps `vertical` for that end, so every existing caller
    /// renders exactly as before.
    var verticalTop: CGFloat? = nil
    var verticalBottom: CGFloat? = nil
    @ViewBuilder let content: () -> Content

    @Environment(\.shellPaysLeadingInset) private var shellPaysLeading
    @Environment(\.rowTrailingFocusRoom) private var trailingFocusRoom

    /// One clip line for every row whatever margin the row itself carries, so cards on two stacked
    /// rows leave the screen at the same place. Never far enough in to eat the overhang.
    private var clip: CGFloat {
        guard shellPaysLeading else { return 0 }
        return max(0, min(SidebarMetrics.rowClipLeading, leading - SidebarMetrics.rowFocusOverhang))
    }

    var body: some View {
        let room = max(0, min(trailing, trailingFocusRoom))
        let row = ScrollView(.horizontal, showsIndicators: false) {
            content()
                .padding(.leading, leading - clip)
                .padding(.trailing, trailing - room)
                .padding(.top, verticalTop ?? vertical)
                .padding(.bottom, verticalBottom ?? vertical)
        }

        if room > 0 {
            // Let focus reveal the card inside the trailing edge, but let its
            // lift draw out to the original clip. Splitting the existing inset
            // keeps the last card and the total scroll distance unchanged.
            row.scrollClipDisabled()
                .padding(.trailing, room)
                .clipShape(RowShadowClip())
                .padding(.leading, clip)
        } else {
            row.padding(.leading, clip)
        }
    }
}

/// The inner horizontal scroll view can cut off the shadow before the Home
/// band's clip ever sees it. Extend only the top, inside the heading area.
/// A large landscape card uses 8.4 pt of its 12 pt inset on focus. Another
/// 48 pt leaves about 52 pt for the blur above the lifted artwork.
private struct RowShadowClip: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        let headroom: CGFloat = 48
        return Path(CGRect(
            x: rect.minX,
            y: rect.minY - headroom,
            width: rect.width,
            height: rect.height + headroom
        ))
    }
}

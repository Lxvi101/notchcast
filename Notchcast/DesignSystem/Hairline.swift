import SwiftUI

/// One device pixel of `separator`: the rule between a palette's bars and its content.
struct Hairline: View {
    enum Axis {
        case horizontal
        case vertical
    }

    var axis = Axis.horizontal
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let width = 1 / displayScale
        Rectangle()
            .fill(Theme.Colors.separator)
            .frame(
                width: axis == .vertical ? width : nil, height: axis == .horizontal ? width : nil)
            .accessibilityHidden(true)
    }
}

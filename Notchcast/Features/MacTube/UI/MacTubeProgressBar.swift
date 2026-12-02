import SwiftUI

/// A flat track and fill, so a row stays one layer like every other palette row.
struct MacTubeProgressBar: View {
    @Environment(\.metrics) private var metrics
    let fraction: Double

    var body: some View {
        Capsule()
            .fill(Theme.Colors.controlSurface)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(Theme.Colors.progress)
                        .frame(width: proxy.size.width * min(max(fraction, 0), 1))
                }
            }
            .frame(height: metrics.scaled(4))
            .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
    }
}

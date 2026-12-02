import SwiftUI

/// Work the screen is waiting on, centred where its results will appear.
struct MacTubeWaitingView: View {
    let text: String

    var body: some View {
        VStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text(text)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

import SwiftUI

/// A one-line answer a dialog asks for, read back by the caller once the dialog closes.
@MainActor
@Observable
final class DialogTextState {
    var text: String
    let placeholder: String

    init(text: String, placeholder: String) {
        self.text = text
        self.placeholder = placeholder
    }
}

struct DialogTextPrompt: View {
    @Bindable var state: DialogTextState
    let onSubmit: () -> Void

    var body: some View {
        TextField("", text: $state.text, prompt: Text(state.placeholder))
            .dialogTextField()
            .onSubmit(onSubmit)
            .accessibilityLabel(state.placeholder)
    }
}

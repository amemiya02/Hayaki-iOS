import SwiftUI

public extension View {
    /// For a text input that holds HTML, CSS or a script: what the learner
    /// types stays as typed, without corrections, capitals, or the curly
    /// quotes and long dashes that would break it. The keyboard stays the
    /// learner's own, since a template may hold any language.
    func codeInput() -> some View {
        autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            .background { SmartPunctuationOff() }
            #endif
    }

    /// The same for the quotes and dashes typed into the text fields of an
    /// alert, which UIKit makes and no background can lie behind. Goes on the
    /// view that presents the alert, and applies while it does.
    func codeInput(inAlert isPresented: Bool) -> some View {
        #if os(iOS)
        onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { notification in
            guard isPresented, let input = notification.object as? UITextField, input.smartQuotesType != .no else { return }
            input.smartQuotesType = .no
            input.smartDashesType = .no
            // The keyboard is already up and has read the old settings.
            input.reloadInputViews()
        }
        #else
        self
        #endif
    }
}

#if os(iOS)
/// SwiftUI has no modifier for smart quotes and dashes. This view lies behind
/// the input and turns them off in the `UITextView` that SwiftUI made for it,
/// as soon as that starts editing.
private struct SmartPunctuationOff: UIViewRepresentable {
    func makeUIView(context: Context) -> Backdrop { Backdrop() }
    func updateUIView(_ view: Backdrop, context: Context) {}

    final class Backdrop: UIView {
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            NotificationCenter.default.addObserver(
                self, selector: #selector(editingBegan), name: UITextView.textDidBeginEditingNotification, object: nil
            )
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        @objc private func editingBegan(_ notification: Notification) {
            guard let input = notification.object as? UITextView, let window, input.window === window,
                  input.convert(input.bounds, to: self).intersects(bounds), input.smartQuotesType != .no else { return }
            input.smartQuotesType = .no
            input.smartDashesType = .no
            // The keyboard is already up and has read the old settings.
            input.reloadInputViews()
        }
    }
}
#endif

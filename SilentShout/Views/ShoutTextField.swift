import SwiftUI
import UIKit

/// The Editing text field (SPEC.md section 2.2), a `UITextField` because SwiftUI's `TextField`
/// has no clear button or keyboard appearance: system body type in the label colour (it sits
/// in a glass capsule, DESIGN.md "Editing chrome"), clear button while editing, sentence
/// capitalisation, autocorrection, dark keyboard, Done key.
///
/// `wantsFocus` keeps it first responder (the keyboard is up for as long as Editing shows):
/// it becomes first responder as soon as it is in a window, including when the screen comes
/// back from the shout. The Done key calls `onDone` and nothing else; ending editing has no
/// side effects here (the original's `flipScreen` flag existed to stop end-of-editing from
/// starting a shout; the rewrite triggers the shout and saves explicitly instead).
struct ShoutTextField: UIViewRepresentable {
    @Binding var text: String
    var wantsFocus: Bool
    var accessibilityLabel: String
    var accessibilityIdentifier: String
    var onDone: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> FocusingTextField {
        let field = FocusingTextField()
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.textColor = .label
        // The caret and selection in white rather than the system blue (DESIGN.md: no accent
        // other than the help red; everything else is white and system materials).
        field.tintColor = .white
        field.backgroundColor = .clear
        field.borderStyle = .none
        field.contentVerticalAlignment = .center
        field.clearButtonMode = .whileEditing
        field.autocapitalizationType = .sentences
        field.autocorrectionType = .yes
        field.keyboardAppearance = .dark
        field.returnKeyType = .done
        field.text = text
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.editingChanged(_:)), for: .editingChanged)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.accessibilityLabel = accessibilityLabel
        field.accessibilityIdentifier = accessibilityIdentifier
        return field
    }

    func updateUIView(_ field: FocusingTextField, context: Context) {
        context.coordinator.parent = self
        // Never overwrite text that is mid-composition (marked text from a multi-stage keyboard).
        if field.text != text, field.markedTextRange == nil {
            field.text = text
        }
        field.wantsFocus = wantsFocus
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: FocusingTextField, context: Context) -> CGSize? {
        // Its own height (from the body font), whatever height is offered.
        CGSize(width: proposal.width ?? 0, height: uiView.intrinsicContentSize.height)
    }

    @MainActor
    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: ShoutTextField

        init(parent: ShoutTextField) {
            self.parent = parent
        }

        /// Every edit re-renders the preview (the original's Editing Changed action).
        @objc func editingChanged(_ field: UITextField) {
            parent.text = field.text ?? ""
        }

        func textFieldShouldClear(_ textField: UITextField) -> Bool {
            parent.text = ""
            return true
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            parent.onDone()
            return false
        }
    }
}

/// A text field that holds on to first responder while `wantsFocus` is set.
final class FocusingTextField: UITextField {
    var wantsFocus = false {
        didSet { if wantsFocus != oldValue { applyFocus() } }
    }

    /// Only while the stage wants the keyboard: UIKit restores and moves first responder on its
    /// own around presentations (the Messages composer), and the keyboard must stay down
    /// whenever the shout or the composer is up.
    override var canBecomeFirstResponder: Bool {
        wantsFocus && super.canBecomeFirstResponder
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        applyFocus()
    }

    private func applyFocus() {
        if wantsFocus {
            guard window != nil, !isFirstResponder else { return }
            // After the current layout pass, so a push or a dismissal has put the field on screen.
            Task { @MainActor [weak self] in
                guard let self, self.wantsFocus, self.window != nil, !self.isFirstResponder else { return }
                self.becomeFirstResponder()
            }
        } else if isFirstResponder {
            resignFirstResponder()
        }
    }
}

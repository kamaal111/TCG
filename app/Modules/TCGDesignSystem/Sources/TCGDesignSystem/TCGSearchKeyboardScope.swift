import SwiftUI

#if os(iOS)
    import UIKit
#endif

/// Dismisses search focus when tapping outside the search field on iOS.
struct TCGSearchKeyboardScope<Content: View>: View {
    private let focus: FocusState<Bool>.Binding
    private let content: Content

    init(focus: FocusState<Bool>.Binding, @ViewBuilder content: () -> Content) {
        self.focus = focus
        self.content = content()
    }

    var body: some View {
        content
            #if os(iOS)
                .background {
                    if focus.wrappedValue {
                        SearchOutsideTapObserver { focus.wrappedValue = false }
                    }
                }
            #endif
    }
}

#if os(iOS)
    private struct SearchOutsideTapObserver: UIViewRepresentable {
        let dismiss: () -> Void

        func makeUIView(context: Context) -> ObserverView {
            let view = ObserverView()
            view.isUserInteractionEnabled = false
            return view
        }

        func updateUIView(_ view: ObserverView, context: Context) {
            view.dismiss = dismiss
            view.observeWindow()
            view.attachSearchAccessory()
        }

        static func dismantleUIView(_ view: ObserverView, coordinator: Void) {
            view.stopObserving()
            view.dismiss = nil
        }

        final class ObserverView: UIView, UIGestureRecognizerDelegate {
            var dismiss: (() -> Void)?

            private weak var observedWindow: UIWindow?
            private weak var searchField: UITextField?
            private var previousAccessory: UIView?
            private lazy var searchAccessory = makeSearchAccessory()
            private lazy var tap = makeTapRecognizer()

            override func didMoveToWindow() {
                super.didMoveToWindow()
                observeWindow()
                attachSearchAccessory()
            }

            func observeWindow() {
                guard observedWindow !== window else { return }
                stopObserving()
                observedWindow = window
                window?.addGestureRecognizer(tap)
                if window != nil {
                    NotificationCenter.default.addObserver(
                        self,
                        selector: #selector(searchDidBeginEditing),
                        name: UITextField.textDidBeginEditingNotification,
                        object: nil
                    )
                }
            }

            func stopObserving() {
                observedWindow?.removeGestureRecognizer(tap)
                NotificationCenter.default.removeObserver(
                    self,
                    name: UITextField.textDidBeginEditingNotification,
                    object: nil
                )
                observedWindow = nil
                detachSearchAccessory()
            }

            func attachSearchAccessory() {
                guard searchField == nil, let window else { return }
                guard let field = focusedSearchField(in: window) else { return }
                attachSearchAccessory(to: field)
            }

            @objc private func searchDidBeginEditing(_ notification: Notification) {
                guard let field = notification.object as? UITextField,
                    field.window === observedWindow,
                    bounds.intersects(field.convert(field.bounds, to: self))
                else { return }
                attachSearchAccessory(to: field)
            }

            private func focusedSearchField(in view: UIView) -> UITextField? {
                if let field = view as? UITextField, field.isFirstResponder,
                    bounds.intersects(field.convert(field.bounds, to: self))
                {
                    return field
                }
                for subview in view.subviews {
                    if let field = focusedSearchField(in: subview) { return field }
                }
                return nil
            }

            private func attachSearchAccessory(to field: UITextField) {
                guard searchField !== field else { return }
                detachSearchAccessory()
                searchField = field
                previousAccessory = field.inputAccessoryView
                field.inputAccessoryView = searchAccessory
                field.reloadInputViews()
            }

            private func detachSearchAccessory() {
                if let searchField, searchField.inputAccessoryView === searchAccessory {
                    searchField.inputAccessoryView = previousAccessory
                    searchField.reloadInputViews()
                }
                searchField = nil
                previousAccessory = nil
            }

            private func makeSearchAccessory() -> UIToolbar {
                let toolbar = UIToolbar()
                let button = UIBarButtonItem(
                    image: UIImage(systemName: "keyboard.chevron.compact.down"),
                    style: .plain,
                    target: self,
                    action: #selector(dismissKeyboard)
                )
                button.accessibilityLabel = String(localized: "Dismiss keyboard", bundle: .module)
                toolbar.items = [.flexibleSpace(), button]
                toolbar.sizeToFit()
                return toolbar
            }

            @objc private func dismissKeyboard() {
                dismiss?()
            }

            func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
                !bounds.contains(touch.location(in: self))
            }

            func gestureRecognizer(
                _ gestureRecognizer: UIGestureRecognizer,
                shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
            ) -> Bool {
                true
            }

            private func makeTapRecognizer() -> UITapGestureRecognizer {
                let recognizer = UITapGestureRecognizer(target: self, action: #selector(didTapOutside))
                recognizer.cancelsTouchesInView = false
                recognizer.delaysTouchesBegan = false
                recognizer.delaysTouchesEnded = false
                recognizer.delegate = self
                return recognizer
            }

            @objc private func didTapOutside() {
                // Let controls handle the tap before focus changes the visible results or suggestions.
                Task { @MainActor [weak self] in self?.dismiss?() }
            }
        }
    }
#endif

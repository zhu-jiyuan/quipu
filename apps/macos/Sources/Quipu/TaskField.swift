import AppKit
import SwiftUI

/// The add field. A plain AppKit text field, because it has to tint the words the date parser read
/// while they are being typed, which SwiftUI's TextField cannot.
struct TaskField: NSViewRepresentable {
    @Binding var text: String
    var marks: [NSRange]
    var font: NSFont
    var textColor: NSColor
    var markColor: NSColor
    /// Bumped to move keyboard focus here.
    var focusRequest: Int
    var onSubmit: () -> Void
    var onCancel: () -> Void

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = context.coordinator
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
        field.font = font
        field.textColor = textColor
        if coordinator.focusRequest != focusRequest {
            coordinator.focusRequest = focusRequest
            DispatchQueue.main.async {
                guard field.window?.makeFirstResponder(field) == true else { return }
                // Taking focus selects all the text, which the next keystroke would replace.
                field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
            }
        }
        coordinator.applyMarks(to: field)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: TaskField
        var focusRequest: Int

        init(_ parent: TaskField) {
            self.parent = parent
            focusRequest = parent.focusRequest
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)): parent.onSubmit()
            case #selector(NSResponder.cancelOperation(_:)): parent.onCancel()
            default: return false
            }
            return true
        }

        /// Temporary attributes on the field editor: they tint the text without becoming part of it.
        func applyMarks(to field: NSTextField) {
            guard let editor = field.currentEditor() as? NSTextView, let layout = editor.layoutManager else { return }
            let length = (editor.string as NSString).length
            layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(location: 0, length: length))
            for range in parent.marks where NSMaxRange(range) <= length {
                layout.addTemporaryAttribute(.backgroundColor, value: parent.markColor, forCharacterRange: range)
            }
        }
    }
}

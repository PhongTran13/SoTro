import SwiftUI
import UIKit

/// Dòng nhập số trong biểu mẫu: nhãn bên trái, số bên phải.
struct NumberRow: View {
    let title: String
    @Binding var value: Int?
    var unit = ""
    var grouped = true

    init(_ title: String, value: Binding<Int?>, unit: String = "", grouped: Bool = true) {
        self.title = title
        _value = value
        self.unit = unit
        self.grouped = grouped
    }

    var body: some View {
        LabeledContent {
            HStack(spacing: 4) {
                NumberField(label: title, value: $value, grouped: grouped)
                if !unit.isEmpty {
                    Text(unit).foregroundStyle(Color.secondary).accessibilityHidden(true)
                }
            }
        } label: {
            Text(title)
        }
    }
}

/// Tiền tự chấm phần nghìn khi gõ và giữ đúng con trỏ, việc mà TextField của SwiftUI không làm được.
private struct NumberField: UIViewRepresentable {
    let label: String
    @Binding var value: Int?
    let grouped: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.delegate = context.coordinator
        field.keyboardType = .numberPad
        field.textAlignment = .right
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.placeholder = "0"
        field.accessibilityLabel = label
        field.setContentHuggingPriority(.required, for: .vertical)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        // Bàn phím số không có phím xong.
        let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        bar.items = [
            UIBarButtonItem(systemItem: .flexibleSpace),
            UIBarButtonItem(title: "Xong", primaryAction: UIAction { [weak field] _ in field?.resignFirstResponder() }),
        ]
        bar.sizeToFit()
        field.inputAccessoryView = bar
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        let text = value.map { grouped ? Money.group(String($0)) : String($0) } ?? ""
        if field.text != text { field.text = text }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: NumberField
        init(_ parent: NumberField) { self.parent = parent }

        func textField(_ field: UITextField, shouldChangeCharactersIn range: NSRange, replacementString text: String) -> Bool {
            guard let result = NumberInput.edit(field.text ?? "", range: range, with: text, grouped: parent.grouped) else {
                return false
            }
            field.text = result.text
            if let caret = field.position(from: field.beginningOfDocument, offset: result.caret) {
                field.selectedTextRange = field.textRange(from: caret, to: caret)
            }
            parent.value = Int(result.text.filter { $0 != "." })
            return false
        }
    }
}

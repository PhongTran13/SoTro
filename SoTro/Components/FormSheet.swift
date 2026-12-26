import SwiftUI

/// Khung chung cho biểu mẫu: Hủy bên trái, hành động chính bên phải.
struct FormSheet<Content: View>: View {
    @Environment(Router.self) private var router
    @State private var error: String?

    private let title: String
    private let action: String
    private let canSave: Bool
    private let isDirty: Bool
    private let save: @MainActor () throws -> Bool
    private let content: Content

    /// - Parameters:
    ///   - isDirty: có thay đổi chưa lưu thì không cho vuốt xuống để đóng.
    ///   - save: ném `InputError` nếu chưa hợp lệ; trả về false nếu ghi tệp thất bại.
    init(title: String, action: String = "Lưu", canSave: Bool = true, isDirty: Bool = false,
         save: @escaping @MainActor () throws -> Bool, @ViewBuilder content: () -> Content) {
        self.title = title
        self.action = action
        self.canSave = canSave
        self.isDirty = isDirty
        self.save = save
        self.content = content()
    }

    var body: some View {
        NavigationStack {
            Form { content }
                .scrollDismissesKeyboard(.interactively)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Hủy") { router.sheet = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(action, action: submit).disabled(!canSave)
                    }
                }
        }
        .interactiveDismissDisabled(isDirty)
        .alert(error ?? "", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("Đóng", role: .cancel) {}
        }
    }

    private func submit() {
        do {
            if try save() { router.sheet = nil }
        } catch let problem as InputError {
            self.error = problem.message
        } catch {
            self.error = "Không lưu được. Hãy thử lại."
        }
    }
}

extension View {
    /// Sheet nửa màn hình, nền đặc để chữ phía sau không lẫn vào biểu mẫu.
    func mediumSheet() -> some View {
        presentationDetents([.medium, .large]).presentationBackground(Color(.systemGroupedBackground))
    }
}

/// Chọn ngày, lưu dưới dạng "yyyy-MM-dd".
struct DayRow: View {
    let title: String
    @Binding var day: String

    init(_ title: String, day: Binding<String>) {
        self.title = title
        _day = day
    }

    var body: some View {
        DatePicker(title, selection: Binding(
            get: { Day.date(day) ?? Date() },
            set: { day = Day.iso($0) }
        ), displayedComponents: .date)
    }
}

/// Ngày có thể để trống.
struct OptionalDayRow: View {
    let title: String
    @Binding var day: String

    init(_ title: String, day: Binding<String>) {
        self.title = title
        _day = day
    }

    var body: some View {
        Toggle(title, isOn: Binding(
            get: { !day.isEmpty },
            set: { day = $0 ? Day.today : "" }
        ))
        if !day.isEmpty { DayRow("Chọn ngày", day: $day) }
    }
}

/// Dòng nhập chữ có nhãn luôn hiển thị.
struct TextRow: View {
    let title: String
    @Binding var text: String
    var prompt = "Chưa nhập"

    init(_ title: String, text: Binding<String>, prompt: String = "Chưa nhập") {
        self.title = title
        _text = text
        self.prompt = prompt
    }

    var body: some View {
        LabeledContent(title) {
            TextField(title, text: Binding(get: { text }, set: { text = String($0.prefix(80)) }), prompt: Text(prompt))
                .multilineTextAlignment(.trailing)
        }
    }
}

struct MeterDayPicker: View {
    let title: String
    @Binding var day: Int
    var inherits = false

    var body: some View {
        Picker(title, selection: $day) {
            if inherits { Text("Theo lịch chung").tag(0) }
            Text(Day.meterName(31)).tag(31)
            ForEach(1...30, id: \.self) { Text(Day.meterName($0)).tag($0) }
        }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

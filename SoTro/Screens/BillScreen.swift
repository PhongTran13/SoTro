import Photos
import QuickLook
import SwiftUI

/// Hóa đơn giấy, thu tiền và mã chuyển khoản.
struct BillScreen: View {
    @Environment(Store.self) private var store
    let uid: UUID

    var body: some View {
        if let bill = store.book.bill(uid) {
            BillDetail(bill: bill, payment: Payment(bill: bill, receiver: store.book.info))
        } else {
            ContentUnavailableView("Hóa đơn đã được xóa", systemImage: "doc.text")
        }
    }
}

private struct BillDetail: View {
    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var file: URL?
    @State private var enlarged: URL?
    @State private var confirming = false
    @State private var saveNote: String?
    let bill: Bill
    let payment: Payment?

    var body: some View {
        List {
            Section { paper }
            Section {
                Button { router.sheet = .period(bill.uid) } label: {
                    LabeledContent("Kỳ thuê", value: "\(Day.display(bill.from)) – \(Day.display(bill.to))")
                }
                .foregroundStyle(Color.primary)
                .accessibilityHint("Sửa kỳ thuê")
                Button("Sửa hóa đơn") { router.sheet = .editBill(bill.uid) }
            }
            Section {
                LabeledContent("Đã thu") { Text(Money.cash(bill.paid)).monospacedDigit() }
                LabeledContent("Còn lại") {
                    Text(Money.cash(bill.due)).font(.headline).foregroundStyle(.primary).monospacedDigit()
                }
                if bill.due > 0 {
                    Button("Thu tiền") { router.sheet = .payment(bill.uid) }.fontWeight(.semibold)
                }
                if bill.paid > 0 {
                    Button("Điều chỉnh số đã thu") { router.sheet = .adjust(bill.uid) }
                }
            }
            Section("Chuyển khoản") { transfer }
            Section {
                if let image {
                    Button { save(image) } label: {
                        Label(saveNote ?? "Lưu ảnh vào Ảnh", systemImage: "square.and.arrow.down")
                    }
                }
                ShareLink(item: text) { Label("Gửi dạng chữ", systemImage: "text.bubble") }
            }
            Section { deletion }
        }
        .navigationTitle(bill.room.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if let file {
                    ShareLink(item: file) { Label("Gửi ảnh hóa đơn", systemImage: "square.and.arrow.up") }
                }
            }
        }
        .quickLookPreview($enlarged)
        .task(id: Content(bill: bill, payment: payment)) { draw() }
    }

    private struct Content: Equatable {
        let bill: Bill
        let payment: Payment?
    }

    private var text: String { bill.text(title: store.book.title, payment: payment) }

    @ViewBuilder private var paper: some View {
        if let image {
            Button { enlarged = file } label: {
                Image(uiImage: image).resizable().scaledToFit()
            }
            .buttonStyle(.plain)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.white)
            .accessibilityLabel(text)
            .accessibilityHint("Chạm hai lần để phóng to")
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 300)
        }
    }

    @ViewBuilder private var transfer: some View {
        if bill.due <= 0 {
            Label("Đã thu đủ, không cần chuyển khoản.", systemImage: "checkmark.circle.fill").foregroundStyle(Color.secondary)
        } else if bill.due >= Payment.amountLimit {
            Text("Số tiền còn lại vượt hạn mức của mã QR này.").foregroundStyle(Color.secondary)
        } else if let payment {
            LabeledContent(payment.bank, value: payment.account)
            LabeledContent("Chủ tài khoản", value: payment.holder)
            LabeledContent("Nội dung", value: payment.memo)
            Button("Sửa nội dung") { router.sheet = .memo(bill.uid) }
            Button("Đổi tài khoản") { router.sheet = .transfer }
        } else {
            Button { router.sheet = .transfer } label: { Label("Thêm QR chuyển khoản", systemImage: "qrcode") }
        }
    }

    private var deletion: some View {
        Button("Xóa hóa đơn", role: .destructive) { confirming = true }
            .confirmationDialog("Xóa hóa đơn \(String(bill.number))?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Xóa hóa đơn", role: .destructive) {
                    let uid = bill.uid
                    dismiss()
                    store.deleteBill(uid)
                }
                Button("Giữ lại", role: .cancel) {}
            } message: {
                Text(deletionNotice)
            }
    }

    private var deletionNotice: String {
        let paid = bill.paid > 0 ? "Khoản đã thu \(Money.cash(bill.paid)) cũng bị xóa khỏi báo cáo. " : ""
        let meters = store.book.linkedRoom(of: bill) != nil
            ? "Phòng trở về chỉ số điện \(bill.room.e) và nước \(bill.room.w)."
            : "Chỉ số hiện tại của phòng vẫn giữ nguyên."
        return paid + meters
    }

    private func draw() {
        let image = InvoiceImage.render(bill, payment: payment, receiver: store.book.info)
        let url = URL.temporaryDirectory.appendingPathComponent("HoaDon-\(bill.number).png")
        self.image = image
        saveNote = nil
        do {
            try image.pngData()?.write(to: url, options: .atomic)
            file = url
        } catch {
            file = nil
        }
    }

    /// Tách khỏi luồng chính vì Photos gọi khối lệnh này ở luồng nền.
    private nonisolated static func addToPhotos(_ image: UIImage) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAsset(from: image)
        }
    }

    private func save(_ image: UIImage) {
        Task {
            guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else {
                saveNote = "Cần quyền thêm ảnh trong Cài đặt"
                return
            }
            do {
                try await Self.addToPhotos(image)
                saveNote = "Đã lưu ảnh"
            } catch {
                saveNote = "Chưa lưu được ảnh, chạm để thử lại"
            }
        }
    }
}

struct PaymentForm: View {
    @Environment(Store.self) private var store
    @State private var amount: Int?
    let bill: Bill

    init(bill: Bill) {
        self.bill = bill
        _amount = State(initialValue: bill.due)
    }

    var body: some View {
        FormSheet(title: "Thu tiền", action: "Xác nhận", canSave: (amount ?? 0) > 0, save: save) {
            Section {
                NumberRow("Số tiền thu thêm", value: $amount, unit: "₫")
            } footer: {
                Text("\(bill.room.name) còn \(Money.cash(bill.due)).")
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() throws -> Bool {
        guard let amount, amount > 0, amount <= bill.due else { throw InputError("Số tiền không được vượt quá số còn lại.") }
        return store.update { $0.setPaid(bill.paid + amount, for: bill.uid) }
    }
}

struct AdjustForm: View {
    @Environment(Store.self) private var store
    @State private var amount: Int?
    let bill: Bill

    init(bill: Bill) {
        self.bill = bill
        _amount = State(initialValue: bill.paid)
    }

    var body: some View {
        FormSheet(title: "Điều chỉnh đã thu", canSave: amount != nil, save: save) {
            Section {
                NumberRow("Tổng đã thu", value: $amount, unit: "₫")
            } footer: {
                Text("Tổng hóa đơn \(Money.cash(bill.total)).")
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() throws -> Bool {
        guard let amount, amount <= bill.total else { throw InputError("Số đã thu vượt tổng hóa đơn.") }
        return store.update { $0.setPaid(amount, for: bill.uid) }
    }
}

struct MemoForm: View {
    @Environment(Store.self) private var store
    @State private var memo: String
    let bill: Bill

    init(bill: Bill) {
        self.bill = bill
        _memo = State(initialValue: Payment.memo(for: bill))
    }

    var body: some View {
        let clean = Payment.cleanMemo(memo)
        FormSheet(title: "Nội dung chuyển khoản", canSave: (1...Payment.memoLimit).contains(clean.count), save: {
            store.update { $0.setMemo(clean, for: bill.uid) }
        }) {
            Section {
                TextField("Nội dung", text: $memo).textInputAutocapitalization(.characters).autocorrectionDisabled()
            } footer: {
                Text("Trên mã QR: \(clean.isEmpty ? "chưa có" : clean) (\(clean.count)/\(Payment.memoLimit) ký tự)")
            }
        }
        .presentationDetents([.medium, .large])
    }
}

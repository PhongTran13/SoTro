import Foundation
import Observation

/// Giữ dữ liệu trong bộ nhớ và ghi ra tệp sau mỗi thay đổi.
@MainActor
@Observable
final class Store {
    private(set) var book: Book
    /// Kỳ đang xem, dùng chung cho mọi tab.
    var month = Month.current
    /// Thông báo lỗi lưu hoặc đọc tệp, hiện ở màn hình gốc.
    var failure: String?

    /// Hóa đơn vừa xóa, giữ đến khi người dùng đóng thông báo hoàn tác.
    private(set) var deletedBill: Bill?
    @ObservationIgnored private var beforeDeletion: Book?

    @ObservationIgnored private let file: URL?
    @ObservationIgnored private var reminderTask: Task<Void, Never>?

    init(file: URL? = Store.defaultFile) {
        self.file = file
        book = Book()
        guard let file, FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            book = try Backup.decode(Data(contentsOf: file))
        } catch {
            // Không ghi đè tệp không đọc được: đổi tên để còn cứu dữ liệu.
            let copy = file.deletingLastPathComponent()
                .appendingPathComponent("SoTro-loi-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: file, to: copy)
            failure = "Không đọc được dữ liệu đã lưu. Tệp cũ được giữ lại trong máy. Bạn có thể khôi phục từ bản sao lưu."
        }
    }

    init(sample: Book) {
        file = nil
        book = sample
    }

    nonisolated static var defaultFile: URL {
        URL.applicationSupportDirectory.appendingPathComponent("SoTro.json")
    }

    /// Ghi thành công rồi mới đổi dữ liệu trên màn hình, nên lỗi lưu không làm mất gì.
    @discardableResult
    func update(_ change: (inout Book) throws -> Void) rethrows -> Bool {
        var next = book
        try change(&next)
        do {
            try write(next)
        } catch {
            failure = "Lưu thất bại. Kiểm tra dung lượng máy rồi thử lại."
            return false
        }
        book = next
        scheduleReminders()
        return true
    }

    func deleteBill(_ uid: UUID) {
        guard let bill = book.bill(uid) else { return }
        let before = book
        guard update({ $0.removeBill(uid) }) else { return }
        beforeDeletion = before
        deletedBill = bill
    }

    func closeDeletion() {
        beforeDeletion = nil
        deletedBill = nil
    }

    @discardableResult
    func undoDeletion() -> Bool {
        guard let before = beforeDeletion else { return false }
        closeDeletion()
        return update { $0 = before }
    }

    func syncReminders() async {
        await Reminders.sync(book)
    }

    private func write(_ book: Book) throws {
        guard let file else { return }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Backup.encode(book).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Gộp nhiều lần gõ liên tiếp thành một lần đặt lại lịch nhắc.
    private func scheduleReminders() {
        reminderTask?.cancel()
        reminderTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            await self?.syncReminders()
        }
    }
}

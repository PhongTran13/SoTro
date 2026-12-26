#if DEBUG
import Foundation

/// Dữ liệu mẫu để chụp màn hình và xem trước, bật bằng tham số khởi chạy `-demo`.
enum SampleData {
    static var book: Book {
        let month = Month.current, today = Day.today
        var book = Book()
        book.title = "Nhà trọ Hoa Mai"
        book.info.address = "12 Đường Số 3, Quận 7"
        book.info.tel = "0900 000 000"
        book.info.owner = "Chủ nhà"
        book.info.bin = "970436"
        book.info.account = "000000000001"
        book.info.holder = "TAI KHOAN MAU"
        book.info.qrEnabled = true
        let tenants = [("Phòng 101", "Nguyễn Văn An", 2_800_000), ("Phòng 102", "Trần Thị Bình", 3_000_000),
                       ("Phòng 201", "Lê Minh Châu", 3_200_000), ("Phòng 202", "Phạm Thu Dung", 3_200_000),
                       ("Phòng 301", "", 3_500_000)]
        for (index, tenant) in tenants.enumerated() {
            book.rooms.append(Room(id: index + 1, name: tenant.0, person: tenant.1, rent: tenant.2, electric: 3_500,
                                   water: 15_000, fee: 100_000, e: 1_200 + index * 85, w: 210 + index * 9))
        }
        for id in [1, 2] {
            guard let room = book.room(id) else { continue }
            var input = book.billInput(for: room, in: month)
            input.ne = room.e + 96 + id * 7
            input.nw = room.w + 6 + id
            input.readTo = max(input.readTo, input.readFrom)
            _ = try? book.addBill(input, roomID: id, in: month, today: today)
        }
        if let first = book.bills.last { book.setPaid(first.total, for: first.uid) }
        if let room = book.room(3) {
            book.record(room, in: month, today: today) { $0.ne = String(room.e + 110); $0.nw = String(room.w + 8) }
        }
        book.costs = [Cost(m: month.key, note: "Sửa máy bơm", amount: 450_000)]
        return book
    }
}
#endif

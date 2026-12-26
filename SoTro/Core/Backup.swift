import Foundation

enum Backup {
    static func encode(_ book: Book) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(book)
    }

    static func decode(_ data: Data) throws -> Book {
        try JSONDecoder().decode(Book.self, from: data)
    }

    /// Đọc tệp sao lưu của iOS hoặc Android và kiểm tra chặt trước khi cho thay dữ liệu.
    static func read(_ data: Data) throws -> Book {
        guard let book = try? decode(data), isValid(book) else {
            throw InputError("Tệp không đúng định dạng Sổ Trọ.")
        }
        return book
    }

    static func isValid(_ book: Book) -> Bool {
        let ids = book.rooms.map(\.id)
        return book.v == 1
            && Set(ids).count == ids.count
            && isSafe(book.seq)
            && (0...31).contains(book.meterDay)
            && book.rooms.allSatisfy(isValid)
            && book.bills.allSatisfy(isValid)
            && book.costs.allSatisfy { isMonth($0.m) && isSafe($0.amount) }
            && book.drafts.allSatisfy { isDraftKey($0.key) && isDate($0.value.taken) }
    }

    private static func isValid(_ room: Room) -> Bool {
        [room.id, room.deposit, room.rent, room.electric, room.water, room.fee, room.e, room.w].allSatisfy(isSafe)
            && (0...31).contains(room.meterDay) && isDate(room.start) && isDate(room.end)
    }

    private static func isValid(_ bill: Bill) -> Bool {
        let room = bill.room
        return [room.id, room.deposit, room.rent, room.electric, room.water, room.fee, room.e, room.w,
                bill.ne, bill.nw, bill.total, bill.paid].allSatisfy(isSafe)
            && isMonth(bill.m)
            && bill.ne >= room.e && bill.nw >= room.w
            && bill.total == bill.charges.total && bill.paid <= bill.total
    }

    private static func isSafe(_ value: Int) -> Bool { (0...Money.safeLimit).contains(value) }
    private static func isDate(_ text: String) -> Bool { text.isEmpty || Day.isValid(text) }
    private static func isMonth(_ text: String) -> Bool { text.count == 7 && Month(text) != nil }

    private static func isDraftKey(_ key: String) -> Bool {
        let parts = key.split(separator: "_", omittingEmptySubsequences: false).map(String.init)
        return parts.count == 2 && isMonth(parts[0]) && Money.isDigits(parts[1])
    }
}

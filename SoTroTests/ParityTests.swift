import XCTest
@testable import SoTro

/// So với kết quả chạy chính mã JavaScript trong SoTro-1.2.apk (android-1.2.json).
final class ParityTests: XCTestCase {
    private var golden: [String: Any] = [:]

    override func setUpWithError() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "android-1.2", withExtension: "json"))
        golden = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    private func rows(_ key: String) throws -> [[Any]] { try XCTUnwrap(golden[key] as? [[Any]]) }

    private func androidBook() throws -> Book {
        try Backup.read(Data(XCTUnwrap(golden["backup"] as? String).utf8))
    }

    /// Trạng thái trước khi lập hai hóa đơn trong dữ liệu mẫu.
    private func bookBeforeBills() throws -> Book {
        var book = try androidBook()
        for bill in book.bills {
            book.setPaid(0, for: bill.uid)
            book.cancelBill(bill.uid)
        }
        book.seq = Book.firstNumber
        book.drafts = [:]
        return book
    }

    func testAmountInWords() throws {
        for row in try rows("words") {
            XCTAssertEqual(Money.words(try XCTUnwrap(row[0] as? Int)), row[1] as? String)
        }
    }

    func testMemos() throws {
        for row in try rows("memo") {
            XCTAssertEqual(Payment.cleanMemo(try XCTUnwrap(row[0] as? String)), row[1] as? String)
        }
        for row in try rows("roomMemo") {
            let memo = Payment.roomMemo(name: try XCTUnwrap(row[0] as? String), month: try XCTUnwrap(row[1] as? String),
                                        number: try XCTUnwrap(row[2] as? Int))
            XCTAssertEqual(memo, row[3] as? String)
        }
    }

    func testSchedule() throws {
        try check("next", try bookBeforeBills())
        try check("afterBills", try androidBook())
    }

    private func check(_ key: String, _ book: Book) throws {
        for row in try rows(key) {
            let today = try XCTUnwrap(row[0] as? String)
            let group = book.nextGroup(from: today)
            XCTAssertEqual(group?.due, row[1] as? String, today)
            XCTAssertEqual(group?.remind, row[2] as? String, today)
            XCTAssertEqual(group?.rooms.map(\.id), row[3] as? [Int], today)
        }
    }

    func testBillsMatchAndroid() throws {
        let android = try androidBook()
        var book = try bookBeforeBills()
        let month = try XCTUnwrap(Month("2026-12"))
        for (id, ne, nw) in [(1, 196, 27), (2, 150, 25)] {
            var input = book.billInput(for: try XCTUnwrap(book.room(id)), in: month)
            input.ne = ne
            input.nw = nw
            input.readFrom = "2026-11-30"
            input.readTo = "2026-12-31"
            try book.addBill(input, roomID: id, in: month, today: "2026-12-26")
        }
        let second = try XCTUnwrap(book.bills.first)
        book.setPaid(1_000_000, for: second.uid)

        XCTAssertEqual(book.rooms, android.rooms)
        XCTAssertEqual(book.seq, android.seq)
        let codes = try XCTUnwrap(golden["codes"] as? [String])
        let texts = try XCTUnwrap(golden["text"] as? [String])
        for (index, bill) in book.bills.reversed().enumerated() {
            let payment = try XCTUnwrap(Payment(bill: bill, receiver: book.info))
            XCTAssertEqual(payment.code, codes[index])
            XCTAssertEqual(bill.text(title: book.title, payment: payment), texts[index])
        }
        for (mine, theirs) in zip(book.bills, android.bills) {
            var mine = mine
            mine.uid = theirs.uid
            XCTAssertEqual(mine, theirs)
        }
    }

    func testReadyRooms() throws {
        let book = try androidBook()
        XCTAssertEqual(book.readyRooms(in: try XCTUnwrap(Month("2026-12"))).map(\.id), golden["ready"] as? [Int])
    }

    /// Xuất lại từ iOS phải còn đủ mọi khóa mà bản Android kiểm tra khi khôi phục.
    func testExportKeepsAndroidFormat() throws {
        let book = try androidBook()
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Backup.encode(book)) as? [String: Any])
        let bill = try XCTUnwrap((json["bills"] as? [[String: Any]])?.first)
        for key in ["id", "name", "person", "phone", "deposit", "rent", "electric", "water", "fee", "e", "w",
                    "ne", "nw", "m", "total", "paid", "from", "to", "readFrom", "readTo", "number", "created", "info"] {
            XCTAssertNotNil(bill[key], key)
        }
        XCTAssertNil(bill["uid"])
        XCTAssertNil(bill["room"])
        let again = try Backup.read(Backup.encode(book))
        XCTAssertEqual(again.rooms, book.rooms)
        XCTAssertEqual(again.drafts, book.drafts)
        XCTAssertEqual(again.bills.map(\.total), book.bills.map(\.total))
    }
}

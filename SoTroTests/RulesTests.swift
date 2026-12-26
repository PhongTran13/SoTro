import CoreImage
import XCTest
@testable import SoTro

final class RulesTests: XCTestCase {
    private let month = Month(year: 2026, month: 12)
    private let today = "2026-12-26"

    private func makeBook() -> Book {
        var book = Book()
        book.meterDay = 31
        book.rooms = [Room(id: 7, name: "Phòng 7", person: "An", rent: 2_000_000, electric: 3_500, water: 15_000, e: 100, w: 20)]
        return book
    }

    private func bill(_ book: Book, ne: Int, nw: Int) -> Bill {
        var bill = book.newBill(for: book.rooms[0], in: month, today: today)
        bill.ne = ne
        bill.nw = nw
        return bill
    }

    func testBillMovesMetersAndDeletingRestoresThem() throws {
        var book = makeBook()
        try book.addBill(bill(book, ne: 150, nw: 25))
        let saved = book.bills[0]
        XCTAssertEqual(saved.total, 2_000_000 + 50 * 3_500 + 5 * 15_000)
        XCTAssertEqual([saved.readTo, saved.from, saved.to], ["2026-12-26", "2026-12-26", "2027-01-25"])
        XCTAssertEqual([book.rooms[0].e, book.rooms[0].w], [150, 25])
        XCTAssertThrowsError(try book.addBill(bill(book, ne: 160, nw: 26)))
        book.removeBill(saved.uid)
        XCTAssertTrue(book.bills.isEmpty)
        XCTAssertEqual([book.rooms[0].e, book.rooms[0].w], [100, 20])
    }

    func testDeletingKeepsMetersChangedLater() throws {
        var book = makeBook()
        try book.addBill(bill(book, ne: 150, nw: 25))
        book.rooms[0].e = 155
        book.removeBill(book.bills[0].uid)
        XCTAssertEqual(book.rooms[0].e, 155)
    }

    func testRejectsBadBillsWithoutChangingAnything() throws {
        var book = makeBook()
        let before = book
        XCTAssertThrowsError(try book.addBill(bill(book, ne: 99, nw: 25)))
        XCTAssertEqual(book, before)

        try book.addBill(bill(book, ne: 150, nw: 25))
        book.setPaid(book.bills[0].total, for: book.bills[0].uid)
        var cheaper = book.bills[0]
        cheaper.room.rent = 1
        let paid = book
        XCTAssertThrowsError(try book.updateBill(cheaper))
        XCTAssertEqual(book, paid)
    }

    func testPeriodFollowsReadingDayUntilChosen() {
        var dates = BillDates(readFrom: "2026-11-16", readTo: "2026-12-16")
        dates.setReadTo("2026-12-20")
        XCTAssertEqual([dates.from, dates.to], ["2026-12-20", "2027-01-19"])
        dates.setFrom("2026-12-01")
        dates.setReadTo("2026-12-22")
        XCTAssertEqual([dates.from, dates.to], ["2026-12-01", "2026-12-31"])
        XCTAssertTrue(dates.isManual)
        dates.followReadDay()
        XCTAssertEqual([dates.from, dates.to], ["2026-12-22", "2027-01-21"])
    }

    @MainActor
    func testUndoDeletion() throws {
        let store = Store(sample: makeBook())
        let new = bill(store.book, ne: 150, nw: 25)
        try store.update { try $0.addBill(new) }
        let before = store.book
        store.deleteBill(new.uid)
        XCTAssertTrue(store.book.bills.isEmpty)
        XCTAssertTrue(store.undoDeletion())
        XCTAssertEqual(store.book, before)
        XCTAssertNil(store.deletedBill)
    }

    func testDraftExpiresWhenTenantChanges() {
        var book = makeBook()
        book.record(book.rooms[0], in: month, today: today) { $0.ne = "150"; $0.nw = "25" }
        guard case .ready = book.reading(for: book.rooms[0], in: month) else { return XCTFail("Phải đủ số") }
        var room = book.rooms[0]
        room.person = "Bình"
        book.put(room)
        XCTAssertTrue(book.drafts.isEmpty)
        XCTAssertEqual(book.reading(for: room, in: month), .missing)
    }

    func testHugeNumbersDoNotCrash() {
        var book = makeBook()
        book.rooms[0].electric = 99_999_999_999
        book.record(book.rooms[0], in: month, today: today) { $0.ne = "99999999999"; $0.nw = "25" }
        guard case .invalid = book.reading(for: book.rooms[0], in: month) else { return XCTFail("Phải báo lỗi") }
    }

    func testShortMonthsUseLastDay() {
        XCTAssertEqual(Month(year: 2027, month: 2).day(31), "2027-02-28")
        XCTAssertEqual(Month(year: 2028, month: 2).day(30), "2028-02-29")
        XCTAssertEqual(Month(year: 2026, month: 12).adding(1).key, "2027-01")
        XCTAssertEqual(Month(year: 2027, month: 1).adding(-1).key, "2026-12")
        XCTAssertFalse(Day.isValid("2027-02-29"))
    }

    func testNumberInput() {
        func edit(_ text: String, _ at: Int, _ length: Int, _ new: String) -> String? {
            NumberInput.edit(text, range: NSRange(location: at, length: length), with: new, grouped: true)
                .map { "\($0.text)|\($0.caret)" }
        }
        XCTAssertEqual(edit("", 0, 0, "5"), "5|1")
        XCTAssertEqual(edit("999", 3, 0, "9"), "9.999|5")
        XCTAssertEqual(edit("1.234", 1, 1, ""), "234|0")
        XCTAssertEqual(edit("1.234.567", 9, 0, ""), "1.234.567|9")
        XCTAssertEqual(edit("0", 1, 0, "7"), "7|1")
        XCTAssertEqual(edit("", 0, 0, "1.500.000 ₫"), "1.500.000|9")
        XCTAssertNil(edit("", 0, 0, "1.5"))
        XCTAssertNil(edit("", 0, 0, "abc"))
        XCTAssertNil(edit("99.999.999.999", 14, 0, "9"))
    }

    func testRestoreRejectsBrokenFiles() throws {
        XCTAssertThrowsError(try Backup.read(Data("{}".utf8)))
        var book = makeBook()
        try book.addBill(bill(book, ne: 150, nw: 25))
        XCTAssertNoThrow(try Backup.read(Backup.encode(book)))
        book.bills[0].total += 1
        XCTAssertThrowsError(try Backup.read(Backup.encode(book)))
    }

    func testRemindersOnlyInTheFuture() throws {
        let groups = makeBook().upcomingGroups(from: today)
        XCTAssertEqual(groups.first?.due, "2026-12-31")
        XCTAssertEqual(groups.count, 12)
        let afterReminder = try XCTUnwrap(Day.date("2026-12-29", hour: 9))
        XCTAssertEqual(Reminders.pending(groups, now: afterReminder).first?.due, "2027-01-31")
    }

    /// Mã QR trên ảnh hóa đơn phải quét ra đúng nội dung chuyển khoản.
    func testInvoiceImageHasReadableQR() throws {
        var book = makeBook()
        book.info.bin = "970436"
        book.info.account = "0123456789"
        book.info.holder = "NGUYEN VAN A"
        book.info.qrEnabled = true
        try book.addBill(bill(book, ne: 150, nw: 25))
        let saved = book.bills[0]
        let payment = try XCTUnwrap(Payment(bill: saved, receiver: book.info))
        let image = InvoiceImage.render(saved, payment: payment, receiver: book.info)
        XCTAssertEqual(image.size.width, 1140)
        let detector = try XCTUnwrap(CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                                options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        let found = detector.features(in: CIImage(cgImage: try XCTUnwrap(image.cgImage)))
        XCTAssertEqual(found.compactMap { ($0 as? CIQRCodeFeature)?.messageString }, [payment.code])
        add(XCTAttachment(image: image))
    }

    @MainActor
    func testStoreSavesAndKeepsBrokenFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("SoTro.json")
        let sample = makeBook()
        XCTAssertTrue(Store(file: file).update { $0 = sample })
        XCTAssertEqual(Store(file: file).book.rooms, sample.rooms)

        try Data("hỏng".utf8).write(to: file)
        let store = Store(file: file)
        XCTAssertNotNil(store.failure)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.contains("loi") }.count, 1)
    }
}

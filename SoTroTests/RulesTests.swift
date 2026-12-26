import CoreImage
import XCTest
@testable import SoTro

final class RulesTests: XCTestCase {
    private let month = Month(year: 2026, month: 12)
    private let today = "2026-12-26"

    private func makeBook() -> Book {
        var book = Book()
        book.rooms = [Room(id: 7, name: "Phòng 7", person: "An", rent: 2_000_000, electric: 3_500, water: 15_000, e: 100, w: 20)]
        return book
    }

    private func input(_ book: Book, ne: Int, nw: Int) -> BillInput {
        var input = book.billInput(for: book.rooms[0], in: month)
        input.ne = ne
        input.nw = nw
        return input
    }

    func testBillMovesMetersAndCancelRestoresThem() throws {
        var book = makeBook()
        let bill = try book.addBill(input(book, ne: 150, nw: 25), roomID: 7, in: month, today: today)
        XCTAssertEqual(bill.total, 2_000_000 + 50 * 3_500 + 5 * 15_000)
        XCTAssertEqual([book.rooms[0].e, book.rooms[0].w], [150, 25])
        XCTAssertThrowsError(try book.addBill(input(book, ne: 160, nw: 26), roomID: 7, in: month, today: today))

        book.setPaid(1, for: bill.uid)
        XCTAssertFalse(book.canCancel(book.bills[0]))
        book.setPaid(0, for: bill.uid)
        book.cancelBill(bill.uid)
        XCTAssertTrue(book.bills.isEmpty)
        XCTAssertEqual([book.rooms[0].e, book.rooms[0].w], [100, 20])
    }

    func testRejectsLowerReadingWithoutChangingAnything() {
        var book = makeBook()
        let before = book
        XCTAssertThrowsError(try book.addBill(input(book, ne: 99, nw: 25), roomID: 7, in: month, today: today))
        XCTAssertEqual(book, before)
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
        try book.addBill(input(book, ne: 150, nw: 25), roomID: 7, in: month, today: today)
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
        let bill = try book.addBill(input(book, ne: 150, nw: 25), roomID: 7, in: month, today: today)
        let payment = try XCTUnwrap(Payment(bill: bill, receiver: book.info))
        let image = InvoiceImage.render(bill, payment: payment, receiver: book.info)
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

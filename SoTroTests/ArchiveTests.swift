import XCTest
@testable import SoTro

/// Tệp .sotro phải mở được trên cả hai máy, và không bao giờ ghi đè tệp đã bị thay đổi.
final class ArchiveTests: XCTestCase {
    private struct Golden: Decodable {
        let password: String, key: Data, times: [Int64], json: [String], file: Data
    }

    /// Kho lưu giả, có thể hỏng giữa chừng.
    private final class Shelf: BackupStorage {
        var remoteFile: Data, good: Data, staged: Data?
        var cutsUploadAt: Int?

        init(_ file: Data) { remoteFile = file; good = file }
        func pending() -> Data? { staged }
        func verified() throws -> Data { good }
        func remote() throws -> Data { remoteFile }
        func stage(_ file: Data) throws { staged = file }
        func upload(_ file: Data) throws { remoteFile = cutsUploadAt.map { file.prefix($0) } ?? file }
        func accept(_ file: Data) throws { good = file; staged = nil }
    }

    private let salt = Data(repeating: 1, count: 16), key = Data(repeating: 2, count: 32)

    private func golden() throws -> Golden {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "archive-1.4", withExtension: "json"))
        return try JSONDecoder().decode(Golden.self, from: Data(contentsOf: url))
    }

    private func shelf() throws -> Shelf {
        Shelf(try BackupArchive.append(Data("một".utf8), time: 1, to: [], key: key, salt: salt))
    }

    private func contents(_ file: Data) throws -> [String] {
        try BackupArchive.decode(file, key: key).map { String(decoding: try $0.json(), as: UTF8.self) }
    }

    func testOpensAndroidFile() throws {
        let golden = try golden()
        let key = try BackupArchive.deriveKey(password: golden.password, salt: BackupArchive.salt(of: golden.file))
        XCTAssertEqual(key, golden.key)
        let versions = try BackupArchive.decode(golden.file, key: key)
        XCTAssertEqual(versions.map(\.time), golden.times)
        XCTAssertEqual(try versions.map { String(decoding: try $0.json(), as: UTF8.self) }, golden.json)
        XCTAssertNoThrow(try Backup.read(versions[0].json()))

        let wrong = try BackupArchive.deriveKey(password: golden.password + "x", salt: BackupArchive.salt(of: golden.file))
        XCTAssertThrowsError(try BackupArchive.decode(golden.file, key: wrong)) { XCTAssertEqual($0 as? BackupProblem, .locked) }
        XCTAssertThrowsError(try BackupArchive.salt(of: Data("{}".utf8))) { XCTAssertEqual($0 as? BackupProblem, .badFile) }
    }

    /// Mã kiểm tra chuẩn của gzip, để máy Android đọc được.
    func testGzip() throws {
        XCTAssertEqual(Gzip.checksum(Data("123456789".utf8)), 0xcbf4_3926)
        let text = Data(String(repeating: "Phòng 101 ", count: 5_000).utf8)
        XCTAssertEqual(try Gzip.unpack(Gzip.pack(text), limit: 100_000), text)
        XCTAssertThrowsError(try Gzip.unpack(Gzip.pack(text), limit: 100)) { XCTAssertEqual($0 as? BackupProblem, .tooLarge) }
    }

    func testKeepsThirtyVersions() throws {
        let shelf = try shelf()
        for index in 2...35 {
            let receipt = try BackupTransfer.update(shelf, key: key, book: Data("bản \(index)".utf8), time: Int64(index), pause: 0)
            XCTAssertEqual(receipt.count, min(index, 30))
        }
        let all = try contents(shelf.remoteFile)
        XCTAssertEqual(all.count, 30)
        XCTAssertEqual([all.first, all.last], ["bản 35", "bản 6"])
    }

    func testRefusesFileChangedElsewhere() throws {
        let shelf = try shelf()
        let other = try BackupArchive.append(Data("máy khác".utf8), time: 5, to: [], key: key, salt: salt)
        shelf.remoteFile = other
        XCTAssertThrowsError(try BackupTransfer.update(shelf, key: key, book: Data("hai".utf8), time: 2, pause: 0)) {
            XCTAssertEqual($0 as? BackupProblem, .conflict)
        }
        XCTAssertEqual(shelf.remoteFile, other)
    }

    func testResumesInterruptedUpload() throws {
        let shelf = try shelf()
        shelf.cutsUploadAt = 40
        XCTAssertThrowsError(try BackupTransfer.update(shelf, key: key, book: Data("hai".utf8), time: 2, pause: 0)) {
            XCTAssertEqual($0 as? BackupProblem, .unconfirmed)
        }
        XCTAssertEqual(try contents(shelf.good), ["một"])
        shelf.cutsUploadAt = nil
        XCTAssertEqual(try BackupTransfer.update(shelf, key: key, book: Data("ba".utf8), time: 3, pause: 0).count, 3)
        XCTAssertEqual(try contents(shelf.remoteFile), ["ba", "hai", "một"])
        XCTAssertNil(shelf.staged)
    }

    func testRealFileRoundTrip() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = try BackupArchive.append(Data("một".utf8), time: 1, to: [], key: key, salt: salt)
        let file = DriveFile(url: folder.appendingPathComponent("a.sotro"), folder: folder.appendingPathComponent("local"))
        try file.accept(first)
        try file.upload(first)
        XCTAssertEqual(try BackupTransfer.update(file, key: key, book: Data("hai".utf8), time: 2, pause: 0).count, 2)
        XCTAssertEqual(try contents(file.remote()), ["hai", "một"])
    }

    func testNextNight() throws {
        let before = try XCTUnwrap(Day.date("2026-12-31", hour: 21)), after = try XCTUnwrap(Day.date("2026-12-31", hour: 22))
        XCTAssertEqual(BackupArchive.nextNight(after: before, calendar: Day.calendar), after)
        XCTAssertEqual(BackupArchive.nextNight(after: after, calendar: Day.calendar), Day.date("2027-01-01", hour: 22))
    }
}

import CommonCrypto
import CryptoKit
import Foundation

/// Lý do chưa sao lưu hoặc chưa mở được tệp.
enum BackupProblem: Error, Equatable {
    case badFile, locked, tooLarge, conflict, unconfirmed, noAccess, noData

    var message: String {
        switch self {
        case .badFile: "Tệp không đúng định dạng Sổ Trọ. Chọn tệp .sotro đã mã hóa."
        case .locked: "Không thể mở khóa trên máy. Hãy tạo tệp mới hoặc khôi phục bằng mật khẩu."
        case .tooLarge: "Bản sao vượt giới hạn dung lượng. Hãy tạo tệp mới."
        case .conflict: "Tệp trên Drive đã thay đổi. Để giữ bản cũ, hãy tạo tệp sao lưu mới."
        case .unconfirmed: "Đã gửi dữ liệu nhưng chưa đọc lại được đúng nội dung."
        case .noAccess: "Không còn quyền mở tệp. Kiểm tra tài khoản Drive rồi tạo tệp mới."
        case .noData: "Chưa có dữ liệu để sao lưu."
        }
    }
}

/// Tệp .sotro: tối đa 30 phiên bản trong một tệp mã hóa, dùng chung với Sổ Trọ 1.4 trên Android.
///
/// `"SOTRO14\n"` · muối 16 byte · IV 12 byte · AES-256-GCM(số phiên bản, rồi từng cặp thời gian và JSON nén gzip).
/// Khóa lấy từ mật khẩu bằng PBKDF2-HMAC-SHA256, 600.000 vòng.
enum BackupArchive {
    struct Version: Equatable, Sendable {
        /// Mili giây từ 1970, như Android.
        let time: Int64
        let zipped: Data

        var date: Date { Date(timeIntervalSince1970: Double(time) / 1000) }

        func json() throws -> Data { try Gzip.unpack(zipped, limit: BackupArchive.maxBook) }
    }

    static let keep = 30
    static let maxBook = 20_000_000
    static let maxFile = 32_000_000
    static let minPassword = 10
    private static let magic = Data("SOTRO14\n".utf8)
    private static let saltSize = 16, ivSize = 12, tagSize = 16

    static func newSalt() -> Data {
        SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
    }

    static func deriveKey(password: String, salt: Data) throws -> Data {
        let secret = Array(password.precomposedStringWithCanonicalMapping.utf8).map(CChar.init(bitPattern:))
        var key = [UInt8](repeating: 0, count: 32)
        let status = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), secret, secret.count, Array(salt), salt.count,
                                          CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000, &key, key.count)
        guard status == Int32(kCCSuccess) else { throw BackupProblem.locked }
        return Data(key)
    }

    static func salt(of file: Data) throws -> Data {
        guard file.count >= magic.count + saltSize + ivSize + tagSize, file.count <= maxFile,
              file.prefix(magic.count) == magic else { throw BackupProblem.badFile }
        return Data(file.dropFirst(magic.count).prefix(saltSize))
    }

    /// Thêm bản mới lên đầu, giữ 29 bản trước đó.
    static func append(_ book: Data, time: Int64, to old: [Version], key: Data, salt: Data) throws -> Data {
        guard book.count <= maxBook else { throw BackupProblem.tooLarge }
        guard !book.isEmpty, salt.count == saltSize else { throw BackupProblem.badFile }
        let versions = [Version(time: time, zipped: try Gzip.pack(book))] + old.prefix(keep - 1)
        var plain = Data()
        plain.appendInteger(Int32(versions.count))
        for version in versions {
            plain.appendInteger(version.time)
            plain.appendInteger(Int32(version.zipped.count))
            plain.append(version.zipped)
        }
        let header = magic + salt
        guard header.count + ivSize + plain.count + tagSize <= maxFile else { throw BackupProblem.tooLarge }
        let box = try AES.GCM.seal(plain, using: SymmetricKey(data: key), authenticating: header)
        return header + Data(box.nonce) + box.ciphertext + box.tag
    }

    /// Các phiên bản trong tệp, mới nhất trước.
    static func decode(_ file: Data, key: Data) throws -> [Version] {
        _ = try salt(of: file)
        let headerSize = magic.count + saltSize
        let plain: Data
        do {
            let box = try AES.GCM.SealedBox(combined: Data(file.dropFirst(headerSize)))
            plain = try AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: Data(file.prefix(headerSize)))
        } catch {
            throw BackupProblem.locked
        }
        var rest = plain[...]
        let count = try rest.takeInteger(Int32.self)
        guard (1...Int32(keep)).contains(count) else { throw BackupProblem.badFile }
        var versions: [Version] = []
        for _ in 0..<count {
            let time = try rest.takeInteger(Int64.self)
            let size = Int(try rest.takeInteger(Int32.self))
            guard size > 0, size <= rest.count else { throw BackupProblem.badFile }
            versions.append(Version(time: time, zipped: Data(rest.prefix(size))))
            rest = rest.dropFirst(size)
        }
        guard rest.isEmpty else { throw BackupProblem.badFile }
        return versions
    }

    /// 22:00 kế tiếp theo giờ trên máy.
    static func nextNight(after now: Date, calendar: Calendar = .current) -> Date {
        calendar.nextDate(after: now, matching: DateComponents(hour: 22, minute: 0, second: 0), matchingPolicy: .nextTime)
            ?? now.addingTimeInterval(86_400)
    }
}

// MARK: - Ghi an toàn

/// Nơi cất tệp sao lưu: tệp trên Drive cùng hai bản dự phòng trong máy.
protocol BackupStorage {
    /// Bản đang gửi dở, nếu có.
    func pending() -> Data?
    /// Bản gần nhất đã đọc lại đúng.
    func verified() throws -> Data
    func remote() throws -> Data
    func stage(_ file: Data) throws
    func upload(_ file: Data) throws
    /// Ghi nhận bản đã đọc lại đúng và bỏ bản đang gửi.
    func accept(_ file: Data) throws
}

enum BackupTransfer {
    struct Receipt: Equatable, Sendable {
        let count: Int
    }

    /// Thêm một phiên bản vào tệp. Không ghi đè tệp đã bị thay đổi từ nơi khác, và nối tiếp lần gửi dở.
    static func update(_ storage: BackupStorage, key: Data, book: Data, time: Int64, pause: TimeInterval = 0.4) throws -> Receipt {
        let remote = try storage.remote()
        if let staged = storage.pending() {
            let versions = try BackupArchive.decode(staged, key: key)
            if remote == staged {
                try storage.accept(staged)
            } else {
                // Tệp ghi dở là phần đầu của bản đang gửi.
                guard try remote == storage.verified() || staged.starts(with: remote) else { throw BackupProblem.conflict }
                try send(staged, to: storage, pause: pause)
            }
            if try versions[0].json() == book { return Receipt(count: versions.count) }
        }
        let current = try storage.verified()
        guard try storage.remote() == current else { throw BackupProblem.conflict }
        let old = try BackupArchive.decode(current, key: key)
        let next = try BackupArchive.append(book, time: time, to: old, key: key, salt: BackupArchive.salt(of: current))
        try storage.stage(next)
        try send(next, to: storage, pause: pause)
        return Receipt(count: min(BackupArchive.keep, old.count + 1))
    }

    private static func send(_ file: Data, to storage: BackupStorage, pause: TimeInterval) throws {
        try storage.upload(file)
        try confirm(file, in: storage, pause: pause)
        try storage.accept(file)
    }

    /// Đọc lại tối đa 5 lần, mỗi lần chờ lâu gấp đôi.
    static func confirm(_ file: Data, in storage: BackupStorage, pause: TimeInterval = 0.4) throws {
        for attempt in 0..<5 {
            if attempt > 0 { Thread.sleep(forTimeInterval: pause * pow(2, Double(attempt - 1))) }
            if let found = try? storage.remote(), found == file { return }
        }
        throw BackupProblem.unconfirmed
    }
}

// MARK: - gzip

enum Gzip {
    static func pack(_ data: Data) throws -> Data {
        let deflated = try (data as NSData).compressed(using: .zlib) as Data
        var file = Data([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 0xff])
        file.append(deflated)
        file.appendInteger(checksum(data).byteSwapped)
        file.appendInteger(UInt32(truncatingIfNeeded: data.count).byteSwapped)
        return file
    }

    static func unpack(_ file: Data, limit: Int) throws -> Data {
        let bytes = [UInt8](file)
        // Android ghi phần đầu 10 byte, không kèm tên tệp hay chú thích.
        guard bytes.count > 18, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 8, bytes[3] == 0 else { throw BackupProblem.badFile }
        var end = Data(bytes.suffix(8))[...]
        let sum = try end.takeInteger(UInt32.self).byteSwapped
        let size = Int(try end.takeInteger(UInt32.self).byteSwapped)
        guard size <= limit else { throw BackupProblem.tooLarge }
        guard let data = try? (Data(bytes[10..<(bytes.count - 8)]) as NSData).decompressed(using: .zlib) as Data,
              data.count == size, checksum(data) == sum else { throw BackupProblem.badFile }
        return data
    }

    private static let table: [UInt32] = (0..<256).map { index in
        (0..<8).reduce(UInt32(index)) { value, _ in value & 1 == 1 ? 0xedb8_8320 ^ (value >> 1) : value >> 1 }
    }

    static func checksum(_ data: Data) -> UInt32 {
        ~data.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 0xff)] ^ ($0 >> 8) }
    }
}

private extension Data {
    /// Ghi số nguyên theo thứ tự byte lớn trước.
    mutating func appendInteger<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }

    /// Lấy một số nguyên ở đầu và bỏ phần đã đọc. Dùng được cả trên lát cắt của Data.
    mutating func takeInteger<T: FixedWidthInteger>(_ type: T.Type) throws -> T {
        let size = MemoryLayout<T>.size
        guard count >= size else { throw BackupProblem.badFile }
        let value = prefix(size).reduce(T(0)) { $0 << 8 | T(truncatingIfNeeded: $1) }
        self = dropFirst(size)
        return value
    }
}

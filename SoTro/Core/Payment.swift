import Foundation

/// Thông tin chuyển khoản cho phần còn thiếu của một hóa đơn, theo chuẩn VietQR/NAPAS.
struct Payment: Equatable {
    static let memoLimit = 25
    /// Mã QR chuyển nhanh chỉ nhận số tiền dưới mức này.
    static let amountLimit = 500_000_000

    let bin: String
    let bank: String
    let account: String
    let holder: String
    let due: Int
    let memo: String

    init?(bill: Bill, receiver: Info) {
        guard receiver.qrEnabled, Payment.isValid(receiver), let bank = Bank.named(receiver.bin),
              bill.due > 0, bill.due < Payment.amountLimit else { return nil }
        bin = receiver.bin
        self.bank = bank
        account = receiver.account
        holder = receiver.holder
        due = bill.due
        memo = Payment.memo(for: bill)
    }

    static func isValid(_ info: Info) -> Bool {
        Bank.named(info.bin) != nil
            && (6...19).contains(info.account.count) && Money.isDigits(info.account)
            && !info.account.allSatisfy { $0 == "0" }
            && !info.holder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Chuỗi EMVCo để đưa vào mã QR.
    var code: String {
        let recipient = Payment.field("00", bin) + Payment.field("01", account)
        let service = Payment.field("00", "A000000727") + Payment.field("01", recipient) + Payment.field("02", "QRIBFTTA")
        let payload = "000201010212" + Payment.field("38", service) + "5303704"
            + Payment.field("54", String(due)) + "5802VN"
            + Payment.field("62", Payment.field("08", memo)) + "6304"
        return payload + Payment.checksum(payload)
    }

    static func field(_ id: String, _ value: String) -> String {
        id + String(format: "%02d", value.utf8.count) + value
    }

    /// CRC-16/CCITT-FALSE.
    static func checksum(_ text: String) -> String {
        var crc: UInt16 = 0xFFFF
        for byte in text.utf8 {
            crc ^= UInt16(byte) << 8
            for _ in 0..<8 {
                crc = crc & 0x8000 != 0 ? (crc << 1) ^ 0x1021 : crc << 1
            }
        }
        return String(format: "%04X", Int(crc))
    }
}

// MARK: - Nội dung chuyển khoản

extension Payment {
    /// Bỏ dấu, viết hoa, chỉ giữ chữ, số và khoảng trắng.
    static func cleanMemo(_ text: String) -> String {
        let plain = String(String.UnicodeScalarView(
            text.decomposedStringWithCanonicalMapping.unicodeScalars.filter { !(0x300...0x36F).contains($0.value) }
        ))
        .replacingOccurrences(of: "đ", with: "D")
        .replacingOccurrences(of: "Đ", with: "D")
        .uppercased()
        return plain
            .split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
            .joined(separator: " ")
    }

    static func roomMemo(name: String, month: String, number: Int) -> String {
        let name = cleanMemo(name)
        let suffix = " T" + month.suffix(2) + month.prefix(4)
        let text = (name.hasPrefix("PHONG ") ? name : "PHONG " + name) + suffix
        if !name.isEmpty, text.count <= memoLimit { return text }
        if !name.isEmpty, name.count + suffix.count <= memoLimit { return name + suffix }
        let reference = "HD\(number)"
        let head = name.prefix(max(0, 24 - reference.count)).trimmingCharacters(in: .whitespaces)
        return (head + " " + reference).trimmingCharacters(in: .whitespaces)
    }

    static func memo(for bill: Bill) -> String {
        let memo = cleanMemo(bill.memo)
        // Bản cũ từng tự điền "điện thoại + tên phòng"; thay bằng mẫu mới.
        let oldDefault = cleanMemo([bill.room.phone, bill.room.name].filter { !$0.isEmpty }.joined(separator: " "))
        if !memo.isEmpty, memo.count <= memoLimit, bill.customMemo || memo != oldDefault { return memo }
        return roomMemo(name: bill.room.name, month: bill.m, number: bill.number)
    }
}

import Foundation

extension Bill {
    /// Tên phòng in trên hóa đơn, luôn có đúng một chữ "Phòng" ở đầu: "101", "phong 101" → "Phòng 101".
    static func printedRoom(_ name: String) -> String {
        let name = name.precomposedStringWithCanonicalMapping.trimmed
        let code = name.replacingOccurrences(of: "^ph[òo]ng(?:\\s*[:–-]\\s*|\\s+|(?=[0-9])|$)", with: "",
                                             options: [.regularExpression, .caseInsensitive]).trimmed
        return code.isEmpty ? "Phòng" : "Phòng \(code)"
    }

    /// Hóa đơn dạng chữ để gửi qua tin nhắn. Cũng dùng làm mô tả ảnh cho VoiceOver.
    func text(title: String, payment: Payment?) -> String {
        let cost = charges
        var lines = [
            title,
            "Hóa đơn tháng \(Day.display(m))",
            Bill.printedRoom(room.name),
            room.person,
            "Từ ngày \(Day.display(from)) đến ngày \(Day.display(to))",
            "Điện nước: \(Day.display(readFrom)) – \(Day.display(readTo))",
            "",
            "Tiền phòng: \(Money.cash(room.rent))",
            "Điện (\(room.e) → \(ne)): \(cost.electricUsed) × \(Money.cash(room.electric)) = \(Money.cash(cost.electric))",
            "Nước (\(room.w) → \(nw)): \(cost.waterUsed) × \(Money.cash(room.water)) = \(Money.cash(cost.water))",
            "Dịch vụ: \(Money.cash(room.fee))",
            "Tổng cộng: \(Money.cash(total))",
            "Đã trả: \(Money.cash(paid))",
            "Còn lại: \(Money.cash(due))",
        ]
        if let payment {
            lines += [
                "Ngân hàng: \(payment.bank)",
                "Số TK: \(payment.account)",
                "Chủ TK: \(payment.holder)",
                "Nội dung: \(payment.memo)",
            ]
        }
        return lines.joined(separator: "\n")
    }
}

import Foundation

enum Money {
    /// Giới hạn số nguyên an toàn của bản Android, giữ để hai bản đọc được dữ liệu của nhau.
    static let safeLimit = 9_007_199_254_740_991
    static let maxDigits = 11
    private static let cap = 1 << 60

    static func text(_ value: Int) -> String {
        (value < 0 ? "-" : "") + group(String(value.magnitude))
    }

    static func cash(_ value: Int) -> String { text(value) + " ₫" }

    static func group(_ digits: String) -> String {
        var result = ""
        for (index, character) in digits.enumerated() {
            if index > 0, (digits.count - index) % 3 == 0 { result.append(".") }
            result.append(character)
        }
        return result
    }

    /// Nhân và cộng có chặn trên, để số nhập quá lớn không làm app dừng đột ngột.
    static func times(_ a: Int, _ b: Int) -> Int {
        let (value, overflow) = a.multipliedReportingOverflow(by: b)
        return overflow ? cap : min(value, cap)
    }

    static func sum(_ values: [Int]) -> Int {
        values.reduce(0) { min($0 + $1, cap) }
    }

    static func isDigits(_ text: String) -> Bool {
        !text.isEmpty && text.utf8.allSatisfy { (48...57).contains($0) }
    }

    /// Đọc số tiền bằng chữ, dùng trên hóa đơn.
    static func words(_ value: Int) -> String {
        let digits = ["không", "một", "hai", "ba", "bốn", "năm", "sáu", "bảy", "tám", "chín"]
        let units = ["", "nghìn", "triệu", "tỷ", "nghìn tỷ", "triệu tỷ", "tỷ tỷ"]
        var parts: [String] = []
        var rest = value
        var index = 0
        while rest > 0 {
            let group = rest % 1000
            if group > 0 {
                let hundreds = group / 100, tens = group / 10 % 10, ones = group % 10
                var words: [String] = []
                if hundreds > 0 || rest >= 1000 { words += [digits[hundreds], "trăm"] }
                if tens > 1 {
                    words += [digits[tens], "mươi"]
                } else if tens == 1 {
                    words.append("mười")
                } else if !words.isEmpty, ones > 0 {
                    words.append("lẻ")
                }
                if ones > 0 {
                    words.append(ones == 5 && tens > 0 ? "lăm" : ones == 1 && tens > 1 ? "mốt" : digits[ones])
                }
                if index > 0 { words.append(units[min(index, units.count - 1)]) }
                parts.insert(words.joined(separator: " "), at: 0)
            }
            rest /= 1000
            index += 1
        }
        return (parts.isEmpty ? "không" : parts.joined(separator: " ")) + " đồng"
    }
}

/// Xử lý từng lần gõ, xóa, dán trong ô số và giữ đúng vị trí con trỏ.
enum NumberInput {
    static func edit(_ text: String, range: NSRange, with replacement: String,
                     grouped: Bool) -> (text: String, caret: Int)? {
        let old = Array(text)
        guard range.location >= 0, range.location + range.length <= old.count,
              let inserted = clean(replacement) else { return nil }
        var start = range.location
        // Xóa đúng dấu chấm thì xóa luôn chữ số đứng trước nó.
        if replacement.isEmpty, range.length == 1, old[start] == ".", start > 0 { start -= 1 }

        let left = String(old[..<start].filter { $0 != "." }) + inserted
        let right = String(old[(range.location + range.length)...].filter { $0 != "." })
        let all = left + right
        var digits = String(all.drop { $0 == "0" })
        if digits.isEmpty, !all.isEmpty { digits = "0" }
        guard digits.count <= Money.maxDigits else { return nil }

        let result = grouped ? Money.group(digits) : digits
        var remaining = max(0, left.count - (all.count - digits.count))
        var caret = 0
        for character in result {
            if remaining == 0 { break }
            if character != "." { remaining -= 1 }
            caret += 1
        }
        return (result, caret)
    }

    /// Nhận "1500000", "1.500.000", "1,500,000 ₫"; từ chối "1.5" vì dễ hiểu nhầm.
    private static func clean(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "₫đĐ")))
        if trimmed.isEmpty { return "" }
        let groups = trimmed.split(omittingEmptySubsequences: false) { ".,".contains($0) || $0.isWhitespace }.map(String.init)
        guard groups.allSatisfy(Money.isDigits) else { return nil }
        if groups.count > 1 {
            guard groups[0].count <= 3, groups.dropFirst().allSatisfy({ $0.count == 3 }) else { return nil }
        }
        return groups.joined()
    }
}

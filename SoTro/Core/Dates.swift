import Foundation

/// Kỳ hóa đơn. Lưu trong dữ liệu dưới dạng "yyyy-MM", giống bản Android.
struct Month: Hashable, Comparable {
    let year: Int
    let month: Int

    init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    /// Nhận "yyyy-MM" hoặc "yyyy-MM-dd".
    init?(_ key: String) {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count >= 2, parts[0].count == 4, parts[1].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]),
              year > 0, (1...12).contains(month) else { return nil }
        self.init(year: year, month: month)
    }

    init(containing date: Date) {
        let parts = Day.calendar.dateComponents([.year, .month], from: date)
        self.init(year: parts.year ?? 2000, month: parts.month ?? 1)
    }

    static var current: Month { Month(containing: Date()) }

    var key: String { String(format: "%04d-%02d", year, month) }
    var title: String { String(format: "%02d/%04d", month, year) }

    func adding(_ count: Int) -> Month {
        let index = year * 12 + month - 1 + count
        return Month(year: index / 12, month: index % 12 + 1)
    }

    var lastDay: Int {
        switch month {
        case 2: return (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    /// Ngày trong tháng; tháng ngắn hơn thì lấy ngày cuối tháng.
    func day(_ number: Int) -> String {
        key + String(format: "-%02d", min(max(number, 1), lastDay))
    }

    static func < (a: Month, b: Month) -> Bool {
        (a.year, a.month) < (b.year, b.month)
    }
}

/// Ngày lưu dưới dạng chuỗi "yyyy-MM-dd", so sánh được trực tiếp như chuỗi.
enum Day {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "vi_VN")
        calendar.timeZone = .current
        return calendar
    }

    static var today: String { iso(Date()) }

    static func iso(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func isValid(_ text: String) -> Bool {
        guard text.utf8.count == 10, let month = Month(text) else { return false }
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[2].count == 2, let day = Int(parts[2]) else { return false }
        return (1...month.lastDay).contains(day)
    }

    static func components(_ text: String, hour: Int = 12) -> DateComponents? {
        guard isValid(text), let month = Month(text), let day = Int(text.suffix(2)) else { return nil }
        return DateComponents(year: month.year, month: month.month, day: day, hour: hour, minute: 0)
    }

    static func date(_ text: String, hour: Int = 12) -> Date? {
        components(text, hour: hour).flatMap { calendar.date(from: $0) }
    }

    static func adding(_ count: Int, to text: String) -> String {
        guard let date = date(text), let moved = calendar.date(byAdding: .day, value: count, to: date) else { return text }
        return iso(moved)
    }

    /// Ngày cuối của một tháng thuê, tính cả ngày bắt đầu: 16/12 → 15/01, 31/01 → 28/02.
    static func rentEnd(from start: String) -> String {
        guard isValid(start), let month = Month(start), let day = Int(start.suffix(2)) else { return "" }
        return day == 1 ? month.day(31) : month.adding(1).day(day - 1)
    }

    /// "2026-12-31" → "31/12/2026"
    static func display(_ text: String) -> String {
        text.split(separator: "-").reversed().joined(separator: "/")
    }

    /// "2026-12-31" → "31/12"
    static func short(_ text: String) -> String {
        String(display(text).prefix(5))
    }

    /// Tên ngày ghi trong tháng; 31 nghĩa là cuối tháng.
    static func meterName(_ day: Int) -> String {
        day == 31 ? "Cuối tháng" : "Ngày \(day)"
    }
}

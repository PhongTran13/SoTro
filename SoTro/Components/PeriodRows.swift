import SwiftUI

/// Ngày ghi chỉ số cũ và mới.
struct ReadingDayRows: View {
    @Binding var dates: BillDates

    var body: some View {
        DayRow("Ngày ghi cũ", day: $dates.readFrom)
        DayRow("Ngày ghi mới", day: Binding(get: { dates.readTo }, set: { dates.setReadTo($0) }))
    }
}

/// Kỳ thuê: tự theo ngày ghi mới cho đến khi người dùng chọn khác.
struct PeriodRows: View {
    @Binding var dates: BillDates

    var body: some View {
        DayRow("Từ ngày", day: Binding(get: { dates.from }, set: { dates.setFrom($0) }))
        DayRow("Đến ngày", day: Binding(get: { dates.to }, set: { dates.setTo($0) }))
        if dates.isManual {
            Button("Dùng ngày ghi mới") { dates.followReadDay() }
        }
    }

    static func note(_ dates: BillDates) -> String {
        dates.isManual ? "Kỳ thuê tự chọn." : "Tiền phòng thu đầu kỳ, một tháng tính từ ngày ghi mới."
    }
}

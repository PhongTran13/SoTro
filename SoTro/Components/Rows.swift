import SwiftUI

/// Chuyển kỳ, dùng chung ở các tab theo tháng.
struct MonthBar: View {
    @Environment(Store.self) private var store

    var body: some View {
        Section { bar }.listSectionSpacing(4)
    }

    private var bar: some View {
        HStack {
            step("chevron.left", "Tháng trước", -1)
            Spacer()
            Menu {
                Button("Về tháng này") { store.month = .current }
            } label: {
                Text("Tháng \(store.month.title)")
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .frame(minHeight: 44)
            }
            Spacer()
            step("chevron.right", "Tháng sau", 1)
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
    }

    private func step(_ symbol: String, _ label: String, _ count: Int) -> some View {
        Button { store.month = store.month.adding(count) } label: {
            Image(systemName: symbol)
                .fontWeight(.semibold)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
    }
}

/// Thẻ tổng kết của kỳ trên nền xanh của Sổ Trọ.
struct SummaryCard: View {
    let title: String
    let amount: Int
    let progress: Double
    let left: (label: String, amount: Int)
    let right: (label: String, amount: Int)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline)
                Text(Money.cash(amount))
                    .font(.largeTitle.bold())
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .accessibilityElement(children: .combine)
            ProgressView(value: min(max(progress, 0), 1))
                .tint(.collected)
                .accessibilityLabel("Đã thu trên tổng hóa đơn")
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top) {
                    figure(left)
                    Spacer(minLength: 16)
                    figure(right, alignment: .trailing)
                }
                VStack(alignment: .leading, spacing: 10) {
                    figure(left)
                    figure(right)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.vertical, 10)
        .listRowBackground(Color.brand)
    }

    private func figure(_ item: (label: String, amount: Int), alignment: HorizontalAlignment = .leading) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(item.label).font(.footnote)
            Text(Money.cash(item.amount)).font(.headline).monospacedDigit()
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// Hai nội dung trái phải, tự xếp dọc khi cỡ chữ quá lớn.
struct SplitRow<Leading: View, Trailing: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) { leading; trailing }
        } else {
            HStack {
                leading
                Spacer(minLength: 12)
                trailing
            }
        }
    }
}

/// Phần bên phải của `SplitRow`: canh phải, và canh trái khi chữ quá lớn phải xuống dòng.
struct TrailingStack<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) { content }
    }
}

struct BillRow: View {
    let bill: Bill
    /// Hiện số đã thu thay cho số còn nợ.
    var receipt = false

    var body: some View {
        NavigationLink(value: bill.uid) {
            SplitRow {
                VStack(alignment: .leading, spacing: 2) {
                    Text(bill.room.name)
                    Text(bill.room.person).font(.subheadline).foregroundStyle(Color.secondary)
                }
            } trailing: {
                TrailingStack {
                    Text(Money.cash(receipt ? bill.paid : bill.due > 0 ? bill.due : bill.total)).monospacedDigit()
                    if receipt {
                        Text("Đã thu").font(.subheadline).foregroundStyle(Color.secondary)
                    } else {
                        StatusLabel(isOwing: bill.due > 0)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct StatusLabel: View {
    let isOwing: Bool

    var body: some View {
        Label(isOwing ? "Còn nợ" : "Đã thu đủ", systemImage: isOwing ? "clock" : "checkmark.circle.fill")
            .labelStyle(.compact)
            .font(.subheadline)
            .foregroundStyle(isOwing ? Color.owing : Color.accentColor)
    }
}

struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

extension LabelStyle where Self == CompactLabelStyle {
    static var compact: CompactLabelStyle { CompactLabelStyle() }
}

/// Lịch ghi điện nước sắp tới và trạng thái thông báo.
struct ScheduleRows: View {
    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var phase
    @State private var state = Reminders.State.on

    var body: some View {
        Button { router.sheet = .schedule } label: {
            SplitRow {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nhắc ghi điện nước").foregroundStyle(Color.primary)
                        Text("Trước 2 ngày, lúc 08:00").font(.subheadline).foregroundStyle(Color.secondary)
                    }
                } icon: {
                    Image(systemName: state == .on ? "bell.fill" : "bell.slash")
                }
            } trailing: {
                Text(stateName).font(.subheadline).foregroundStyle(needsAction ? Color.owing : Color.secondary)
            }
        }
        .task(id: TaskKey(phase: phase, enabled: store.book.reminders, sheet: router.sheet)) {
            state = await Reminders.state(for: store.book)
        }
        if let group = store.book.nextGroup(from: Day.today) {
            Button { router.dueToOpen = group.due } label: {
                SplitRow {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.roomNames).foregroundStyle(Color.primary)
                        Text(detail(group)).font(.subheadline).foregroundStyle(Color.secondary)
                    }
                } trailing: {
                    Text("Ghi số")
                }
            }
        }
    }

    private struct TaskKey: Equatable {
        let phase: ScenePhase
        let enabled: Bool
        let sheet: AppSheet?
    }

    private var needsAction: Bool { state == .notAsked || state == .denied }

    private var stateName: String {
        switch state {
        case .off: "Đang tắt"
        case .notAsked, .denied: "Cần cấp quyền"
        case .on: "Đã bật"
        }
    }

    private func detail(_ group: MeterGroup) -> String {
        let when = group.due == Day.today ? "Hôm nay" : "Lịch nhắc \(Day.short(group.remind))"
        return "Ngày ghi \(Day.short(group.due)) · \(when)"
    }
}

extension View {
    /// Mở chi tiết hóa đơn trong chồng điều hướng của từng tab.
    func billDestination() -> some View {
        navigationDestination(for: UUID.self) { BillScreen(uid: $0) }
    }
}

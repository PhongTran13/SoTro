import SwiftUI

struct OverviewScreen: View {
    @Environment(Store.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let book = store.book
        let bills = book.bills(in: store.month)
        let paid = Money.sum(bills.map(\.paid)), total = Money.sum(bills.map(\.total))
        let owing = bills.filter { $0.due > 0 }

        NavigationStack {
            List {
                MonthBar()
                Section {
                    SummaryCard(title: "Đã thu theo kỳ hóa đơn", amount: paid,
                                progress: total > 0 ? Double(paid) / Double(total) : 0,
                                left: ("Tổng hóa đơn", total), right: ("Còn phải thu", total - paid))
                }
                if book.rooms.isEmpty {
                    Section { start }
                } else {
                    Section { ScheduleRows() }
                    Section {
                        shortcut("\(book.occupied.count) phòng đang thuê", "\(book.rooms.count - book.occupied.count) phòng trống",
                                 symbol: "door.left.hand.closed", tab: .rooms)
                        shortcut("Ghi điện nước", "\(book.readyRooms(in: store.month).count) phòng chưa lập hóa đơn",
                                 symbol: "bolt.fill", tab: .meters)
                    }
                    Section("Cần thu trong kỳ") {
                        ForEach(owing) { BillRow(bill: $0) }
                        if owing.isEmpty {
                            Text("Không có hóa đơn còn nợ.").foregroundStyle(Color.secondary)
                        }
                    }
                }
            }
            .navigationTitle(book.title)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { SettingsScreen() } label: { Label("Cài đặt", systemImage: "gearshape") }
                }
            }
            .billDestination()
        }
    }

    private var start: some View {
        ContentUnavailableView {
            Label("Bắt đầu với một phòng", systemImage: "door.left.hand.closed")
        } description: {
            Text("Nhập giá thuê, khách và chỉ số ban đầu.")
        } actions: {
            Button("Thêm phòng đầu tiên") { router.sheet = .room(nil) }
                .buttonStyle(.borderedProminent)
                    .tint(.brand)
                .controlSize(.large)
        }
    }

    private func shortcut(_ title: String, _ detail: String, symbol: String, tab: AppTab) -> some View {
        Button { router.tab = tab } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Color.primary)
                    Text(detail).font(.subheadline).foregroundStyle(Color.secondary)
                }
            } icon: {
                Image(systemName: symbol)
            }
        }
    }
}

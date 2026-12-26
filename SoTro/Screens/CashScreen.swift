import SwiftUI

struct CashScreen: View {
    @Environment(Store.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let bills = store.book.bills(in: store.month)
        let costs = store.book.costs(in: store.month)
        let paid = Money.sum(bills.map(\.paid)), total = Money.sum(bills.map(\.total))
        let spent = Money.sum(costs.map(\.amount))
        let receipts = bills.filter { $0.paid > 0 }

        NavigationStack {
            List {
                MonthBar()
                Section {
                    SummaryCard(title: "Chênh lệch thu chi", amount: paid - spent,
                                progress: total > 0 ? Double(paid) / Double(total) : 0,
                                left: ("Đã thu", paid), right: ("Đã chi", spent))
                }
                Section("Khoản chi") {
                    ForEach(costs) { cost in
                        Button { router.sheet = .cost(cost.uid) } label: {
                            SplitRow { Text(cost.note) } trailing: { Text(Money.cash(cost.amount)).monospacedDigit() }
                                .foregroundStyle(Color.primary)
                        }
                    }
                    .onDelete { offsets in
                        let ids = Set(offsets.map { costs[$0].uid })
                        store.update { book in book.costs.removeAll { ids.contains($0.uid) } }
                    }
                    if costs.isEmpty {
                        Button("Ghi khoản chi đầu tiên của kỳ") { router.sheet = .cost(nil) }
                    }
                }
                Section {
                    ForEach(receipts) { BillRow(bill: $0, receipt: true) }
                    if receipts.isEmpty { Text("Chưa thu tiền trong kỳ.").foregroundStyle(Color.secondary) }
                } header: {
                    Text("Tiền đã thu")
                } footer: {
                    Text("Tiền thu được tính theo tháng ghi trên hóa đơn, kể cả khi khách thanh toán muộn.")
                }
            }
            .navigationTitle("Thu chi")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { router.sheet = .cost(nil) } label: { Label("Ghi chi", systemImage: "plus") }
                }
            }
            .billDestination()
        }
    }
}

struct CostForm: View {
    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @State private var note: String
    @State private var amount: Int?
    @State private var confirming = false
    private let cost: Cost?
    private let month: Month

    init(cost: Cost?, month: Month) {
        self.cost = cost
        self.month = cost.flatMap { Month($0.m) } ?? month
        _note = State(initialValue: cost?.note ?? "")
        _amount = State(initialValue: cost?.amount)
    }

    var body: some View {
        FormSheet(title: "Khoản chi \(month.title)", canSave: !note.trimmed.isEmpty && (amount ?? 0) > 0,
                  isDirty: note != (cost?.note ?? "") || amount != cost?.amount, save: save) {
            Section {
                TextRow("Nội dung", text: $note, prompt: "Sửa máy bơm")
                NumberRow("Số tiền", value: $amount, unit: "₫")
            }
            if let cost {
                Section {
                    Button("Xóa khoản chi", role: .destructive) { confirming = true }
                        .confirmationDialog("Xóa khoản chi này?", isPresented: $confirming, titleVisibility: .visible) {
                            Button("Xóa khoản chi", role: .destructive) {
                                if store.update({ book in book.costs.removeAll { $0.uid == cost.uid } }) { router.sheet = nil }
                            }
                            Button("Hủy", role: .cancel) {}
                        }
                }
            }
        }
    }

    private func save() throws -> Bool {
        guard let amount else { return false }
        var saved = cost ?? Cost(m: month.key, note: "", amount: 0)
        saved.note = note.trimmed
        saved.amount = amount
        return store.update { book in
            if let index = book.costs.firstIndex(where: { $0.uid == saved.uid }) {
                book.costs[index] = saved
            } else {
                book.costs.insert(saved, at: 0)
            }
        }
    }
}

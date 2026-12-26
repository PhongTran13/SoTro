import SwiftUI

struct BillsScreen: View {
    private enum Filter: String, CaseIterable { case all = "Tất cả", owing = "Còn nợ", paid = "Đã thu đủ" }

    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @State private var filter = Filter.all
    @State private var query = ""

    var body: some View {
        @Bindable var router = router
        let all = store.book.bills(in: store.month)
        let bills = all.filter { bill in
            (filter == .all || (bill.due > 0) == (filter == .owing)) && bill.room.matches(query)
        }
        NavigationStack(path: $router.billPath) {
            List {
                MonthBar()
                Section {
                    Picker("Lọc hóa đơn", selection: $filter) {
                        ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                Section {
                    ForEach(bills) { BillRow(bill: $0) }
                    if bills.isEmpty { empty(noBills: all.isEmpty) }
                }
            }
            .navigationTitle("Hóa đơn")
            .searchable(text: $query, prompt: "Tìm phòng, khách thuê, điện thoại")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { router.sheet = .bill } label: { Label("Lập hóa đơn", systemImage: "plus") }
                }
            }
            .billDestination()
        }
    }

    @ViewBuilder private func empty(noBills: Bool) -> some View {
        if noBills {
            ContentUnavailableView("Chưa có hóa đơn", systemImage: "doc.text",
                                   description: Text("Ghi điện nước rồi lập hóa đơn cho cả nhà trọ, hoặc bấm dấu cộng để lập từng phòng."))
        } else {
            ContentUnavailableView("Không có kết quả", systemImage: "magnifyingglass",
                                   description: Text("Kiểm tra bộ lọc hoặc từ khóa tìm kiếm."))
        }
    }
}

/// Lập hóa đơn mới cho một phòng, hoặc sửa hóa đơn đã lập.
struct BillForm: View {
    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @State private var roomID: Int?
    /// Hóa đơn gốc để điền sẵn: hóa đơn đang sửa hoặc bản nháp của phòng được chọn.
    @State private var base: Bill?
    @State private var dates = BillDates(readFrom: "", readTo: "")
    @State private var e: Int?
    @State private var ne: Int?
    @State private var w: Int?
    @State private var nw: Int?
    @State private var rent: Int?
    @State private var fee: Int?
    @State private var electric: Int?
    @State private var water: Int?
    @State private var note = ""
    @State private var memo = ""
    @State private var showsMore = false
    private let editing: Bill?

    init(editing: Bill?) {
        self.editing = editing
    }

    var body: some View {
        FormSheet(title: editing == nil ? "Lập hóa đơn" : "Sửa hóa đơn", canSave: result != nil, isDirty: true, save: save) {
            if let base {
                header(base)
                Section("Chỉ số") {
                    NumberRow("Điện cũ", value: $e, unit: "kWh", grouped: false)
                    NumberRow("Điện mới", value: $ne, unit: "kWh", grouped: false)
                    NumberRow("Nước cũ", value: $w, unit: "m³", grouped: false)
                    NumberRow("Nước mới", value: $nw, unit: "m³", grouped: false)
                    ReadingDayRows(dates: $dates)
                }
                Section {
                    NumberRow("Tiền phòng", value: $rent, unit: "₫")
                    NumberRow("Dịch vụ", value: $fee, unit: "₫")
                }
                Section {
                    PeriodRows(dates: $dates)
                } header: {
                    Text("Kỳ thuê")
                } footer: {
                    Text(PeriodRows.note(dates))
                }
                Section("Tổng") { preview }
                Section {
                    DisclosureGroup("Đơn giá, lời nhắn, chuyển khoản", isExpanded: $showsMore) {
                        NumberRow("Giá điện", value: $electric, unit: "₫/kWh")
                        NumberRow("Giá nước", value: $water, unit: "₫/m³")
                        TextRow("Lời nhắn", text: $note)
                        TextRow("Nội dung", text: $memo)
                    }
                } footer: {
                    if showsMore { Text("Nội dung chuyển khoản tối đa 25 ký tự, không dấu.") }
                }
            } else {
                ContentUnavailableView("Không có phòng để lập", systemImage: "doc.text", description: Text(
                    store.book.occupied.isEmpty
                        ? "Thêm phòng và tên khách thuê trước khi lập hóa đơn."
                        : "Đổi tháng, hoặc mở hóa đơn đã lập để sửa."
                ))
            }
        }
        .onAppear {
            guard base == nil else { return }
            if let editing {
                fill(editing)
            } else {
                roomID = store.book.readyRooms(in: store.month).first?.id
            }
        }
        .onChange(of: roomID) {
            guard editing == nil, let room = roomID.flatMap(store.book.room) else { return }
            fill(store.book.newBill(for: room, in: store.month, today: Day.today))
            let draft = store.book.draft(for: room, in: store.month)
            ne = Int(draft.ne)
            nw = Int(draft.nw)
        }
    }

    @ViewBuilder private func header(_ base: Bill) -> some View {
        if let editing {
            Section {
                LabeledContent(editing.room.name, value: editing.room.person)
                LabeledContent("Hóa đơn \(String(editing.number))", value: "Tháng \(Day.display(editing.m))")
            } footer: {
                if store.book.latestBill(of: editing.room.id)?.uid != editing.uid {
                    Text("Đã có hóa đơn sau kỳ này. Thay đổi chỉ áp dụng cho hóa đơn đang sửa.")
                }
            }
        } else {
            Section("Tháng \(store.month.title)") {
                Picker("Phòng", selection: $roomID) {
                    ForEach(store.book.readyRooms(in: store.month)) {
                        Text("\($0.name) • \($0.person)").tag(Int?.some($0.id))
                    }
                }
            }
        }
    }

    @ViewBuilder private var preview: some View {
        if let bill = result {
            if let problem = bill.problem {
                Label(problem.message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            } else {
                let cost = bill.charges
                LabeledContent("Điện, \(cost.electricUsed) kWh", value: Money.cash(cost.electric))
                LabeledContent("Nước, \(cost.waterUsed) m³", value: Money.cash(cost.water))
                LabeledContent("Tổng tiền") {
                    Text(Money.cash(cost.total)).font(.headline).foregroundStyle(Color.primary)
                }
                if bill.paid > 0 {
                    LabeledContent("Đã thu", value: Money.cash(bill.paid))
                    LabeledContent("Còn lại", value: Money.cash(cost.total - bill.paid))
                }
            }
        } else {
            Text("Nhập đủ chỉ số và tiền để xem tổng.").foregroundStyle(Color.secondary)
        }
    }

    private func fill(_ bill: Bill) {
        base = bill
        dates = bill.dates
        e = bill.room.e
        ne = bill.ne
        w = bill.room.w
        nw = bill.nw
        rent = bill.room.rent
        fee = bill.room.fee
        electric = bill.room.electric
        water = bill.room.water
        note = bill.note
        memo = Payment.memo(for: bill)
    }

    /// Hóa đơn theo nội dung đang nhập, hoặc nil khi còn ô trống.
    private var result: Bill? {
        guard var bill = base, let e, let ne, let w, let nw, let rent, let fee, let electric, let water else { return nil }
        bill.dates = dates
        bill.room.e = e
        bill.room.w = w
        bill.room.rent = rent
        bill.room.fee = fee
        bill.room.electric = electric
        bill.room.water = water
        bill.ne = ne
        bill.nw = nw
        bill.note = note.trimmed
        return bill
    }

    private func save() throws -> Bool {
        guard var bill = result, let base else { return false }
        if let problem = bill.problem { throw problem }
        if memo.trimmed != Payment.memo(for: base) { try bill.setMemo(memo.trimmed) }
        let final = bill
        if editing != nil {
            return try store.update { try $0.updateBill(final) }
        }
        let saved = try store.update { try $0.addBill(final) }
        if saved { router.show(bill: final.uid) }
        return saved
    }
}

/// Sửa riêng kỳ thuê in trên hóa đơn.
struct PeriodForm: View {
    @Environment(Store.self) private var store
    @State private var dates: BillDates
    private let bill: Bill

    init(bill: Bill) {
        self.bill = bill
        _dates = State(initialValue: bill.dates)
    }

    var body: some View {
        FormSheet(title: "Sửa kỳ thuê", isDirty: dates != bill.dates, save: save) {
            Section {
                LabeledContent("Ngày ghi điện nước mới", value: Day.display(bill.readTo))
                PeriodRows(dates: $dates)
            } footer: {
                Text("Chỉ đổi kỳ thuê trên hóa đơn này. Ngày ghi điện nước và số tiền vẫn giữ nguyên.")
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() throws -> Bool {
        let dates = dates
        return try store.update { try $0.setPeriod(dates, for: bill.uid) }
    }
}

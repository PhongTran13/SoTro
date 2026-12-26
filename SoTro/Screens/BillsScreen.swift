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

/// Lập hóa đơn cho một phòng.
struct BillForm: View {
    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @State private var roomID: Int?
    @State private var input = BillInput(from: "", to: "", readFrom: "", readTo: "", ne: 0, nw: 0, rent: 0, fee: 0, note: "", memo: "")
    @State private var ne: Int?
    @State private var nw: Int?
    @State private var rent: Int?
    @State private var fee: Int?

    private var room: Room? { roomID.flatMap(store.book.room) }

    var body: some View {
        let rooms = store.book.readyRooms(in: store.month)
        FormSheet(title: "Lập hóa đơn", canSave: isComplete, isDirty: isComplete, save: save) {
            if let room {
                Section {
                    Picker("Phòng", selection: $roomID) {
                        ForEach(rooms) { Text("\($0.name) • \($0.person)").tag(Int?.some($0.id)) }
                    }
                } header: {
                    Text("Tháng \(store.month.title)")
                }
                Section {
                    NumberRow("Điện mới", value: $ne, grouped: false)
                    NumberRow("Nước mới", value: $nw, grouped: false)
                } header: {
                    Text("Chỉ số")
                } footer: {
                    Text("Số cũ: điện \(String(room.e)), nước \(String(room.w)).")
                }
                Section {
                    NumberRow("Tiền phòng", value: $rent, unit: "₫")
                    NumberRow("Phí dịch vụ", value: $fee, unit: "₫")
                }
                Section { preview(room) }
                Section("Thời gian") {
                    DayRow("Thuê từ ngày", day: $input.from)
                    DayRow("Đến ngày", day: $input.to)
                    DayRow("Ngày ghi số cũ", day: $input.readFrom)
                    DayRow("Ngày chốt số mới", day: $input.readTo)
                }
                Section {
                    TextRow("Lời nhắn", text: $input.note)
                    TextRow("Chuyển khoản", text: $input.memo, prompt: defaultMemo(room))
                } footer: {
                    Text("Nội dung chuyển khoản tối đa 25 ký tự, không dấu.")
                }
            } else {
                ContentUnavailableView("Không có phòng để lập", systemImage: "doc.text", description: Text(
                    store.book.occupied.isEmpty
                        ? "Thêm phòng và tên khách thuê trước khi lập hóa đơn."
                        : "Các phòng đã có hóa đơn kỳ này. Kiểm tra danh sách hoặc đổi tháng."
                ))
            }
        }
        .onAppear { if roomID == nil { roomID = rooms.first?.id } }
        .onChange(of: roomID, initial: true) { fill() }
    }

    private var isComplete: Bool { room != nil && ne != nil && nw != nil && rent != nil && fee != nil }

    @ViewBuilder private func preview(_ room: Room) -> some View {
        if let ne, let nw, let rent, let fee {
            if ne < room.e || nw < room.w {
                Label("Nhập chỉ số mới từ mức cũ trở lên.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            } else {
                let cost = priced(room, rent, fee).charges(ne: ne, nw: nw)
                LabeledContent("Điện", value: Money.cash(cost.electric))
                LabeledContent("Nước", value: Money.cash(cost.water))
                LabeledContent("Tổng tiền") {
                    Text(Money.cash(cost.total)).font(.headline).foregroundStyle(.primary)
                }
            }
        } else {
            Text("Nhập đủ chỉ số và tiền để xem tổng.").foregroundStyle(Color.secondary)
        }
    }

    private func priced(_ room: Room, _ rent: Int, _ fee: Int) -> Room {
        var room = room
        room.rent = rent
        room.fee = fee
        return room
    }

    private func defaultMemo(_ room: Room) -> String {
        Payment.roomMemo(name: room.name, month: store.month.key, number: store.book.seq + 1)
    }

    private func fill() {
        guard let room else { return }
        let draft = store.book.draft(for: room, in: store.month)
        input = store.book.billInput(for: room, in: store.month)
        ne = Int(draft.ne)
        nw = Int(draft.nw)
        rent = room.rent
        fee = room.fee
    }

    private func save() throws -> Bool {
        guard let roomID, let ne, let nw, let rent, let fee else { return false }
        var input = input
        input.ne = ne
        input.nw = nw
        input.rent = rent
        input.fee = fee
        input.note = input.note.trimmed
        input.memo = input.memo.trimmed
        var created: Bill?
        let month = store.month
        let saved = try store.update {
            created = try $0.addBill(input, roomID: roomID, in: month, today: Day.today)
        }
        if saved, let created { router.show(bill: created.uid) }
        return saved
    }
}

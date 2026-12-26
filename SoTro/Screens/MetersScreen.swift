import SwiftUI

struct MetersScreen: View {
    private enum Kind { case electric, water }
    private struct Field: Hashable { let room: Int; let kind: Kind }

    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var focus: Field?

    var body: some View {
        let month = store.month
        let rooms = store.book.readyRooms(in: month)
        let done = store.book.bills(in: month)
        let ready = rooms.filter { if case .ready = store.book.reading(for: $0, in: month) { true } else { false } }.count

        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    MonthBar()
                    Section {
                        if rooms.isEmpty {
                            empty(hasBills: !done.isEmpty)
                        } else {
                            ProgressView(value: Double(ready), total: Double(rooms.count)) {
                                Text("\(ready)/\(rooms.count) phòng đủ số").font(.headline)
                            } currentValueLabel: {
                                Text("Số đang nhập được tự lưu nháp.")
                            }
                        }
                    }
                    ForEach(rooms) { room in
                        Section { card(room, in: month) }
                    }
                    if !done.isEmpty {
                        Section("Đã lập hóa đơn") { ForEach(done) { doneRow($0) } }
                    }
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: router.targetRoom, initial: true) { _, target in
                    guard let target else { return }
                    router.targetRoom = nil
                    // Chờ danh sách của kỳ mới hiện xong rồi mới cuộn.
                    Task {
                        try? await Task.sleep(for: .milliseconds(350))
                        withAnimation { proxy.scrollTo(Self.rowID(target), anchor: .center) }
                        focus = Field(room: target, kind: .electric)
                    }
                }
            }
            .navigationTitle("Điện nước")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { router.sheet = .schedule } label: { Label("Lịch ghi", systemImage: "bell") }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Button("Xong") { focus = nil }
                    Spacer()
                    Button("Tiếp") { focus = next(in: rooms) }.fontWeight(.semibold)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if ready > 0, focus == nil {
                    Button { router.sheet = .review } label: {
                        Text("Kiểm tra và lập hóa đơn (\(ready))").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.brand)
                    .controlSize(.large)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                }
            }
            .billDestination()
        }
    }

    // MARK: Một phòng

    private static func rowID(_ room: Int) -> String { "meter-\(room)" }

    @ViewBuilder private func card(_ room: Room, in month: Month) -> some View {
        let reading = store.book.reading(for: room, in: month)
        SplitRow {
            VStack(alignment: .leading, spacing: 2) {
                Text(room.name).font(.headline)
                Text(room.person).font(.subheadline).foregroundStyle(Color.secondary)
            }
        } trailing: {
            if case .ready = reading {
                Label("Đủ số", systemImage: "checkmark.circle.fill").labelStyle(.compact)
                    .font(.subheadline).foregroundStyle(Color.accentColor)
            } else {
                Label("Lịch \(Day.short(store.book.readingDay(room, in: month)))", systemImage: "calendar").labelStyle(.compact)
                    .font(.subheadline).foregroundStyle(Color.owing)
            }
        }
        .id(Self.rowID(room.id))
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        layout {
            input(room, .electric, month)
            input(room, .water, month)
        }
        DayRow("Ngày ghi mới", day: Binding(
            get: { store.book.actualReadingDay(room, in: month, today: Day.today) },
            set: { day in store.update { $0.record(room, in: month, today: Day.today) { $0.taken = day } } }
        ))
        .font(.subheadline)
        .accessibilityLabel("Ngày ghi mới \(room.name)")
        switch reading {
        case .missing:
            Text("\(Money.cash(room.electric))/kWh · \(Money.cash(room.water))/m³")
                .font(.subheadline).foregroundStyle(Color.secondary)
        case .invalid(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline).foregroundStyle(.red)
        case .ready(_, _, let cost):
            Text("\(cost.electricUsed) kWh · \(Money.cash(cost.electric))\n\(cost.waterUsed) m³ · \(Money.cash(cost.water))")
                .font(.subheadline).foregroundStyle(Color.secondary).monospacedDigit()
        }
    }

    private func input(_ room: Room, _ kind: Kind, _ month: Month) -> some View {
        let name = kind == .electric ? "Điện" : "Nước"
        let old = kind == .electric ? room.e : room.w
        let key: WritableKeyPath<Draft, String> = kind == .electric ? \.ne : \.nw
        return VStack(alignment: .leading, spacing: 6) {
            Text("\(name) · Cũ \(String(old))").font(.subheadline).foregroundStyle(Color.secondary)
            TextField("Số mới", text: Binding(
                get: { store.book.draft(for: room, in: month)[keyPath: key] },
                set: { value in
                    let text = String(value.trimmed.prefix(Money.maxDigits))
                    guard text != store.book.draft(for: room, in: month)[keyPath: key] else { return }
                    store.update { $0.record(room, in: month, today: Day.today) { $0[keyPath: key] = text } }
                }
            ))
            .keyboardType(.numberPad)
            .font(.title3.weight(.semibold))
            .monospacedDigit()
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 10))
            .focused($focus, equals: Field(room: room.id, kind: kind))
            .accessibilityLabel("\(name) \(room.name), số cũ \(old)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func next(in rooms: [Room]) -> Field? {
        let fields = rooms.flatMap { [Field(room: $0.id, kind: .electric), Field(room: $0.id, kind: .water)] }
        guard let focus, let index = fields.firstIndex(of: focus), index + 1 < fields.count else { return nil }
        return fields[index + 1]
    }

    // MARK: Phần còn lại

    private func doneRow(_ bill: Bill) -> some View {
        NavigationLink(value: bill.uid) {
            SplitRow {
                Text(bill.room.name)
            } trailing: {
                Text("\(bill.charges.electricUsed) kWh · \(bill.charges.waterUsed) m³")
                    .font(.subheadline).foregroundStyle(Color.secondary)
            }
        }
    }

    private func empty(hasBills: Bool) -> some View {
        ContentUnavailableView {
            Label(hasBills ? "Đã chốt xong kỳ này" : "Không có phòng cần ghi",
                  systemImage: hasBills ? "checkmark.circle" : "bolt.slash")
        } description: {
            Text("Bạn có thể đổi tháng hoặc xem danh sách phòng.")
        } actions: {
            Button("Xem phòng") { router.tab = .rooms }
        }
    }
}

/// Kiểm tra lần cuối rồi lập hóa đơn cho nhiều phòng một lượt.
struct ReviewForm: View {
    private struct Item: Identifiable {
        var bill: Bill
        var isChosen = true
        var id: UUID { bill.uid }
    }

    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @State private var items: [Item] = []
    @State private var skipped = 0

    private var chosen: [Bill] { items.filter(\.isChosen).map(\.bill) }

    var body: some View {
        FormSheet(title: "Kiểm tra hóa đơn", action: "Lập hóa đơn", canSave: !chosen.isEmpty, save: save) {
            ForEach($items) { $item in
                Section {
                    Toggle(isOn: $item.isChosen) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.bill.room.name)
                            Text(Money.cash(item.bill.charges.total)).monospacedDigit()
                            Text(summary(item.bill)).font(.subheadline).foregroundStyle(Color.secondary)
                        }
                    }
                    if item.isChosen {
                        DisclosureGroup("Sửa ngày ghi và kỳ thuê") {
                            ReadingDayRows(dates: $item.bill.dates)
                            PeriodRows(dates: $item.bill.dates)
                        }
                    }
                }
            }
            Section {
                LabeledContent("\(chosen.count) hóa đơn") {
                    Text(Money.cash(Money.sum(chosen.map(\.charges.total))))
                        .font(.headline).foregroundStyle(Color.primary).monospacedDigit()
                }
            } footer: {
                Text("Gồm tiền phòng, điện, nước và dịch vụ." + (skipped > 0 ? " Bỏ qua \(skipped) phòng thiếu hoặc sai số." : ""))
            }
        }
        .onAppear(perform: load)
    }

    private func summary(_ bill: Bill) -> String {
        "Thuê \(Day.display(bill.from)) – \(Day.display(bill.to))\nGhi \(Day.display(bill.readTo))"
    }

    private func load() {
        guard items.isEmpty else { return }
        let book = store.book, month = store.month
        let rooms = book.readyRooms(in: month)
        items = rooms.compactMap { room in
            guard case .ready = book.reading(for: room, in: month) else { return nil }
            return Item(bill: book.newBill(for: room, in: month, today: Day.today))
        }
        skipped = rooms.count - items.count
    }

    private func save() throws -> Bool {
        let bills = chosen
        for bill in bills {
            if let problem = bill.problem { throw InputError("\(bill.room.name): \(problem.message)") }
        }
        let saved = try store.update { book in
            for bill in bills {
                // Đánh số lại theo thứ tự các phòng được chọn.
                var bill = bill
                bill.number = book.seq + 1
                bill.memo = Payment.roomMemo(name: bill.room.name, month: bill.m, number: bill.number)
                try book.addBill(bill)
            }
        }
        if saved { router.tab = .bills; router.billPath = [] }
        return saved
    }
}

import SwiftUI

struct RoomsScreen: View {
    private enum Filter: String, CaseIterable { case all = "Tất cả", occupied = "Đang thuê", empty = "Trống" }

    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @State private var filter = Filter.all
    @State private var query = ""

    private var rooms: [Room] {
        store.book.rooms.filter { room in
            (filter == .all || room.isOccupied == (filter == .occupied)) && room.matches(query)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Lọc phòng", selection: $filter) {
                        ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                Section {
                    ForEach(rooms) { room in
                        Button { router.sheet = .room(room.id) } label: { row(room) }
                    }
                }
            }
            .overlay { if rooms.isEmpty { empty } }
            .navigationTitle("Phòng")
            .searchable(text: $query, prompt: "Tìm phòng, khách thuê, điện thoại")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { router.sheet = .room(nil) } label: { Label("Thêm phòng", systemImage: "plus") }
                }
            }
        }
    }

    private func row(_ room: Room) -> some View {
        SplitRow {
            VStack(alignment: .leading, spacing: 2) {
                Text(room.name).foregroundStyle(Color.primary)
                Text(room.isOccupied ? room.person : "Phòng trống").font(.subheadline).foregroundStyle(Color.secondary)
            }
        } trailing: {
            VStack(alignment: .trailing, spacing: 2) {
                Text(Money.cash(room.rent)).monospacedDigit().foregroundStyle(Color.primary)
                Text("mỗi tháng").font(.subheadline).foregroundStyle(Color.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var empty: some View {
        if store.book.rooms.isEmpty {
            ContentUnavailableView {
                Label("Chưa có phòng", systemImage: "door.left.hand.closed")
            } description: {
                Text("Nhập giá thuê, khách và chỉ số ban đầu.")
            } actions: {
                Button("Thêm phòng") { router.sheet = .room(nil) }.buttonStyle(.borderedProminent)
            }
        } else {
            ContentUnavailableView("Không có kết quả", systemImage: "magnifyingglass",
                                   description: Text("Kiểm tra bộ lọc hoặc từ khóa tìm kiếm."))
        }
    }
}

extension Room {
    func matches(_ query: String) -> Bool {
        let query = query.trimmed
        return query.isEmpty || [name, person, phone].joined(separator: " ").localizedStandardContains(query)
    }
}

struct RoomForm: View {
    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @State private var room: Room
    @State private var rent: Int?
    @State private var electric: Int?
    @State private var water: Int?
    @State private var e: Int?
    @State private var w: Int?
    @State private var deposit: Int?
    @State private var fee: Int?
    @State private var confirming = false
    @State private var showsMore = false
    private let original: Room
    private let isNew: Bool

    init(room existing: Room?, book: Book) {
        // Mã phòng theo mili giây, giống bản Android.
        let room = existing ?? book.newRoom(id: Int(Date().timeIntervalSince1970 * 1000))
        original = room
        isNew = existing == nil
        _room = State(initialValue: room)
        _rent = State(initialValue: existing?.rent)
        _electric = State(initialValue: room.electric)
        _water = State(initialValue: room.water)
        _e = State(initialValue: room.e)
        _w = State(initialValue: room.w)
        _deposit = State(initialValue: room.deposit)
        _fee = State(initialValue: room.fee)
    }

    private var result: Room {
        var result = room
        result.name = room.name.trimmed
        result.person = room.person.trimmed
        result.phone = room.phone.trimmed
        result.address = room.address.trimmed
        result.rent = rent ?? 0
        result.electric = electric ?? 0
        result.water = water ?? 0
        result.e = e ?? 0
        result.w = w ?? 0
        result.deposit = deposit ?? 0
        result.fee = fee ?? 0
        return result
    }

    var body: some View {
        FormSheet(title: isNew ? "Thêm phòng" : "Thông tin phòng",
                  canSave: !room.name.trimmed.isEmpty && rent != nil, isDirty: result != original, save: save) {
            Section {
                TextRow("Tên phòng", text: $room.name, prompt: "Phòng 101")
                NumberRow("Giá thuê mỗi tháng", value: $rent, unit: "₫")
            }
            Section {
                TextRow("Tên khách", text: $room.person).textContentType(.name)
                TextRow("Điện thoại", text: $room.phone).keyboardType(.phonePad)
            } footer: {
                Text("Để trống tên khách nếu phòng chưa thuê.")
            }
            Section("Điện nước") {
                NumberRow("Giá điện", value: $electric, unit: "₫/kWh")
                NumberRow("Giá nước", value: $water, unit: "₫/m³")
                NumberRow("Chỉ số điện cũ", value: $e, grouped: false)
                NumberRow("Chỉ số nước cũ", value: $w, grouped: false)
                MeterDayPicker(title: "Ngày ghi", day: $room.meterDay, inherits: true)
            }
            Section {
                DisclosureGroup("Cọc, dịch vụ và hợp đồng", isExpanded: $showsMore) {
                    NumberRow("Tiền cọc", value: $deposit, unit: "₫")
                    NumberRow("Dịch vụ mỗi tháng", value: $fee, unit: "₫")
                    OptionalDayRow("Ngày vào", day: $room.start)
                    OptionalDayRow("Hết hợp đồng", day: $room.end)
                    TextRow("Địa chỉ riêng", text: $room.address, prompt: "Nếu khác nhà trọ")
                }
            }
            if !isNew { Section { removal } }
        }
    }

    private var removal: some View {
        Button(original.isOccupied ? "Trả phòng" : "Xóa phòng", role: .destructive) { confirming = true }
            .confirmationDialog(
                original.isOccupied
                    ? "Xóa thông tin khách và tiền cọc của phòng? Hóa đơn cũ vẫn được giữ."
                    : "Xóa phòng trống này? Hóa đơn cũ vẫn được giữ.",
                isPresented: $confirming, titleVisibility: .visible
            ) {
                Button(original.isOccupied ? "Trả phòng" : "Xóa phòng", role: .destructive) {
                    let saved = store.update { original.isOccupied ? $0.vacate(original.id) : $0.removeRoom(original.id) }
                    if saved { router.sheet = nil }
                }
                Button("Hủy", role: .cancel) {}
            }
    }

    private func save() throws -> Bool {
        let room = result
        if let problem = store.book.check(room) { throw problem }
        let isFirstTenant = store.book.occupied.isEmpty && room.isOccupied
        guard store.update({ $0.put(room) }) else { return false }
        // Khách đầu tiên: mời đặt lịch ghi điện nước ngay.
        if isFirstTenant, store.book.reminders { router.nextSheet = .schedule }
        return true
    }
}

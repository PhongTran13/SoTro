import Foundation

/// Lỗi nhập liệu có thể hiện thẳng cho người dùng.
struct InputError: Error, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
}

enum Reading: Equatable {
    case missing
    case invalid(String)
    case ready(ne: Int, nw: Int, charges: Charges)
}

/// Các phòng có cùng ngày ghi điện nước.
struct MeterGroup: Equatable {
    var due: String
    var rooms: [Room]
    /// Nhắc trước hai ngày.
    var remind: String { Day.adding(-2, to: due) }
    var roomNames: String { rooms.map(\.name).joined(separator: ", ") }
}

struct BillInput {
    var from: String
    var to: String
    var readFrom: String
    var readTo: String
    var ne: Int
    var nw: Int
    var rent: Int
    var fee: Int
    var note: String
    /// Để trống thì dùng nội dung mặc định theo tên phòng và kỳ.
    var memo: String
}

// MARK: - Tra cứu

extension Book {
    var occupied: [Room] { rooms.filter(\.isOccupied) }

    func room(_ id: Int) -> Room? { rooms.first { $0.id == id } }
    func bill(_ uid: UUID) -> Bill? { bills.first { $0.uid == uid } }
    func bills(in month: Month) -> [Bill] { bills.filter { $0.m == month.key } }
    func costs(in month: Month) -> [Cost] { costs.filter { $0.m == month.key } }
    func latestBill(of roomID: Int) -> Bill? { bills.first { $0.room.id == roomID } }

    func meterDay(of room: Room) -> Int {
        room.meterDay > 0 ? room.meterDay : meterDay > 0 ? meterDay : 31
    }

    func readingDay(_ room: Room, in month: Month) -> String {
        month.day(meterDay(of: room))
    }

    /// Phòng có khách, chưa có hóa đơn kỳ này và chưa chốt kỳ sau.
    func readyRooms(in month: Month) -> [Room] {
        let billed = Set(bills(in: month).map(\.room.id))
        return occupied
            .filter { room in
                !billed.contains(room.id) && (latestBill(of: room.id)?.m ?? "") <= month.key
            }
            .enumerated()
            .sorted { a, b in
                (meterDay(of: a.element), a.offset) < (meterDay(of: b.element), b.offset)
            }
            .map(\.element)
    }
}

// MARK: - Ghi chỉ số

extension Book {
    static func draftKey(_ roomID: Int, _ month: Month) -> String { "\(month.key)_\(roomID)" }

    /// Nháp chỉ còn hiệu lực khi khách và chỉ số cũ chưa đổi.
    func draft(for room: Room, in month: Month) -> Draft {
        guard let draft = drafts[Book.draftKey(room.id, month)],
              draft.e == room.e, draft.w == room.w, draft.person == room.person else {
            return Draft(person: room.person, e: room.e, w: room.w)
        }
        return draft
    }

    mutating func record(_ room: Room, in month: Month, today: String, _ change: (inout Draft) -> Void) {
        var draft = self.draft(for: room, in: month)
        change(&draft)
        draft.taken = today
        drafts[Book.draftKey(room.id, month)] = draft
    }

    mutating func clearDrafts(of roomID: Int) {
        drafts = drafts.filter { !$0.key.hasSuffix("_\(roomID)") }
    }

    private static func meterNumber(_ text: String) -> Int? {
        text.count <= Money.maxDigits && Money.isDigits(text) ? Int(text) : nil
    }

    func reading(for room: Room, in month: Month) -> Reading {
        let draft = self.draft(for: room, in: month)
        let ne = Book.meterNumber(draft.ne), nw = Book.meterNumber(draft.nw)
        let badElectric = !draft.ne.isEmpty && (ne ?? -1) < room.e
        let badWater = !draft.nw.isEmpty && (nw ?? -1) < room.w
        if badElectric || badWater {
            return .invalid("Số mới phải là số nguyên và không nhỏ hơn số cũ.")
        }
        guard let ne, let nw else { return .missing }
        let charges = room.charges(ne: ne, nw: nw)
        guard (1...Money.safeLimit).contains(charges.total) else {
            return .invalid("Kiểm tra đơn giá và tổng tiền.")
        }
        return .ready(ne: ne, nw: nw, charges: charges)
    }

    private func isRecorded(_ room: Room, in month: Month) -> Bool {
        let draft = self.draft(for: room, in: month)
        guard let ne = Book.meterNumber(draft.ne), let nw = Book.meterNumber(draft.nw) else { return false }
        return ne >= room.e && nw >= room.w
    }

    /// Phòng đầu tiên còn thiếu số trong ngày ghi `due`.
    func firstUnrecorded(due: String) -> Room? {
        guard let month = Month(due) else { return nil }
        return readyRooms(in: month).first { readingDay($0, in: month) == due && !isRecorded($0, in: month) }
    }
}

// MARK: - Lịch ghi

extension Book {
    /// Các ngày ghi sắp tới, tính từ `today`, bỏ qua phòng đã ghi hoặc đã lập hóa đơn.
    func upcomingGroups(from today: String, months: Int = 12) -> [MeterGroup] {
        guard let thisMonth = Month(today) else { return [] }
        var groups: [String: [Room]] = [:]
        for room in occupied where !room.person.trimmingCharacters(in: .whitespaces).isEmpty {
            var first = thisMonth
            if let start = Month(room.start), start > first { first = start }
            let lastBilled = latestBill(of: room.id).flatMap { Month($0.m) }
            if let lastBilled, lastBilled > first { first = lastBilled }
            for offset in 0..<(months + drafts.count) {
                let month = first.adding(offset)
                let due = readingDay(room, in: month)
                if !room.end.isEmpty, room.end < due { break }
                if due < today || (!room.start.isEmpty && room.start > due) { continue }
                if let lastBilled, lastBilled >= month { continue }
                if isRecorded(room, in: month) { continue }
                groups[due, default: []].append(room)
            }
        }
        return groups.map { MeterGroup(due: $0.key, rooms: $0.value) }.sorted { $0.due < $1.due }
    }

    func nextGroup(from today: String) -> MeterGroup? {
        upcomingGroups(from: today).first
    }
}

// MARK: - Phòng

extension Book {
    /// Phòng mới lấy đơn giá điện nước của phòng thêm gần nhất.
    func newRoom(id: Int) -> Room {
        Room(id: id, electric: rooms.last?.electric ?? 0, water: rooms.last?.water ?? 0)
    }

    func check(_ room: Room) -> InputError? {
        let sameName = rooms.contains { $0.id != room.id && $0.name.lowercased() == room.name.lowercased() }
        if room.name.isEmpty || sameName {
            return InputError("Tên phòng bị trống hoặc đã tồn tại.")
        }
        if !room.start.isEmpty, !room.end.isEmpty, room.start > room.end {
            return InputError("Ngày kết thúc phải sau ngày vào.")
        }
        if room.person.isEmpty, !room.phone.isEmpty || room.deposit > 0 || !room.start.isEmpty || !room.end.isEmpty {
            return InputError("Vui lòng nhập tên khách hoặc xóa thông tin thuê.")
        }
        return nil
    }

    mutating func put(_ room: Room) {
        guard let index = rooms.firstIndex(where: { $0.id == room.id }) else {
            rooms.append(room)
            return
        }
        if rooms[index].person != room.person { clearDrafts(of: room.id) }
        rooms[index] = room
    }

    mutating func vacate(_ roomID: Int) {
        guard let index = rooms.firstIndex(where: { $0.id == roomID }) else { return }
        clearDrafts(of: roomID)
        rooms[index].person = ""
        rooms[index].phone = ""
        rooms[index].deposit = 0
        rooms[index].start = ""
        rooms[index].end = ""
    }

    mutating func removeRoom(_ roomID: Int) {
        clearDrafts(of: roomID)
        rooms.removeAll { $0.id == roomID }
    }
}

// MARK: - Hóa đơn

extension Book {
    /// Giá trị điền sẵn cho hóa đơn của một phòng.
    func billInput(for room: Room, in month: Month) -> BillInput {
        let draft = self.draft(for: room, in: month)
        let lastRead = latestBill(of: room.id)?.readTo ?? ""
        return BillInput(
            from: month.day(1),
            to: month.day(31),
            readFrom: lastRead.isEmpty ? readingDay(room, in: month.adding(-1)) : lastRead,
            readTo: draft.taken.isEmpty ? readingDay(room, in: month) : draft.taken,
            ne: Book.meterNumber(draft.ne) ?? room.e,
            nw: Book.meterNumber(draft.nw) ?? room.w,
            rent: room.rent,
            fee: room.fee,
            note: info.note,
            memo: ""
        )
    }

    /// Kiểm tra, tạo hóa đơn và chuyển chỉ số mới thành chỉ số cũ của phòng.
    @discardableResult
    mutating func addBill(_ input: BillInput, roomID: Int, in month: Month, today: String) throws -> Bill {
        guard let index = rooms.firstIndex(where: { $0.id == roomID }),
              readyRooms(in: month).contains(where: { $0.id == roomID }) else {
            throw InputError("Phòng đã có hóa đơn kỳ này.")
        }
        guard input.from <= input.to, input.readFrom <= input.readTo else {
            throw InputError("Ngày kết thúc không được trước ngày bắt đầu.")
        }
        let number = seq + 1
        let memo = Payment.cleanMemo(input.memo)
        if !input.memo.isEmpty, !(1...Payment.memoLimit).contains(memo.count) {
            throw InputError("Nội dung chuyển khoản cần từ 1 đến 25 ký tự sau khi bỏ dấu.")
        }
        guard input.ne >= rooms[index].e, input.nw >= rooms[index].w else {
            throw InputError("Chỉ số mới phải lớn hơn hoặc bằng chỉ số cũ.")
        }
        var room = rooms[index]
        room.rent = input.rent
        room.fee = input.fee
        let total = room.charges(ne: input.ne, nw: input.nw).total
        guard (1...Money.safeLimit).contains(total) else {
            throw InputError("Kiểm tra lại tổng tiền.")
        }
        var billInfo = info
        billInfo.title = title
        let bill = Bill(
            room: room, m: month.key, ne: input.ne, nw: input.nw, total: total,
            from: input.from, to: input.to, readFrom: input.readFrom, readTo: input.readTo,
            created: today, number: number, note: input.note,
            memo: memo.isEmpty ? Payment.roomMemo(name: room.name, month: month.key, number: number) : memo,
            customMemo: !memo.isEmpty, info: billInfo
        )
        seq = number
        rooms[index].e = input.ne
        rooms[index].w = input.nw
        bills.insert(bill, at: 0)
        drafts[Book.draftKey(roomID, month)] = nil
        return bill
    }

    /// Chỉ hủy được hóa đơn mới nhất của phòng và chưa thu tiền.
    func canCancel(_ bill: Bill) -> Bool {
        bill.paid == 0 && latestBill(of: bill.room.id)?.uid == bill.uid
    }

    mutating func cancelBill(_ uid: UUID) {
        guard let bill = self.bill(uid), canCancel(bill) else { return }
        if let index = rooms.firstIndex(where: { $0.id == bill.room.id }),
           rooms[index].e == bill.ne, rooms[index].w == bill.nw {
            rooms[index].e = bill.room.e
            rooms[index].w = bill.room.w
        }
        bills.removeAll { $0.uid == uid }
    }

    mutating func setPaid(_ amount: Int, for uid: UUID) {
        guard let index = bills.firstIndex(where: { $0.uid == uid }),
              (0...bills[index].total).contains(amount) else { return }
        bills[index].paid = amount
    }

    mutating func setMemo(_ memo: String, for uid: UUID) {
        guard let index = bills.firstIndex(where: { $0.uid == uid }) else { return }
        bills[index].memo = memo
        bills[index].customMemo = true
    }
}

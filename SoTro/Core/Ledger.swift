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

// MARK: - Tra cứu

extension Book {
    var occupied: [Room] { rooms.filter(\.isOccupied) }

    func room(_ id: Int) -> Room? { rooms.first { $0.id == id } }
    func bill(_ uid: UUID) -> Bill? { bills.first { $0.uid == uid } }
    func bills(in month: Month) -> [Bill] { bills.filter { $0.m == month.key } }
    func costs(in month: Month) -> [Cost] { costs.filter { $0.m == month.key } }
    func latestBill(of roomID: Int) -> Bill? { bills.first { $0.room.id == roomID } }

    func meterDay(of room: Room) -> Int {
        room.meterDay > 0 ? room.meterDay : meterDay > 0 ? meterDay : Book.defaultMeterDay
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

    /// Ngày ghi mới: ngày đã chọn, nếu chưa có thì hôm nay (khi đang trong kỳ) hoặc ngày theo lịch.
    func actualReadingDay(_ room: Room, in month: Month, today: String) -> String {
        let taken = draft(for: room, in: month).taken
        if !taken.isEmpty { return taken }
        return Month(today) == month ? today : readingDay(room, in: month)
    }

    mutating func record(_ room: Room, in month: Month, today: String, _ change: (inout Draft) -> Void) {
        var draft = self.draft(for: room, in: month)
        draft.taken = actualReadingDay(room, in: month, today: today)
        change(&draft)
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

extension Bill {
    /// Lý do chưa lưu được hóa đơn, hoặc nil nếu hợp lệ.
    var problem: InputError? {
        guard Day.isValid(readFrom), Day.isValid(readTo), readFrom <= readTo else {
            return InputError("Ngày ghi mới phải từ ngày ghi cũ trở đi.")
        }
        guard Day.isValid(from), Day.isValid(to), from <= to else {
            return InputError("Ngày kết thúc kỳ thuê phải bằng hoặc sau ngày bắt đầu.")
        }
        guard ne >= room.e, nw >= room.w else {
            return InputError("Chỉ số mới không được nhỏ hơn chỉ số cũ.")
        }
        let total = charges.total
        guard (1...Money.safeLimit).contains(total) else {
            return InputError("Tổng tiền phải lớn hơn 0 và nằm trong giới hạn.")
        }
        guard total >= paid else {
            return InputError("Tổng mới thấp hơn số tiền đã thu. Hãy kiểm tra khoản thanh toán trước khi sửa.")
        }
        return nil
    }

    /// Đổi nội dung chuyển khoản; để trống thì quay về mẫu theo tên phòng và kỳ.
    mutating func setMemo(_ text: String) throws {
        let clean = Payment.cleanMemo(text)
        if !text.isEmpty, !(1...Payment.memoLimit).contains(clean.count) {
            throw InputError("Nội dung chuyển khoản cần từ 1 đến 25 ký tự sau khi bỏ dấu.")
        }
        memo = clean.isEmpty ? Payment.roomMemo(name: room.name, month: m, number: number) : clean
        customMemo = true
    }
}

extension Book {
    /// Hóa đơn điền sẵn từ phòng và số nháp, chưa lưu.
    func newBill(for room: Room, in month: Month, today: String) -> Bill {
        let draft = self.draft(for: room, in: month)
        let lastRead = latestBill(of: room.id)?.readTo ?? ""
        var billInfo = info
        billInfo.title = title
        var bill = Bill(
            room: room, m: month.key,
            ne: Book.meterNumber(draft.ne) ?? room.e, nw: Book.meterNumber(draft.nw) ?? room.w, total: 0,
            created: today, number: seq + 1, note: info.note,
            memo: Payment.roomMemo(name: room.name, month: month.key, number: seq + 1), info: billInfo
        )
        bill.dates = BillDates(
            readFrom: lastRead.isEmpty ? readingDay(room, in: month.adding(-1)) : lastRead,
            readTo: actualReadingDay(room, in: month, today: today)
        )
        return bill
    }

    /// Lưu hóa đơn mới và chuyển chỉ số mới thành chỉ số cũ của phòng.
    mutating func addBill(_ new: Bill) throws {
        guard let month = Month(new.m), let index = rooms.firstIndex(where: { $0.id == new.room.id }),
              readyRooms(in: month).contains(where: { $0.id == new.room.id }) else {
            throw InputError("Phòng đã có hóa đơn kỳ này.")
        }
        if let problem = new.problem { throw problem }
        var bill = new
        bill.total = bill.charges.total
        seq = bill.number
        rooms[index].e = bill.ne
        rooms[index].w = bill.nw
        bills.insert(bill, at: 0)
        drafts[Book.draftKey(bill.room.id, month)] = nil
    }

    /// Lưu hóa đơn đã sửa; chỉ số của phòng đi theo nếu đây là hóa đơn mới nhất.
    mutating func updateBill(_ edited: Bill) throws {
        guard let index = bills.firstIndex(where: { $0.uid == edited.uid }) else {
            throw InputError("Vui lòng mở lại hóa đơn.")
        }
        if let problem = edited.problem { throw problem }
        moveMeters(of: bills[index], e: edited.ne, w: edited.nw)
        bills[index] = edited
        bills[index].total = edited.charges.total
    }

    /// Chỉ đổi kỳ thuê in trên hóa đơn, không động tới chỉ số và số tiền.
    mutating func setPeriod(_ dates: BillDates, for uid: UUID) throws {
        guard Day.isValid(dates.from), Day.isValid(dates.to), dates.from <= dates.to else {
            throw InputError("Đến ngày phải bằng hoặc sau Từ ngày.")
        }
        guard let index = bills.firstIndex(where: { $0.uid == uid }) else { return }
        bills[index].from = dates.from
        bills[index].to = dates.to
        bills[index].manualPeriod = dates.isManual
    }

    /// Phòng còn đang dùng đúng chỉ số mà hóa đơn này đã chốt.
    func linkedRoom(of bill: Bill) -> Room? {
        guard latestBill(of: bill.room.id)?.uid == bill.uid else { return nil }
        return rooms.first {
            $0.id == bill.room.id && $0.person == bill.room.person && $0.e == bill.ne && $0.w == bill.nw
        }
    }

    mutating func removeBill(_ uid: UUID) {
        guard let bill = self.bill(uid) else { return }
        moveMeters(of: bill, e: bill.room.e, w: bill.room.w)
        bills.removeAll { $0.uid == uid }
    }

    /// Đổi chỉ số cũ của phòng, kèm các số nháp của kỳ sau để không bị mất.
    private mutating func moveMeters(of bill: Bill, e: Int, w: Int) {
        guard let room = linkedRoom(of: bill), let index = rooms.firstIndex(where: { $0.id == room.id }) else { return }
        for (key, draft) in drafts where key.hasSuffix("_\(room.id)") && String(key.prefix(7)) > bill.m
            && draft.person == bill.room.person && draft.e == bill.ne && draft.w == bill.nw {
            drafts[key]?.e = e
            drafts[key]?.w = w
        }
        rooms[index].e = e
        rooms[index].w = w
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

import Foundation

// Tên khóa JSON giữ nguyên theo bản Android để tệp sao lưu dùng được ở cả hai máy.

struct Room: Codable, Identifiable, Equatable {
    var id: Int
    var name = ""
    var person = ""
    var phone = ""
    var rent = 0
    /// Đơn giá điện và nước.
    var electric = 0
    var water = 0
    var fee = 0
    var deposit = 0
    /// Chỉ số cũ của điện (e) và nước (w).
    var e = 0
    var w = 0
    var start = ""
    var end = ""
    var address = ""
    /// 0 nghĩa là theo lịch chung.
    var meterDay = 0

    var isOccupied: Bool { !person.isEmpty }
}

extension Room {
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decode(Int.self, forKey: .id)
        name = try box.decode(String.self, forKey: .name)
        person = try box.decode(String.self, forKey: .person)
        phone = try box.decode(String.self, forKey: .phone)
        rent = try box.decode(Int.self, forKey: .rent)
        electric = try box.decode(Int.self, forKey: .electric)
        water = try box.decode(Int.self, forKey: .water)
        fee = try box.decode(Int.self, forKey: .fee)
        deposit = try box.decode(Int.self, forKey: .deposit)
        e = try box.decode(Int.self, forKey: .e)
        w = try box.decode(Int.self, forKey: .w)
        start = try box.decodeIfPresent(String.self, forKey: .start) ?? ""
        end = try box.decodeIfPresent(String.self, forKey: .end) ?? ""
        address = try box.decodeIfPresent(String.self, forKey: .address) ?? ""
        meterDay = try box.decodeIfPresent(Int.self, forKey: .meterDay) ?? 0
    }
}

/// Thông tin in trên hóa đơn và tài khoản nhận tiền.
struct Info: Codable, Equatable {
    var title = ""
    var address = ""
    var site = ""
    var tel = ""
    var owner = ""
    var method = ""
    var note = ""
    var bin = ""
    var bank = ""
    var account = ""
    var holder = ""
    var qrEnabled = false

    static let defaultMethod = "Tiền mặt hoặc chuyển khoản"
}

extension Info {
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) throws -> String { try box.decodeIfPresent(String.self, forKey: key) ?? "" }
        title = try text(.title)
        address = try text(.address)
        site = try text(.site)
        tel = try text(.tel)
        owner = try text(.owner)
        method = try text(.method)
        note = try text(.note)
        bin = try text(.bin)
        bank = try text(.bank)
        account = try text(.account)
        holder = try text(.holder)
        qrEnabled = try box.decodeIfPresent(Bool.self, forKey: .qrEnabled) ?? false
    }
}

/// Tiền của một kỳ, tính từ chỉ số mới.
struct Charges: Equatable {
    var rent: Int
    var fee: Int
    var electricUsed: Int
    var waterUsed: Int
    var electric: Int
    var water: Int

    var total: Int { Money.sum([rent, fee, electric, water]) }
}

extension Room {
    func charges(ne: Int, nw: Int) -> Charges {
        Charges(rent: rent, fee: fee, electricUsed: ne - e, waterUsed: nw - w,
                electric: Money.times(ne - e, electric), water: Money.times(nw - w, water))
    }
}

/// Hóa đơn giữ bản sao thông tin phòng tại lúc lập, nên phòng đổi giá không ảnh hưởng hóa đơn cũ.
struct Bill: Identifiable, Equatable {
    var uid = UUID()
    var room: Room
    /// Kỳ "yyyy-MM".
    var m: String
    var ne: Int
    var nw: Int
    var total: Int
    var paid = 0
    var from = ""
    var to = ""
    var readFrom = ""
    var readTo = ""
    var created = ""
    var number = 0
    var note = ""
    var memo = ""
    var customMemo = false
    /// Kỳ thuê do người dùng tự chọn, không theo ngày ghi mới.
    var manualPeriod = false
    var info = Info()

    var id: UUID { uid }
    var due: Int { total - paid }

    var dates: BillDates {
        get { BillDates(self) }
        set {
            readFrom = newValue.readFrom
            readTo = newValue.readTo
            from = newValue.from
            to = newValue.to
            manualPeriod = newValue.isManual
        }
    }
    var charges: Charges { room.charges(ne: ne, nw: nw) }
}

extension Bill: Codable {
    enum CodingKeys: String, CodingKey {
        case m, ne, nw, total, paid, from, to, readFrom, readTo, created, number, note, memo, customMemo, manualPeriod, info
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) throws -> String { try box.decodeIfPresent(String.self, forKey: key) ?? "" }
        room = try Room(from: decoder)
        m = try box.decode(String.self, forKey: .m)
        ne = try box.decode(Int.self, forKey: .ne)
        nw = try box.decode(Int.self, forKey: .nw)
        total = try box.decode(Int.self, forKey: .total)
        paid = try box.decode(Int.self, forKey: .paid)
        from = try text(.from)
        to = try text(.to)
        readFrom = try text(.readFrom)
        readTo = try text(.readTo)
        created = try text(.created)
        number = try box.decodeIfPresent(Int.self, forKey: .number) ?? 0
        note = try text(.note)
        memo = try text(.memo)
        customMemo = try box.decodeIfPresent(Bool.self, forKey: .customMemo) ?? false
        manualPeriod = try box.decodeIfPresent(Bool.self, forKey: .manualPeriod) ?? false
        info = try box.decodeIfPresent(Info.self, forKey: .info) ?? Info()
    }

    func encode(to encoder: Encoder) throws {
        try room.encode(to: encoder)
        var box = encoder.container(keyedBy: CodingKeys.self)
        try box.encode(m, forKey: .m)
        try box.encode(ne, forKey: .ne)
        try box.encode(nw, forKey: .nw)
        try box.encode(total, forKey: .total)
        try box.encode(paid, forKey: .paid)
        try box.encode(from, forKey: .from)
        try box.encode(to, forKey: .to)
        try box.encode(readFrom, forKey: .readFrom)
        try box.encode(readTo, forKey: .readTo)
        try box.encode(created, forKey: .created)
        try box.encode(number, forKey: .number)
        try box.encode(note, forKey: .note)
        try box.encode(memo, forKey: .memo)
        try box.encode(customMemo, forKey: .customMemo)
        try box.encode(manualPeriod, forKey: .manualPeriod)
        try box.encode(info, forKey: .info)
    }
}

/// Ngày ghi chỉ số và kỳ thuê. Tiền phòng thu đầu kỳ: mặc định một tháng tính từ ngày ghi mới.
struct BillDates: Equatable {
    var readFrom: String
    private(set) var readTo: String
    private(set) var from: String
    private(set) var to: String
    private(set) var isManual: Bool

    init(readFrom: String, readTo: String) {
        self.readFrom = readFrom
        self.readTo = readTo
        from = readTo
        to = Day.rentEnd(from: readTo)
        isManual = false
    }

    init(_ bill: Bill) {
        self.init(readFrom: bill.readFrom, readTo: bill.readTo)
        let start = bill.from.isEmpty ? from : bill.from
        let end = bill.to.isEmpty ? to : bill.to
        isManual = bill.manualPeriod || start != from || end != to
        from = start
        to = end
    }

    mutating func setReadTo(_ day: String) {
        readTo = day
        if !isManual { followReadDay() }
    }

    mutating func setFrom(_ day: String) {
        from = day
        to = Day.rentEnd(from: day)
        isManual = true
    }

    mutating func setTo(_ day: String) {
        to = day
        isManual = true
    }

    mutating func followReadDay() {
        from = readTo
        to = Day.rentEnd(from: readTo)
        isManual = false
    }
}

struct Cost: Codable, Identifiable, Equatable {
    var uid = UUID()
    var m: String
    var note: String
    var amount: Int

    var id: UUID { uid }

    enum CodingKeys: String, CodingKey { case m, note, amount }
}

/// Chỉ số đang nhập dở. Giữ dạng chữ để lưu được cả khi chưa đủ số.
struct Draft: Codable, Equatable {
    var ne = ""
    var nw = ""
    var taken = ""
    var person = ""
    var e = 0
    var w = 0
}

extension Draft {
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        ne = try box.decode(String.self, forKey: .ne)
        nw = try box.decode(String.self, forKey: .nw)
        taken = try box.decodeIfPresent(String.self, forKey: .taken) ?? ""
        person = try box.decodeIfPresent(String.self, forKey: .person) ?? ""
        e = try box.decodeIfPresent(Int.self, forKey: .e) ?? 0
        w = try box.decodeIfPresent(Int.self, forKey: .w) ?? 0
    }
}

/// Toàn bộ dữ liệu của app.
struct Book: Codable, Equatable {
    static let firstNumber = 100_000
    static let defaultMeterDay = 16

    var v = 1
    var title = "Nhà trọ của tôi"
    var rooms: [Room] = []
    /// Hóa đơn mới nhất đứng đầu.
    var bills: [Bill] = []
    var costs: [Cost] = []
    var info = Info()
    /// Khóa "yyyy-MM_<mã phòng>".
    var drafts: [String: Draft] = [:]
    /// Số hóa đơn gần nhất.
    var seq = Book.firstNumber
    var meterDay = Book.defaultMeterDay
    var reminders = true
}

extension Book {
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        v = try box.decode(Int.self, forKey: .v)
        title = try box.decode(String.self, forKey: .title)
        rooms = try box.decode([Room].self, forKey: .rooms)
        bills = try box.decode([Bill].self, forKey: .bills)
        costs = try box.decode([Cost].self, forKey: .costs)
        info = try box.decodeIfPresent(Info.self, forKey: .info) ?? Info()
        drafts = try box.decodeIfPresent([String: Draft].self, forKey: .drafts) ?? [:]
        let savedSeq = try box.decodeIfPresent(Int.self, forKey: .seq) ?? 0
        seq = savedSeq == 0 ? Book.firstNumber : savedSeq
        let savedDay = try box.decodeIfPresent(Int.self, forKey: .meterDay) ?? 0
        meterDay = savedDay == 0 ? Book.defaultMeterDay : savedDay
        reminders = try box.decodeIfPresent(Bool.self, forKey: .reminders) ?? true
    }
}

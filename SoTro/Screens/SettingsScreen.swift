import SwiftUI
import UniformTypeIdentifiers

struct SettingsScreen: View {
    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @State private var exporting = false
    @State private var importing = false
    @State private var backup: BackupFile?
    @State private var incoming: Book?
    @State private var problem: String?

    private var accountName: String {
        let info = store.book.info
        guard info.qrEnabled, Payment.isValid(info), let bank = Bank.named(info.bin) else { return "Chưa bật" }
        return "\(bank) •••• \(info.account.suffix(4))"
    }

    var body: some View {
        List {
            Section("Điện nước") { ScheduleRows() }
            Section("Hóa đơn") {
                Button { router.sheet = .info } label: {
                    LabeledContent("Thông tin in trên hóa đơn", value: store.book.title)
                }
                Button { router.sheet = .transfer } label: {
                    LabeledContent("QR chuyển khoản", value: accountName)
                }
            }
            .foregroundStyle(Color.primary)
            Section {
                Button("Xuất bản sao lưu", action: export)
                Button("Khôi phục từ tệp") { importing = true }
            } header: {
                Text("Dữ liệu trên thiết bị")
            } footer: {
                Text("Hãy sao lưu trước khi gỡ ứng dụng hoặc đổi máy. Tệp chứa thông tin khách thuê, không được mã hóa. Dùng được với Sổ Trọ trên Android.")
            }
            Section {
                LabeledContent("Phiên bản", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
            } footer: {
                Text("Sổ Trọ dùng ngoại tuyến. Dữ liệu chỉ nằm trên máy này.")
            }
        }
        .navigationTitle("Cài đặt")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented: $exporting, document: backup, contentType: .json,
                      defaultFilename: "SoTro-\(Day.today)") { result in
            if case .failure = result { problem = "Chưa lưu được bản sao lưu. Hãy chọn nơi lưu khác." }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .plainText]) { read($0) }
        .alert("Thay toàn bộ dữ liệu hiện có?", isPresented: Binding(get: { incoming != nil }, set: { if !$0 { incoming = nil } }),
               presenting: incoming) { book in
            Button("Thay dữ liệu", role: .destructive) { replace(with: book) }
            Button("Hủy", role: .cancel) {}
        } message: { book in
            Text("Tệp có \(book.rooms.count) phòng, \(book.bills.count) hóa đơn và \(book.costs.count) khoản chi.")
        }
        .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("Đóng", role: .cancel) {}
        }
    }

    private func export() {
        do {
            backup = BackupFile(data: try Backup.encode(store.book))
            exporting = true
        } catch {
            problem = "Chưa tạo được bản sao lưu. Hãy thử lại."
        }
    }

    private func read(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            incoming = try Backup.read(Data(contentsOf: url))
        } catch let error as InputError {
            problem = error.message
        } catch {
            problem = "Không đọc được tệp đã chọn."
        }
    }

    private func replace(with book: Book) {
        // Bắt xác nhận lại tài khoản nhận tiền sau khi khôi phục.
        let verify = book.info.qrEnabled
        var book = book
        book.info.qrEnabled = false
        guard store.update({ $0 = book }) else { return }
        router.billPath = []
        if verify { router.sheet = .transfer }
    }
}

struct BackupFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct InfoForm: View {
    @Environment(Store.self) private var store
    @State private var title: String
    @State private var info: Info

    init(title: String, info: Info) {
        var info = info
        if info.method.isEmpty { info.method = Info.defaultMethod }
        _title = State(initialValue: title)
        _info = State(initialValue: info)
    }

    var body: some View {
        FormSheet(title: "Thông tin hóa đơn", canSave: !title.trimmed.isEmpty, save: save) {
            Section("Nhà trọ") {
                TextRow("Tên nhà trọ", text: $title)
                TextRow("Địa chỉ", text: $info.address)
                TextRow("Website", text: $info.site).keyboardType(.URL).textInputAutocapitalization(.never)
                TextRow("Điện thoại", text: $info.tel).keyboardType(.phonePad)
            }
            Section("Hóa đơn") {
                TextRow("Người lập phiếu", text: $info.owner)
                TextRow("Cách đóng tiền", text: $info.method)
                TextRow("Lời nhắn mặc định", text: $info.note)
            }
        }
    }

    private func save() throws -> Bool {
        var info = info
        for key in [\Info.address, \.site, \.tel, \.owner, \.method, \.note] { info[keyPath: key] = info[keyPath: key].trimmed }
        info.title = title.trimmed
        return store.update {
            $0.title = info.title
            $0.info = info
        }
    }
}

struct TransferForm: View {
    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @State private var info: Info
    @State private var confirmsOff = false
    private let wasEnabled: Bool

    init(info: Info) {
        _info = State(initialValue: info)
        wasEnabled = info.qrEnabled
    }

    var body: some View {
        FormSheet(title: "QR chuyển khoản", action: wasEnabled ? "Lưu" : "Bật QR", canSave: Payment.isValid(clean), save: {
            var saved = clean
            saved.bank = Bank.named(saved.bin) ?? ""
            saved.qrEnabled = true
            return store.update { $0.info = saved }
        }) {
            Section {
                Picker("Ngân hàng", selection: $info.bin) {
                    Text("Chọn").tag("")
                    ForEach(Bank.all) { Text($0.name).tag($0.bin) }
                }
                .pickerStyle(.navigationLink)
                TextRow("Số tài khoản", text: $info.account).keyboardType(.numberPad)
                TextRow("Chủ tài khoản", text: $info.holder).textInputAutocapitalization(.characters)
            } footer: {
                Text("Số tài khoản có 6 đến 19 chữ số. Áp dụng cho mọi hóa đơn còn nợ, kể cả hóa đơn cũ khi mở lại.")
            }
            Section {
                LabeledContent("Ví dụ nội dung", value: "PHONG 818A T122026")
            } footer: {
                Text("Mã chỉ thu phần tiền còn thiếu. Hãy quét thử và đối chiếu người nhận trong ứng dụng ngân hàng trước khi gửi cho khách.")
            }
            if wasEnabled {
                Section {
                    Button("Tắt mã QR", role: .destructive) { confirmsOff = true }
                        .confirmationDialog("Tắt mã QR trên các hóa đơn xuất từ bây giờ?", isPresented: $confirmsOff,
                                            titleVisibility: .visible) {
                            Button("Tắt mã QR", role: .destructive) {
                                if store.update({ $0.info.qrEnabled = false }) { router.sheet = nil }
                            }
                            Button("Hủy", role: .cancel) {}
                        }
                }
            }
        }
    }

    private var clean: Info {
        var clean = info
        clean.account = info.account.filter { !$0.isWhitespace }
        clean.holder = info.holder.trimmed
        return clean
    }
}

struct ScheduleForm: View {
    @Environment(Store.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State private var day: Int
    @State private var roomDays: [Int: Int]
    @State private var enabled: Bool
    @State private var state = Reminders.State.on
    @State private var sampleNote: String?

    init(book: Book) {
        _day = State(initialValue: book.meterDay)
        _roomDays = State(initialValue: Dictionary(book.occupied.map { ($0.id, $0.meterDay) }, uniquingKeysWith: { $1 }))
        _enabled = State(initialValue: book.reminders)
    }

    /// Dữ liệu sau khi áp các lựa chọn đang có trên biểu mẫu.
    private var changed: Book {
        var book = store.book
        apply(to: &book)
        return book
    }

    var body: some View {
        FormSheet(title: "Lịch ghi điện nước", save: save) {
            Section {
                MeterDayPicker(title: "Ngày ghi mỗi tháng", day: $day)
                if !store.book.occupied.isEmpty {
                    DisclosureGroup("Ngày riêng từng phòng") {
                        ForEach(store.book.occupied) { room in
                            MeterDayPicker(title: room.name, day: Binding(
                                get: { roomDays[room.id] ?? 0 },
                                set: { roomDays[room.id] = $0 }
                            ), inherits: true)
                        }
                    }
                }
            } footer: {
                Text("Đây là lịch nhắc. Tháng ngắn hơn sẽ lấy ngày cuối tháng. Kỳ tiền phòng bắt đầu từ ngày ghi mới thực tế của từng phòng.")
            }
            Section {
                Toggle("Nhắc trước 2 ngày, lúc 08:00", isOn: $enabled)
                if enabled { permission }
            }
            if enabled, let group = changed.nextGroup(from: Day.today) {
                Section("Lời nhắc tiếp theo") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(Day.short(group.remind)) lúc 08:00").font(.subheadline).foregroundStyle(Color.secondary)
                        Text("Ghi điện nước ngày \(Day.short(group.due))").font(.headline)
                        Text("\(group.roomNames). Chạm để nhập chỉ số.")
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .task(id: phase) { await refresh() }
    }

    @ViewBuilder private var permission: some View {
        switch state {
        case .notAsked:
            Button("Cho phép thông báo") {
                Task { await Reminders.requestPermission(); await refresh() }
            }
        case .denied:
            Text("Thông báo đang bị tắt cho Sổ Trọ.").foregroundStyle(Color.secondary)
            Button("Mở Cài đặt") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            }
        case .on, .off:
            Button(sampleNote ?? "Thử thông báo") {
                Task {
                    sampleNote = await Reminders.sendSample(for: changed) ? "Đã gửi, chờ khoảng 2 giây" : "Chưa gửi được, chạm để thử lại"
                }
            }
        }
    }

    private func refresh() async {
        var book = store.book
        book.reminders = true
        state = await Reminders.state(for: book)
    }

    private func apply(to book: inout Book) {
        book.meterDay = day
        book.reminders = enabled
        for index in book.rooms.indices {
            if let day = roomDays[book.rooms[index].id] { book.rooms[index].meterDay = day }
        }
    }

    private func save() throws -> Bool {
        guard store.update({ apply(to: &$0) }) else { return false }
        if enabled, state == .notAsked {
            let store = store
            Task { await Reminders.requestPermission(); await store.syncReminders() }
        }
        return true
    }
}

import SwiftUI
import UniformTypeIdentifiers

/// Mục sao lưu Google Drive trong Cài đặt.
struct DriveSection: View {
    @Environment(Router.self) private var router
    @State private var drive = DriveBackup.shared
    @State private var notice: String?
    @State private var disconnecting = false

    var body: some View {
        Section {
            header
                .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                    Button("Đóng", role: .cancel) {}
                }
            if let status = drive.status {
                connected(status)
            } else {
                Button("Bật sao lưu tự động") { router.sheet = .driveConnect }
                Button("Khôi phục từ Google Drive") { router.sheet = .driveRestore }
            }
        } header: {
            Text("Sao lưu tự động")
        } footer: {
            Text(drive.status == nil
                ? "Giữ 30 phiên bản gần nhất trong một tệp mã hóa. Cần cài và đăng nhập ứng dụng Google Drive trên iPhone. Tệp dùng được với Sổ Trọ trên Android."
                : "iOS tự chọn lúc chạy nền sau 22:00. Nếu lỡ, app sao lưu bù khi bạn mở. Ứng dụng Drive tải tệp lên sau đó, nên hãy kiểm tra tệp trên Drive trước khi đổi máy.")
        }
        .disabled(drive.isBusy)
    }

    private var header: some View {
        LabeledContent {
            if drive.isBusy { ProgressView() } else { Text(state) }
        } label: {
            Text("Google Drive")
            Text("22:00 mỗi ngày")
        }
    }

    private var state: String {
        guard let status = drive.status else { return "Chưa bật" }
        if !status.enabled { return "Đã tạm dừng" }
        return status.issue.isEmpty && !drive.backgroundOff ? "Đã bật" : "Cần kiểm tra"
    }

    @ViewBuilder private func connected(_ status: DriveBackup.Status) -> some View {
        if !status.issue.isEmpty {
            Label(status.issue, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color("Owing"))
        }
        if status.enabled, drive.backgroundOff {
            Text("iOS chưa cho chạy nền. Bật Làm mới ứng dụng nền trong Cài đặt, hoặc mở Sổ Trọ mỗi ngày để sao lưu.")
        }
        LabeledContent("Lần gần nhất", value: status.checked.stamp)
        if status.enabled {
            LabeledContent(status.issue.isEmpty ? "Lần tới" : "Thử lại", value: status.due <= .now ? "Đang chờ chạy" : status.due.stamp)
        }
        LabeledContent("Phiên bản", value: "\(status.count)/\(BackupArchive.keep)")
        Button("Sao lưu ngay") {
            Task { notice = await drive.run() ?? "Đã ghi và kiểm tra tệp sao lưu." }
        }
        Button("Lịch sử sao lưu trên máy") { router.sheet = .driveHistory }
        Button("Khôi phục từ Google Drive") { router.sheet = .driveRestore }
        DisclosureGroup("Quản lý sao lưu") {
            LabeledContent("Tệp", value: status.name)
            Toggle("Tự động mỗi ngày", isOn: Binding(get: { status.enabled }, set: { drive.setEnabled($0) }))
            Button("Tạo tệp và mật khẩu mới") { router.sheet = .driveConnect }
            Button("Ngắt kết nối", role: .destructive) { disconnecting = true }
                .confirmationDialog("Ngắt kết nối Google Drive?", isPresented: $disconnecting, titleVisibility: .visible) {
                    Button("Ngắt kết nối", role: .destructive) { drive.disconnect() }
                    Button("Hủy", role: .cancel) {}
                } message: {
                    Text("Dừng sao lưu và xóa bản sao dự phòng trên máy. Dữ liệu đang dùng và tệp trên Drive vẫn còn. Hãy lưu mật khẩu trước khi ngắt.")
                }
        }
    }
}

/// Đặt mật khẩu, rồi chọn nơi lưu tệp trên Google Drive.
struct DriveConnectForm: View {
    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @State private var password = ""
    @State private var again = ""
    @State private var draft: DriveBackup.Draft?
    @State private var exporting = false
    @State private var isWorking = false
    @State private var problem: String?

    var body: some View {
        FormSheet(title: "Sao lưu tự động", action: "Tiếp tục", canSave: !isWorking && !password.isEmpty,
                  isDirty: isWorking || !password.isEmpty, save: start) {
            if DriveBackup.shared.status != nil {
                Section {
                    Text("Tệp cũ vẫn còn trên Drive và cần mật khẩu cũ. Tệp mới bắt đầu lịch sử riêng, dùng dữ liệu hiện tại.")
                }
            }
            Section {
                SecureField("Mật khẩu mới, từ 10 ký tự", text: $password).textContentType(.newPassword)
                SecureField("Nhập lại mật khẩu", text: $again).textContentType(.newPassword)
            } header: {
                Text("Mật khẩu sao lưu")
            } footer: {
                Text("Cất mật khẩu ở nơi an toàn. Nếu mất cả mật khẩu và máy, không ai mở được bản sao.")
            }
            Section {
                Text("Ở bước tiếp theo, chọn Google Drive trong mục Duyệt rồi bấm Lưu. Không thấy Google Drive thì bấm nút ba chấm, chọn Sửa và bật nó lên.")
            }
            if isWorking { Section { ProgressView("Đang xử lý bản sao…") } }
            if let problem { Section { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) } }
        }
        .fileExporter(isPresented: $exporting, document: draft.map { SealedFile(data: $0.file) }, contentType: .data,
                      defaultFilename: Self.fileName) { finish($0) }
    }

    private static var fileName: String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyyMMdd-HHmmss"
        return "SoTro-\(format.string(from: .now)).sotro"
    }

    private func start() throws -> Bool {
        guard password.count >= BackupArchive.minPassword else { throw InputError("Mật khẩu cần ít nhất 10 ký tự.") }
        guard password == again else { throw InputError("Hai mật khẩu chưa khớp.") }
        // Ghi dữ liệu hiện tại xuống máy trước, để các lần chạy nền có tệp để đọc.
        guard store.update({ _ in }) else { return false }
        let book = try Backup.encode(store.book)
        problem = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                draft = try await DriveBackup.draft(password: password, book: book)
                exporting = true
            } catch {
                problem = DriveBackup.message(for: error)
            }
        }
        return false
    }

    private func finish(_ result: Result<URL, Error>) {
        guard let draft else { return }
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await DriveBackup.shared.connect(draft, to: result.get())
                await Reminders.requestPermission()
                router.sheet = nil
            } catch {
                problem = DriveBackup.message(for: error)
            }
        }
    }
}

/// Mở tệp .sotro bằng mật khẩu, rồi chọn phiên bản.
struct DriveRestoreForm: View {
    @State private var picking = false
    @State private var name = ""
    @State private var file: Data?
    @State private var password = ""
    @State private var versions: [BackupArchive.Version] = []
    @State private var isWorking = false
    @State private var problem: String?

    var body: some View {
        FormSheet(title: "Khôi phục", action: "Mở bản sao",
                  canSave: file != nil && !password.isEmpty && !isWorking && versions.isEmpty, save: open) {
            if versions.isEmpty {
                Section {
                    Button(file == nil ? "Chọn tệp .sotro" : name) { picking = true }
                    if file != nil { SecureField("Mật khẩu sao lưu", text: $password).textContentType(.password) }
                } footer: {
                    Text("Nhập mật khẩu đã đặt khi tạo tệp. Bạn sẽ chọn phiên bản và xác nhận trước khi thay dữ liệu.")
                }
                if isWorking { Section { ProgressView("Đang mở bản sao…") } }
            } else {
                VersionSection(versions: versions)
            }
            if let problem { Section { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) } }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { pick($0) }
    }

    private func pick(_ result: Result<URL, Error>) {
        work {
            let url = try result.get()
            file = try await DriveBackup.read(url)
            name = url.lastPathComponent
        }
    }

    private func open() throws -> Bool {
        guard let file else { return false }
        work {
            do {
                versions = try await DriveBackup.open(file, password: password)
                password = ""
            } catch BackupProblem.locked {
                problem = "Mật khẩu chưa đúng hoặc tệp đã hỏng. Dữ liệu hiện tại vẫn được giữ."
            }
        }
        return false
    }

    private func work(_ action: @escaping @MainActor () async throws -> Void) {
        problem = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            do { try await action() } catch { problem = DriveBackup.message(for: error) }
        }
    }
}

/// Các phiên bản còn giữ trong máy, xem được khi không có mạng.
struct DriveHistoryForm: View {
    @Environment(Router.self) private var router
    @State private var versions: [BackupArchive.Version] = []
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                } else if versions.isEmpty {
                    ProgressView()
                } else {
                    VersionSection(versions: versions)
                }
            }
            .navigationTitle("Lịch sử sao lưu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { router.sheet = nil } } }
        }
        .task {
            do { versions = try await DriveBackup.shared.history() } catch { problem = DriveBackup.message(for: error) }
        }
    }
}

private struct VersionSection: View {
    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @State private var incoming: Book?
    @State private var problem: String?
    let versions: [BackupArchive.Version]

    var body: some View {
        Section {
            ForEach(Array(versions.enumerated()), id: \.offset) { index, version in
                Button { choose(version) } label: {
                    LabeledContent(version.date.stamp, value: index == 0 ? "Mới nhất" : "")
                }
                .foregroundStyle(Color.primary)
            }
            if let problem { Text(problem).foregroundStyle(.red) }
        } header: {
            Text("Chọn bản muốn khôi phục")
                .confirmsReplacement(of: $incoming) { store.replace(with: $0, router: router) }
        }
    }

    private func choose(_ version: BackupArchive.Version) {
        do {
            problem = nil
            incoming = try Backup.read(version.json())
        } catch {
            problem = (error as? InputError)?.message ?? DriveBackup.message(for: error)
        }
    }
}

struct SealedFile: FileDocument {
    static let readableContentTypes: [UTType] = [.data]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

extension View {
    /// Hỏi lại trước khi thay toàn bộ dữ liệu bằng bản sao lưu.
    func confirmsReplacement(of incoming: Binding<Book?>, replace: @escaping (Book) -> Void) -> some View {
        alert("Thay toàn bộ dữ liệu hiện có?", isPresented: Binding(
            get: { incoming.wrappedValue != nil }, set: { if !$0 { incoming.wrappedValue = nil } }
        ), presenting: incoming.wrappedValue) { book in
            Button("Thay dữ liệu", role: .destructive) { replace(book) }
            Button("Hủy", role: .cancel) {}
        } message: { book in
            Text("Bản sao có \(book.rooms.count) phòng, \(book.bills.count) hóa đơn và \(book.costs.count) khoản chi.")
        }
    }
}

extension Store {
    /// Thay dữ liệu bằng bản sao lưu, rồi bắt xác nhận lại tài khoản nhận tiền.
    func replace(with book: Book, router: Router) {
        let verify = book.info.qrEnabled
        var book = book
        book.info.qrEnabled = false
        guard update({ $0 = book }) else { return }
        router.billPath = []
        if router.sheet == nil {
            if verify { router.sheet = .transfer }
        } else {
            router.nextSheet = verify ? .transfer : nil
            router.sheet = nil
        }
    }
}

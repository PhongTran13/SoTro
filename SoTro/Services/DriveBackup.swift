import BackgroundTasks
import Foundation
import Observation
import Security
import UIKit

/// Sao lưu mỗi đêm vào một tệp .sotro mã hóa, nằm trên Google Drive hoặc nơi khác mà ứng dụng Tệp mở được.
@MainActor
@Observable
final class DriveBackup {
    struct Status: Codable, Equatable {
        var bookmark: Data
        var name: String
        var enabled = true
        /// Lần gần nhất ghi xong và đọc lại đúng.
        var checked: Date
        var count: Int
        var due: Date
        var issue = ""
        var attempt = 0
    }

    /// Tệp đầu tiên đã mã hóa, chờ người dùng chọn nơi lưu.
    struct Draft: Sendable {
        let key: Data
        let file: Data
    }

    static let shared = DriveBackup()
    nonisolated static let taskID = "vn.troviet.sotro.drive"
    private static let settingsKey = "driveBackup"

    private(set) var status: Status?
    private(set) var isBusy = false
    /// iOS không nhận lịch chạy nền, ví dụ khi Làm mới nền đang tắt.
    private(set) var backgroundOff = false
    @ObservationIgnored private var isSample = false

    private init() {
        status = UserDefaults.standard.data(forKey: Self.settingsKey).flatMap { try? JSONDecoder().decode(Status.self, from: $0) }
    }

    // MARK: Kết nối

    /// Tạo khóa từ mật khẩu và mã hóa dữ liệu hiện tại.
    nonisolated static func draft(password: String, book: Data) async throws -> Draft {
        try await Task.detached(priority: .userInitiated) {
            let salt = BackupArchive.newSalt()
            let key = try BackupArchive.deriveKey(password: password, salt: salt)
            let file = try BackupArchive.append(book, time: Date.now.milliseconds, to: [], key: key, salt: salt)
            return Draft(key: key, file: file)
        }.value
    }

    /// Đọc lại tệp vừa lưu, rồi mới thay kết nối cũ.
    func connect(_ draft: Draft, to url: URL) async throws {
        isBusy = true
        defer { isBusy = false }
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        let bookmark: Data
        do { bookmark = try url.bookmarkData() } catch { throw BackupProblem.noAccess }
        let storage = DriveFile(url: url, folder: DriveFile.localFolder)
        try await Task.detached { try BackupTransfer.confirm(draft.file, in: storage) }.value
        try Keychain.save(draft.key)
        try storage.accept(draft.file)
        let now = Date.now
        store(Status(bookmark: bookmark, name: url.lastPathComponent, checked: now, count: 1,
                     due: BackupArchive.nextNight(after: now)))
        schedule()
    }

    func setEnabled(_ enabled: Bool) {
        guard var next = status else { return }
        next.enabled = enabled
        if enabled { next.due = BackupArchive.nextNight(after: .now) }
        store(next)
        schedule()
    }

    /// Bỏ kết nối trên máy. Tệp trên Drive và dữ liệu đang dùng vẫn còn.
    func disconnect() {
        store(nil)
        Keychain.delete()
        try? FileManager.default.removeItem(at: DriveFile.localFolder)
        Reminders.clearBackupFailure()
        schedule()
    }

    // MARK: Chạy

    /// Thêm bản mới vào tệp. Trả về lý do nếu chưa xong.
    @discardableResult
    func run() async -> String? {
        guard var next = status, !isBusy, !isSample else { return nil }
        isBusy = true
        defer { isBusy = false }
        // Cho phép chạy nốt nếu người dùng rời app giữa chừng.
        let extra = UIApplication.shared.beginBackgroundTask()
        defer { UIApplication.shared.endBackgroundTask(extra) }
        let now = Date.now
        do {
            let (receipt, bookmark) = try await Self.write(bookmark: next.bookmark, time: now.milliseconds)
            next.bookmark = bookmark
            next.count = receipt.count
            next.checked = .now
            next.due = BackupArchive.nextNight(after: .now)
            next.issue = ""
            next.attempt = 0
            Reminders.clearBackupFailure()
        } catch {
            next.issue = Self.message(for: error)
            next.attempt += 1
            let minutes: Double = next.attempt == 1 ? 15 : next.attempt == 2 ? 60 : 180
            next.due = min(now.addingTimeInterval(minutes * 60), BackupArchive.nextNight(after: now))
            if next.enabled, UIApplication.shared.applicationState == .background {
                await Reminders.sendBackupFailure(next.issue)
            }
        }
        store(next)
        schedule()
        return next.issue.isEmpty ? nil : next.issue
    }

    /// iOS không bảo đảm đúng 22:00, nên mỗi lần mở app cũng chạy bù bản còn thiếu.
    func runIfDue() async {
        guard var next = status, next.enabled, !isBusy else { return }
        if next.due <= .now {
            await run()
            return
        }
        // Đồng hồ hoặc múi giờ vừa đổi.
        let night = BackupArchive.nextNight(after: .now)
        if next.attempt == 0, next.due != night {
            next.due = night
            store(next)
        }
        schedule()
    }

    /// Các bản đang giữ trong máy, xem được cả khi không có mạng.
    func history() async throws -> [BackupArchive.Version] {
        guard let key = Keychain.read() else { throw BackupProblem.locked }
        return try await Task.detached {
            try BackupArchive.decode(DriveFile(url: nil, folder: DriveFile.localFolder).verified(), key: key)
        }.value
    }

    /// Đọc một tệp .sotro do người dùng chọn.
    nonisolated static func read(_ url: URL) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            let file = try DriveFile(url: url, folder: DriveFile.localFolder).remote()
            _ = try BackupArchive.salt(of: file)
            return file
        }.value
    }

    nonisolated static func open(_ file: Data, password: String) async throws -> [BackupArchive.Version] {
        try await Task.detached(priority: .userInitiated) {
            let key = try BackupArchive.deriveKey(password: password, salt: BackupArchive.salt(of: file))
            return try BackupArchive.decode(file, key: key)
        }.value
    }

    nonisolated static func message(for error: Error) -> String {
        (error as? BackupProblem)?.message
            ?? "Không thể đọc hoặc ghi tệp. Kiểm tra mạng, ứng dụng Drive và dung lượng trống."
    }

    nonisolated private static func write(bookmark: Data, time: Int64) async throws -> (BackupTransfer.Receipt, Data) {
        try await Task.detached(priority: .utility) {
            guard let key = Keychain.read() else { throw BackupProblem.locked }
            guard let book = try? Data(contentsOf: Store.defaultFile) else { throw BackupProblem.noData }
            var isStale = false
            guard let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale) else {
                throw BackupProblem.noAccess
            }
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            let storage = DriveFile(url: url, folder: DriveFile.localFolder)
            let receipt = try BackupTransfer.update(storage, key: key, book: book, time: time)
            let fresh = isStale ? (try? url.bookmarkData()) ?? bookmark : bookmark
            return (receipt, fresh)
        }.value
    }

    private func store(_ next: Status?) {
        status = next
        guard !isSample else { return }
        if let next, let data = try? JSONEncoder().encode(next) {
            UserDefaults.standard.set(data, forKey: Self.settingsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.settingsKey)
        }
    }

    // MARK: Lịch chạy nền

    /// Phải gọi trước khi app khởi động xong.
    nonisolated static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: .main) { task in
            let work = Task { @MainActor in
                await shared.runIfDue()
                task.setTaskCompleted(success: shared.status?.issue.isEmpty ?? true)
            }
            task.expirationHandler = {
                work.cancel()
                task.setTaskCompleted(success: false)
            }
        }
    }

    private func schedule() {
        guard !isSample else { return }
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskID)
        backgroundOff = false
        guard let status, status.enabled else { return }
        let request = BGProcessingTaskRequest(identifier: Self.taskID)
        request.requiresNetworkConnectivity = true
        request.earliestBeginDate = status.due
        do { try BGTaskScheduler.shared.submit(request) } catch { backgroundOff = true }
    }

    #if DEBUG
    func showSample() {
        isSample = true
        let now = Date.now
        status = Status(bookmark: Data(), name: "SoTro-20261216-220000.sotro", checked: now.addingTimeInterval(-3600), count: 11,
                        due: BackupArchive.nextNight(after: now))
    }
    #endif
}

/// Tệp do người dùng chọn, kèm bản đã kiểm tra và bản đang gửi trong máy.
struct DriveFile: BackupStorage, Sendable {
    let url: URL?
    let folder: URL

    static var localFolder: URL { URL.applicationSupportDirectory.appendingPathComponent("Drive", isDirectory: true) }

    private var goodFile: URL { folder.appendingPathComponent("good.bin") }
    private var stagedFile: URL { folder.appendingPathComponent("staged.bin") }

    func pending() -> Data? { try? Data(contentsOf: stagedFile) }
    func verified() throws -> Data { try Data(contentsOf: goodFile) }
    func stage(_ file: Data) throws { try save(file, to: stagedFile) }

    func accept(_ file: Data) throws {
        try save(file, to: goodFile)
        if FileManager.default.fileExists(atPath: stagedFile.path) { try FileManager.default.removeItem(at: stagedFile) }
    }

    func remote() throws -> Data {
        guard let url else { throw BackupProblem.noAccess }
        return try coordinate { coordinator, error, finish in
            coordinator.coordinate(readingItemAt: url, options: [], error: error) { place in
                finish(Result {
                    let size = try place.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    guard size <= BackupArchive.maxFile else { throw BackupProblem.tooLarge }
                    return try Data(contentsOf: place)
                })
            }
        }
    }

    func upload(_ file: Data) throws {
        guard let url else { throw BackupProblem.noAccess }
        _ = try coordinate { coordinator, error, finish in
            // Không ghi kiểu thay tệp: app chỉ có quyền với đúng tệp này, không có quyền với thư mục.
            coordinator.coordinate(writingItemAt: url, options: [], error: error) { place in
                finish(Result { try file.write(to: place); return Data() })
            }
        }
    }

    /// Chờ ứng dụng Drive tối đa 60 giây, để không treo khi mất mạng.
    private func coordinate(_ work: (NSFileCoordinator, NSErrorPointer, @escaping (Result<Data, Error>) -> Void) -> Void) throws -> Data {
        let coordinator = NSFileCoordinator()
        let timeout = DispatchWorkItem { coordinator.cancel() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: timeout)
        defer { timeout.cancel() }
        var failure: NSError?
        var result: Result<Data, Error>?
        work(coordinator, &failure) { result = $0 }
        if let failure { throw failure }
        guard let result else { throw BackupProblem.noAccess }
        return try result.get()
    }

    private func save(_ file: Data, to place: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try file.write(to: place, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var target = place, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? target.setResourceValues(values)
    }
}

/// Khóa mã hóa chỉ nằm trên máy này. Mật khẩu không được lưu.
enum Keychain {
    private static var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "vn.troviet.sotro.drive", kSecAttrAccount: "key"]
    }

    static func save(_ key: Data) throws {
        delete()
        var new = item
        new[kSecValueData] = key
        new[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(new as CFDictionary, nil) == errSecSuccess else { throw BackupProblem.locked }
    }

    static func read() -> Data? {
        var query = item
        query[kSecReturnData] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess else { return nil }
        return found as? Data
    }

    static func delete() { SecItemDelete(item as CFDictionary) }
}

extension Date {
    var milliseconds: Int64 { Int64(timeIntervalSince1970 * 1000) }

    /// "22:00 · 26/12/2026"
    var stamp: String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "HH:mm · dd/MM/yyyy"
        return format.string(from: self)
    }
}

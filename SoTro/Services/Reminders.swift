import Foundation
import UserNotifications

/// Nhắc ghi điện nước lúc 08:00, trước ngày ghi hai ngày.
enum Reminders {
    enum State { case off, notAsked, denied, on }

    static let dueKey = "due"
    private static let prefix = "meter-"
    private static let backupID = "drive"
    /// iOS giữ tối đa 64 thông báo chờ cho mỗi app.
    private static let limit = 60

    static func state(for book: Book) async -> State {
        guard book.reminders else { return .off }
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .notDetermined: return .notAsked
        case .denied: return .denied
        default: return .on
        }
    }

    @discardableResult
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Đặt lại toàn bộ lịch nhắc theo dữ liệu hiện tại.
    static func sync(_ book: Book) async {
        let center = UNUserNotificationCenter.current()
        let groups = book.reminders ? book.upcomingGroups(from: Day.today) : []
        let planned = pending(groups, now: Date())
        let plannedIDs = Set(planned.map { prefix + $0.due })

        let waiting = await center.pendingNotificationRequests().map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: waiting.filter {
            $0.hasPrefix(prefix) && !plannedIDs.contains($0)
        })
        // Gỡ thông báo đã hiện khi các phòng của ngày đó đã ghi xong.
        let open = Set(groups.map { prefix + $0.due })
        let shown = await center.deliveredNotifications().map(\.request.identifier)
        center.removeDeliveredNotifications(withIdentifiers: shown.filter {
            $0.hasPrefix(prefix) && !open.contains($0)
        })

        guard await state(for: book) == .on else { return }
        for group in planned {
            guard let time = Day.components(group.remind, hour: 8) else { continue }
            let trigger = UNCalendarNotificationTrigger(dateMatching: time, repeats: false)
            let request = UNNotificationRequest(identifier: prefix + group.due, content: content(for: group), trigger: trigger)
            try? await center.add(request)
        }
    }

    static func pending(_ groups: [MeterGroup], now: Date) -> [MeterGroup] {
        Array(groups.filter { group in
            Day.date(group.remind, hour: 8).map { $0 > now } ?? false
        }.prefix(limit))
    }

    static func sendSample(for book: Book) async -> Bool {
        let content = UNMutableNotificationContent()
        if let group = book.nextGroup(from: Day.today) {
            content.setValues(from: group)
        } else {
            content.body = "Đã bật thông báo ghi điện nước trên máy này."
        }
        content.title = "Sổ Trọ • Nhắc thử"
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
        let request = UNNotificationRequest(identifier: "sample", content: content, trigger: trigger)
        do {
            try await UNUserNotificationCenter.current().add(request)
            return true
        } catch {
            return false
        }
    }

    static func sendBackupFailure(_ reason: String) async {
        let content = UNMutableNotificationContent()
        content.title = "Sổ Trọ • Chưa xác nhận được bản sao"
        content.body = reason
        content.sound = .default
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: backupID, content: content, trigger: nil))
    }

    static func clearBackupFailure() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [backupID])
    }

    private static func content(for group: MeterGroup) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.setValues(from: group)
        content.sound = .default
        return content
    }
}

private extension UNMutableNotificationContent {
    func setValues(from group: MeterGroup) {
        title = "Ghi điện nước ngày \(Day.short(group.due))"
        body = "\(group.roomNames). Chạm để nhập chỉ số."
        userInfo = [Reminders.dueKey: group.due]
    }
}

import Foundation
import Observation

enum AppTab: String { case overview, rooms, meters, bills, cash }

/// Mọi biểu mẫu mở từ một chỗ, nên không bao giờ có hai sheet chồng nhau.
enum AppSheet: Hashable, Identifiable {
    case room(Int?)
    case bill
    case editBill(UUID)
    case period(UUID)
    case review
    case cost(UUID?)
    case info
    case transfer
    case schedule
    case driveConnect
    case driveRestore
    case driveHistory
    case payment(UUID)
    case adjust(UUID)
    case memo(UUID)

    var id: Self { self }
}

@MainActor
@Observable
final class Router {
    static let shared = Router()

    var tab = AppTab.overview
    var sheet: AppSheet?
    /// Biểu mẫu mở tiếp sau khi biểu mẫu hiện tại đóng xong.
    var nextSheet: AppSheet?
    var billPath: [UUID] = []
    /// Ngày ghi cần mở, đặt khi chạm thông báo hoặc thẻ nhắc lịch.
    var dueToOpen: String?
    /// Phòng được cuộn tới trong tab Điện nước.
    var targetRoom: Int?

    func showNextSheet() {
        guard let next = nextSheet else { return }
        nextSheet = nil
        sheet = next
    }

    func show(bill uid: UUID) {
        tab = .bills
        billPath = [uid]
    }
}

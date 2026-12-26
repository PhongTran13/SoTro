import SwiftUI
import UserNotifications

@main
struct SoTroApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store = SoTroApp.makeStore()
    @State private var router = Router.shared

    var body: some Scene {
        WindowGroup {
            root
                .environment(store)
                .environment(router)
                .environment(\.locale, Locale(identifier: "vi_VN"))
                .environment(\.calendar, Day.calendar)
        }
    }

    @ViewBuilder private var root: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-settings") {
            NavigationStack { SettingsScreen() }
        } else {
            RootView()
        }
        #else
        RootView()
        #endif
    }

    private static func makeStore() -> Store {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-demo") {
            let store = Store(sample: SampleData.book)
            if arguments.contains("-drive") { DriveBackup.shared.showSample() }
            if let index = arguments.firstIndex(of: "-tab"), arguments.indices.contains(index + 1),
               let tab = AppTab(rawValue: arguments[index + 1]) {
                Router.shared.tab = tab
            }
            if let index = arguments.firstIndex(of: "-sheet"), arguments.indices.contains(index + 1) {
                let sheets: [String: AppSheet] = ["room": .room(1), "bill": .bill, "review": .review, "schedule": .schedule,
                                                  "transfer": .transfer, "info": .info, "drive": .driveConnect, "restore": .driveRestore, "edit": store.book.bills.first.map { AppSheet.editBill($0.uid) } ?? .bill,
                                                  "period": store.book.bills.first.map { AppSheet.period($0.uid) } ?? .bill, "cost": .cost(nil)]
                Router.shared.sheet = sheets[arguments[index + 1]]
            }
            if arguments.contains("-bill"), let bill = store.book.bills.first {
                Router.shared.show(bill: bill.uid)
            }
            return store
        }
        #endif
        return Store()
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        DriveBackup.register()
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        let due = response.notification.request.content.userInfo[Reminders.dueKey] as? String
        Task { @MainActor in Router.shared.dueToOpen = due }
        done()
    }
}

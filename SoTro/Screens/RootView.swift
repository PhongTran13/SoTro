import SwiftUI

struct RootView: View {
    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var phase

    var body: some View {
        @Bindable var router = router
        @Bindable var store = store
        TabView(selection: $router.tab) {
            OverviewScreen()
                .tabItem { Label("Tổng quan", systemImage: "house.fill") }
                .tag(AppTab.overview)
            RoomsScreen()
                .tabItem { Label("Phòng", systemImage: "door.left.hand.closed") }
                .tag(AppTab.rooms)
            MetersScreen()
                .tabItem { Label("Điện nước", systemImage: "bolt.fill") }
                .tag(AppTab.meters)
            BillsScreen()
                .tabItem { Label("Hóa đơn", systemImage: "doc.text.fill") }
                .tag(AppTab.bills)
            CashScreen()
                .tabItem { Label("Thu chi", systemImage: "chart.bar.fill") }
                .tag(AppTab.cash)
        }
        .sheet(item: $router.sheet, onDismiss: { router.showNextSheet() }) { SheetContent(sheet: $0) }
        .alert("Dữ liệu gặp sự cố", isPresented: Binding(get: { store.failure != nil }, set: { if !$0 { store.failure = nil } })) {
            Button("Đóng", role: .cancel) {}
        } message: {
            Text(store.failure ?? "")
        }
        .alert("Đã xóa hóa đơn", isPresented: Binding(get: { store.deletedBill != nil }, set: { _ in }),
               presenting: store.deletedBill) { bill in
            Button("Hoàn tác") {
                if store.undoDeletion() { router.show(bill: bill.uid) }
            }
            Button("Xong", role: .cancel) { store.closeDeletion() }
        } message: { bill in
            Text("\(bill.room.name) • \(Day.display(bill.m))")
        }
        .onChange(of: router.dueToOpen, initial: true) { _, due in open(due) }
        .onChange(of: phase, initial: true) { _, phase in
            if phase != .inactive { Task { await store.syncReminders() } }
            if phase == .active { Task { await DriveBackup.shared.runIfDue() } }
        }
    }

    /// Mở tab Điện nước đúng kỳ và đúng phòng của lời nhắc.
    private func open(_ due: String?) {
        guard let due else { return }
        router.dueToOpen = nil
        guard Day.isValid(due), let month = Month(due) else { return }
        store.month = month
        router.sheet = nil
        router.tab = .meters
        router.targetRoom = store.book.firstUnrecorded(due: due)?.id
    }
}

private struct SheetContent: View {
    @Environment(Store.self) private var store
    let sheet: AppSheet

    var body: some View {
        switch sheet {
        case .room(let id): RoomForm(room: id.flatMap(store.book.room), book: store.book)
        case .bill: BillForm(editing: nil)
        case .editBill(let id): if let bill = store.book.bill(id) { BillForm(editing: bill) }
        case .period(let id): if let bill = store.book.bill(id) { PeriodForm(bill: bill) }
        case .review: ReviewForm()
        case .cost(let id): CostForm(cost: store.book.costs.first { $0.uid == id }, month: store.month)
        case .info: InfoForm(title: store.book.title, info: store.book.info)
        case .transfer: TransferForm(info: store.book.info)
        case .schedule: ScheduleForm(book: store.book)
        case .driveConnect: DriveConnectForm()
        case .driveRestore: DriveRestoreForm()
        case .driveHistory: DriveHistoryForm()
        case .payment(let id): if let bill = store.book.bill(id) { PaymentForm(bill: bill) }
        case .adjust(let id): if let bill = store.book.bill(id) { AdjustForm(bill: bill) }
        case .memo(let id): if let bill = store.book.bill(id) { MemoForm(bill: bill) }
        }
    }
}

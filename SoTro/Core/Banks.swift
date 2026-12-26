import Foundation

struct Bank: Identifiable, Hashable {
    let bin: String
    let name: String
    var id: String { bin }
}

extension Bank {
    /// Mã BIN dùng ngoại tuyến, lấy từ api.vietqr.io/v2/banks (bản Android 1.2, ngày 26/12/2026).
    static let all: [Bank] = [
        Bank(bin: "970425", name: "ABBANK"),
        Bank(bin: "970416", name: "ACB"),
        Bank(bin: "970405", name: "Agribank"),
        Bank(bin: "970409", name: "BacABank"),
        Bank(bin: "970438", name: "BaoVietBank"),
        Bank(bin: "970418", name: "BIDV"),
        Bank(bin: "546034", name: "CAKE"),
        Bank(bin: "970444", name: "CBBank"),
        Bank(bin: "422589", name: "CIMB"),
        Bank(bin: "970446", name: "COOPBANK"),
        Bank(bin: "970431", name: "Eximbank"),
        Bank(bin: "970437", name: "HDBank"),
        Bank(bin: "970434", name: "IndovinaBank"),
        Bank(bin: "668888", name: "KBank"),
        Bank(bin: "970452", name: "KienLongBank"),
        Bank(bin: "970463", name: "KookminHCM"),
        Bank(bin: "970462", name: "KookminHN"),
        Bank(bin: "970449", name: "LPBank"),
        Bank(bin: "970422", name: "MBBank"),
        Bank(bin: "970414", name: "MBV"),
        Bank(bin: "970426", name: "MSB"),
        Bank(bin: "970428", name: "NamABank"),
        Bank(bin: "970419", name: "NCB"),
        Bank(bin: "970448", name: "OCB"),
        Bank(bin: "970430", name: "PGBank"),
        Bank(bin: "970412", name: "PVcomBank"),
        Bank(bin: "970403", name: "Sacombank"),
        Bank(bin: "970400", name: "SaigonBank"),
        Bank(bin: "970429", name: "SCB"),
        Bank(bin: "970440", name: "SeABank"),
        Bank(bin: "970443", name: "SHB"),
        Bank(bin: "970424", name: "ShinhanBank"),
        Bank(bin: "970407", name: "Techcombank"),
        Bank(bin: "963388", name: "Timo"),
        Bank(bin: "970423", name: "TPBank"),
        Bank(bin: "546035", name: "Ubank"),
        Bank(bin: "970441", name: "VIB"),
        Bank(bin: "970427", name: "VietABank"),
        Bank(bin: "970433", name: "VietBank"),
        Bank(bin: "970454", name: "VietCapitalBank"),
        Bank(bin: "970436", name: "Vietcombank"),
        Bank(bin: "970415", name: "VietinBank"),
        Bank(bin: "970432", name: "VPBank"),
        Bank(bin: "970457", name: "Woori"),
    ]

    static func named(_ bin: String) -> String? {
        all.first { $0.bin == bin }?.name
    }
}

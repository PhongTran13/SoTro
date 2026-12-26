import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// Vẽ hóa đơn giấy, cùng bố cục với bản Android: khổ ngang 1140 điểm ảnh, chữ Times New Roman.
struct InvoiceImage {
    private enum Weight { case regular, bold, italic }
    private enum Align { case left, center, right }

    private static let width: CGFloat = 1140
    private static let left: CGFloat = 48
    private static let right: CGFloat = 1092
    private static let ink = UIColor(red: 0x10 / 255, green: 0x24 / 255, blue: 0x27 / 255, alpha: 1)
    private static let green = UIColor(red: 0x08 / 255, green: 0x77 / 255, blue: 0x64 / 255, alpha: 1)

    /// Các bước vẽ được gom lại trước, vì chỉ biết chiều cao ảnh sau khi xếp chữ xong.
    private var steps: [(CGContext) -> Void] = []

    static func render(_ bill: Bill, payment: Payment?, receiver: Info) -> UIImage {
        var page = InvoiceImage()
        let bottom = page.layout(bill, payment: payment, receiver: receiver)
        let size = CGSize(width: width, height: bottom + 50)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            context.cgContext.setLineWidth(3)
            page.steps.forEach { $0(context.cgContext) }
        }
    }

    // MARK: Bố cục

    private mutating func layout(_ bill: Bill, payment: Payment?, receiver: Info) -> CGFloat {
        let info = bill.info, room = bill.room, cost = bill.charges
        let left = Self.left, right = Self.right

        var y: CGFloat = 38
        let header = [
            info.title,
            info.address.isEmpty ? "" : "Địa chỉ: \(info.address)",
            info.site.isEmpty ? "" : "Website: \(info.site)",
            info.tel.isEmpty ? "" : "Số điện thoại: \(info.tel)",
        ]
        for text in header where !text.isEmpty {
            y = block(text, x: 240, y: y, width: right - 240, align: .right, weight: .bold)
        }
        y = block("HÓA ĐƠN", x: left, y: y + 15, width: right - left, align: .center, weight: .bold, size: 41)
        let place = [room.name, room.address.isEmpty ? info.address : room.address].filter { !$0.isEmpty }
        y = block(place.joined(separator: ", "), x: left, y: y, width: right - left, align: .center, weight: .bold)
        y = block("Từ ngày \(Day.display(bill.from)) đến ngày \(Day.display(bill.to))",
                  x: left, y: y + 6, width: right - left, align: .center, weight: .italic)
        y = max(block("Người thuê: \(room.person)", x: left + 10, y: y, width: 595, weight: .bold),
                block("Số hóa đơn: \(bill.number)", x: 675, y: y, width: 410))
        y = max(block("Điện thoại: \(room.phone)", x: left + 10, y: y, width: 595),
                block("Ngày tạo: \(Day.display(bill.created))", x: 675, y: y, width: 410)) + 10

        y = row(["Tên", "Số lượng", "Đơn giá", "Thành tiền"], y: y, header: true)
        y = row(["Tiền phòng (\(Day.display(bill.from)) - \(Day.display(bill.to)))", "1",
                 Money.text(room.rent), Money.text(room.rent)], y: y)
        y = row([meterLine("Điện", bill, old: room.e, new: bill.ne), "\(cost.electricUsed)",
                 Money.text(room.electric), Money.text(cost.electric)], y: y)
        y = row([meterLine("Nước", bill, old: room.w, new: bill.nw), "\(cost.waterUsed)",
                 Money.text(room.water), Money.text(cost.water)], y: y)
        if room.fee > 0 {
            y = row(["Dịch vụ", "1", Money.text(room.fee), Money.text(room.fee)], y: y)
        }
        y = row(["Tổng cộng", Money.text(bill.total)], y: y, total: true)
        y += 15

        var note = block("Tiền bằng chữ: \(Money.words(bill.total))", x: left + 8, y: y, width: 500)
        note = block("Lời nhắn: \(bill.note)", x: left + 8, y: note, width: 500)
        note = block("Cách thức đóng tiền: \(info.method.isEmpty ? Info.defaultMethod : info.method)",
                     x: left + 8, y: note + 28, width: 500, weight: .bold, size: 33)
        // Hóa đơn từ phiên bản cũ chỉ có tài khoản dạng chữ, chưa có mã ngân hàng.
        if payment == nil, bill.due > 0, info.bin.isEmpty, receiver.bin.isEmpty {
            let account = [("Số TK", info.account), ("Chủ TK", info.holder), ("Ngân hàng", info.bank), ("Nội dung", bill.memo)]
            for (label, value) in account where !value.isEmpty {
                note = block("\(label): \(value)", x: left + 8, y: note, width: 500, size: 33)
            }
        }

        var bottom = note
        let signatures: [(CGFloat, String, String)] = [
            (575, "Khách đóng tiền", room.person), (840, "Người lập phiếu", info.owner),
        ]
        for (x, role, name) in signatures {
            var line = block(role, x: x, y: y, width: 245, align: .center, weight: .bold, size: 34)
            line = block("(ký và ghi rõ họ tên)", x: x, y: line, width: 245, align: .center, weight: .italic, size: 33)
            bottom = max(bottom, block(name, x: x, y: line + 140, width: 245, align: .center, weight: .bold, size: 34))
        }
        if bill.paid > 0 {
            bottom = block("Đã thu: \(Money.text(bill.paid)) đ     •     Còn lại: \(Money.text(bill.due)) đ",
                           x: left, y: bottom + 18, width: right - left, weight: .bold)
        }
        if let payment { bottom = transfer(payment, below: bottom) }
        return bottom
    }

    private func meterLine(_ name: String, _ bill: Bill, old: Int, new: Int) -> String {
        "\(name) (\(Day.display(bill.readFrom)): \(old) - \(Day.display(bill.readTo)): \(new))"
    }

    private mutating func row(_ cells: [String], y top: CGFloat, header: Bool = false, total: Bool = false) -> CGFloat {
        let edges: [CGFloat] = total ? [Self.left, 895, Self.right] : [Self.left, 555, 680, 895, Self.right]
        var bottom = top
        for (index, cell) in cells.enumerated() {
            let align: Align = header ? .center : index == 0 ? .left : index == 1 && !total ? .center : .right
            bottom = max(bottom, block(cell, x: edges[index] + 10, y: top + 5, width: edges[index + 1] - edges[index] - 20,
                                       align: align, weight: header || total ? .bold : .regular, size: 34))
        }
        bottom += 7
        for index in cells.indices {
            let frame = CGRect(x: edges[index], y: top, width: edges[index + 1] - edges[index], height: bottom - top)
            steps.append { context in
                context.setStrokeColor(Self.ink.cgColor)
                context.stroke(frame)
            }
        }
        return bottom
    }

    private mutating func transfer(_ payment: Payment, below bottom: CGFloat) -> CGFloat {
        let top = bottom + 32, side: CGFloat = 510
        let code = QRCode.image(for: payment.code)
        steps.append { context in
            context.setFillColor(Self.green.cgColor)
            context.fill(CGRect(x: 48, y: top, width: 1044, height: 4))
            guard let code else { return }
            // Ảnh gốc có sẵn viền trắng 1 ô; chừa đủ 4 ô trắng mỗi phía để máy quét đọc tốt.
            let modules = CGFloat(code.width)
            let module = (side / (modules + 6)).rounded(.down)
            let edge = module * modules, inset = ((side - edge) / 2).rounded(.down)
            context.interpolationQuality = .none
            UIImage(cgImage: code).draw(in: CGRect(x: 48 + inset, y: top + 18 + inset, width: edge, height: edge))
        }
        var y = top + 44
        let lines: [(String, CGFloat, Weight, CGFloat)] = [
            ("QUÉT MÃ CHUYỂN KHOẢN", 33, .bold, 6),
            (Money.cash(payment.due), 49, .bold, 12),
            (payment.bank, 35, .bold, 0),
            (payment.account, 38, .bold, 0),
            (payment.holder, 33, .regular, 22),
            ("Nội dung chuyển khoản", 31, .regular, 0),
            (payment.memo, 34, .bold, 0),
        ]
        for (text, size, weight, gap) in lines {
            y = block(text, x: 583, y: y, width: 505, weight: weight, size: size) + gap
        }
        return max(y, top + 18 + side)
    }

    // MARK: Chữ

    /// Xếp chữ xuống dòng theo từ, trả về vị trí ngay dưới khối chữ.
    private mutating func block(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat, align: Align = .left,
                                weight: Weight = .regular, size: CGFloat = 35) -> CGFloat {
        let font = Self.font(weight, size)
        func measure(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }

        var lines: [String] = []
        var line = ""
        for word in text.split(whereSeparator: \.isWhitespace) {
            let longer = line.isEmpty ? String(word) : line + " " + word
            if !line.isEmpty, measure(longer) > width {
                lines.append(line)
                line = String(word)
            } else {
                line = longer
            }
        }
        lines.append(line)

        var top = y
        for line in lines {
            // Một từ dài hơn cả cột thì thu nhỏ cho vừa.
            let natural = measure(line)
            let fitted = natural > width ? Self.font(weight, size * width / natural) : font
            let actual = min(natural, width)
            let offset: CGFloat = switch align {
            case .left: 0
            case .center: (width - actual) / 2
            case .right: width - actual
            }
            let origin = CGPoint(x: x + offset, y: top + size - fitted.ascender)
            steps.append { _ in
                (line as NSString).draw(at: origin, withAttributes: [.font: fitted, .foregroundColor: Self.ink])
            }
            top += (size * 1.46).rounded()
        }
        return top
    }

    private static func font(_ weight: Weight, _ size: CGFloat) -> UIFont {
        let name = switch weight {
        case .regular: "TimesNewRomanPSMT"
        case .bold: "TimesNewRomanPS-BoldMT"
        case .italic: "TimesNewRomanPS-ItalicMT"
        }
        return UIFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: weight == .bold ? .bold : .regular)
    }
}

enum QRCode {
    /// Mỗi điểm ảnh là một ô của mã, có viền trắng 1 ô.
    static func image(for text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }
}

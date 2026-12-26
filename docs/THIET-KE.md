# Sổ Trọ cho iOS – thiết kế

## Mục đích
Bản iOS tương đương Sổ Trọ 1.2 trên Android (`vn.troviet.sotro`): sổ quản lý nhà trọ cho chủ nhà, dùng hoàn toàn ngoại tuyến, không tài khoản, không máy chủ.

## Bản Android làm gì
APK là một WebView chạy HTML/JS (khoảng 1.000 dòng) cộng lớp Java mỏng cho lưu trữ, chia sẻ, thông báo.

| Phần | Quy tắc |
| --- | --- |
| Phòng | Giá thuê, khách, điện thoại, giá điện/nước, chỉ số cũ, cọc, dịch vụ, ngày vào/hết hạn, ngày ghi riêng. Tên không trùng. |
| Điện nước | Nhập nháp theo tháng, tự lưu. Nháp mất hiệu lực khi khách hoặc chỉ số cũ thay đổi. |
| Hóa đơn | Phòng + dịch vụ + (mới − cũ) × đơn giá. Mỗi phòng một hóa đơn mỗi kỳ, không lập lùi kỳ. Lập xong thì chỉ số mới thành chỉ số cũ. |
| Thu tiền | Thu từng phần, điều chỉnh. Chỉ hủy được hóa đơn mới nhất chưa thu tiền; hủy thì hoàn chỉ số. |
| QR | Chuẩn VietQR/NAPAS, chỉ tính phần còn thiếu, dưới 500 triệu, nội dung tối đa 25 ký tự không dấu. |
| Nhắc lịch | 08:00, trước ngày ghi 2 ngày, gộp các phòng cùng ngày. |
| Sao lưu | Một tệp JSON, `v: 1`. |

## Các hướng đã cân nhắc
1. **SwiftUI gốc (đã chọn).** Đúng chuẩn iPhone, có thông báo. Phải viết lại và phải biên dịch trên macOS.
2. Web app từ Safari: không cần Mac, nhưng không tự nhắc được lúc 08:00.
3. Bọc mã web cũ: ít việc, nhưng giao diện vẫn là Android.

## Quyết định
- iOS 17 trở lên, SwiftUI, không thư viện ngoài. QR dùng CoreImage.
- Giữ nguyên định dạng JSON để chuyển dữ liệu **hai chiều** Android ↔ iOS.
- Năm tab như bản gốc: Tổng quan, Phòng, Điện nước, Hóa đơn, Thu chi. Cài đặt mở từ Tổng quan.
- Biểu mẫu là sheet, mỗi lúc chỉ một sheet. Chi tiết hóa đơn là trang đẩy, vuốt để quay lại.
- Dùng thành phần hệ thống nên tự có Dark Mode, cỡ chữ động, VoiceOver, Liquid Glass (iOS 26+).
- Màu thương hiệu xanh lá giữ từ bản gốc, có biến thể sáng/tối. Trạng thái luôn có chữ và biểu tượng, không chỉ có màu.

## Khác bản Android
- iOS không chạy mã khi đến giờ nhắc, nên app đặt sẵn lịch nhắc cho 12 tháng tới và tính lại mỗi khi dữ liệu đổi.
- iOS không cần quyền "báo thức chính xác", nên bỏ bước đó.
- Lưu lỗi thì giữ dữ liệu cũ trên màn hình thay vì tải lại app.
- Tệp dữ liệu hỏng được giữ riêng, không ghi đè.

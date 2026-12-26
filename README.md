# Sổ Trọ cho iPhone

Bản iOS của Sổ Trọ 1.4.1, viết bằng SwiftUI. Chạy trên iOS 17 trở lên, dùng ngoại tuyến, không có thư viện ngoài. Thiết kế và các điểm khác bản Android nằm trong [docs/THIET-KE.md](docs/THIET-KE.md).

## 1. Biên dịch không cần máy Mac

Apple chỉ cho biên dịch app iOS trên macOS. Dự án có sẵn cấu hình để GitHub làm việc đó.

1. Tạo một kho **trống** trên GitHub, chọn Private nếu không muốn công khai mã.
2. Mở PowerShell trong thư mục `SoTro-iOS` và chạy lần lượt (thay địa chỉ kho của bạn):

   ```powershell
   git init -b main
   git add .
   git commit -m "Sổ Trọ cho iOS"
   git remote add origin https://github.com/TEN-CUA-BAN/so-tro-ios.git
   git push -u origin main
   ```

3. Trên GitHub mở tab **Actions**, chờ lượt chạy "Biên dịch iOS" xong rồi tải hai tệp ở cuối trang:
   - `SoTro-ipa`: app chưa ký, dùng ở bước 2.
   - `man-hinh`: ảnh chụp các màn hình ở chế độ sáng, tối, chữ lớn.

Nếu lượt chạy báo đỏ, lỗi hiện ngay ở mục Annotations trên trang của lượt chạy đó.

Kho Private dùng số phút Actions miễn phí hằng tháng, và máy macOS trừ phút nhanh hơn máy Linux nhiều lần. Kho Public thì không trừ.

## 2. Cài lên iPhone

| Cách | Chi phí | Lưu ý |
| --- | --- | --- |
| Ký bằng Apple ID thường, qua Sideloadly hoặc AltStore trên Windows | Miễn phí | App hết hạn sau 7 ngày, phải ký lại. Hợp để dùng thử. |
| Tài khoản Apple Developer, phát hành qua TestFlight hoặc App Store | 99 USD mỗi năm | Dùng lâu dài. Cần điền Team và ký bản phát hành. |
| Có máy Mac | Miễn phí | Mở `SoTro.xcodeproj` bằng Xcode 16 trở lên, chọn Team trong Signing & Capabilities, bấm Run. |

Khi tự ký, bật **Cài đặt → Quyền riêng tư & Bảo mật → Chế độ nhà phát triển** trên iPhone. Các công cụ tự ký là phần mềm của bên thứ ba và cần đăng nhập Apple ID, nên dùng một Apple ID phụ.

Gỡ app là mất dữ liệu. Hãy xuất bản sao lưu trước khi gỡ.

## 3. Chuyển dữ liệu từ Android

Nếu đang dùng tệp `.sotro` trên Google Drive (từ bản 1.4): iPhone → Cài đặt → Khôi phục từ Google Drive, rồi nhập mật khẩu sao lưu. Nếu không, chuyển bằng tệp JSON:

1. Android: Cài đặt → Xuất bản sao lưu.
2. Đưa tệp `.json` sang iPhone (Zalo, email, Drive) và lưu vào app Tệp.
3. iPhone: Tổng quan → bánh răng → Khôi phục từ tệp.

Nếu trước đó đã bật QR, app sẽ yêu cầu xác nhận lại tài khoản nhận tiền. Chiều ngược lại cũng dùng được.

## Cấu trúc

- `SoTro/Core`: dữ liệu và quy tắc tính, không phụ thuộc giao diện.
- `SoTro/Services`: lưu tệp, thông báo, vẽ ảnh hóa đơn.
- `SoTro/Screens`, `SoTro/Components`: giao diện.
- `SoTroTests`: `ParityTests` so kết quả với mã gốc trong APK, `RulesTests` kiểm tra quy tắc riêng.

Mã ứng dụng hiện là `vn.troviet.sotro`, lấy theo bản Android. Đổi `PRODUCT_BUNDLE_IDENTIFIER` nếu bạn phát hành dưới tên khác.

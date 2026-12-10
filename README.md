# 🖨️ Printer Auto\-Installer v3.0

Công cụ tự động hóa triển khai, quản lý cấu hình và khắc phục sự cố máy in cho hệ thống máy trạm Windows 10/11 \(x64\). Hỗ trợ đầy đủ 4 giao thức kết nối phổ biến trong môi trường doanh nghiệp và y tế: **LAN \(TCP/IP\)**, **USB trực tiếp**, **SMB Share**, và **LPD/LPR Server**.

---

## 📁 Kiến trúc thư mục \(Flat Architecture\)

Công cụ được thiết kế theo cấu trúc phẳng tại thư mục gốc để tối ưu khả năng di động \(Portable\), dễ sao chép qua USB hoặc đồng bộ qua Git/mạng nội bộ:

```text
Printer-AutoInstaller/
├── Install-Printer.bat      # Tệp thực thi chính (Polyglot BAT + PowerShell, tự nâng quyền UAC)
├── Scan-Drivers.ps1         # Module quét thư mục Drivers\ và cấu hình printers.json tương tác
├── Fix-SmbPrint.ps1         # Module độc lập xử lý lỗi chia sẻ máy in (RPC & SMB Guest)
├── printers.json            # Tệp lưu trữ cấu hình danh sách máy in (tự sinh khi quét/thêm)
├── install_log.txt          # Nhật ký triển khai và lỗi theo từng máy trạm (tự sinh)
└── Drivers/                 # Thư mục chứa các gói driver máy in (giải nén sẵn file .inf)
    ├── Canon-LBP2900/
    ├── HP-LaserJet-M211/
    └── ...
```

---

## ⌨️ Bảng phím tắt chức năng \(Menu v3.0\)

Sau khi chạy `Install-Printer.bat`, kỹ thuật viên có thể thao tác nhanh qua các phím chức năng sau:

### 1. Cài đặt máy in

| Phím | Chức năng | Mô tả chi tiết |
| --- | --- | --- |
| **`[1]`**** – ****`[N]`** | **Cài đặt 1 máy in** | Nhập số thứ tự tương ứng trên danh sách để cài đặt đơn lẻ máy in đó và tùy chọn in trang thử nghiệm \(Test Page\). |
| **`[A]`** | **Cài đặt hàng loạt** | Tự động cài đặt **tất cả** các máy in mạng \(`LAN`, `SHARE`, `LPD`\) có trong `printers.json` \(tự động bỏ qua máy `USB`\). |

### 2. Quản lý cấu hình \(`printers.json`\)

| Phím | Chức năng | Mô tả chi tiết |
| --- | --- | --- |
| **`[S]`** | **Quét thư mục ****`Drivers\`** | Gọi module `Scan-Drivers.ps1` để quét tệp `.inf` \(64\-bit\), lọc model, đặt tên hiển thị và chọn kiểu kết nối \(`LAN`/`USB`/`SHARE`/`LPD`\) tương tác. |
| **`[M]`** | **Thêm máy in ****`SHARE`** | Khai báo nhanh máy in chia sẻ qua mạng \(`\\MayChu\TenShare`\) mà không cần có bộ driver trong `Drivers\`. Hỗ trợ nhập IP để tự dò qua `net view`. |
| **`[E]`** | **Sửa thông số máy in** | Chỉnh sửa nhanh tên hiển thị, địa chỉ IP, đường dẫn Share, hàng đợi LPD hoặc đặt làm máy in mặc định ngay trên CLI. |
| **`[D]`** | **Xóa khỏi danh sách** | Gỡ bỏ 1 cấu hình máy in không còn sử dụng khỏi tệp `printers.json`. |
| **`[P]`** | **Đóng gói ****`Drivers.zip`** | Tự động gom và nén các thư mục driver đang khai báo trong `printers.json` thành tệp `Drivers.zip` gọn nhẹ để lưu trữ hoặc phát hành. |
| **`[T]`** | **Kiểm tra kết nối mạng** | Kiểm tra hàng loạt trạng thái `ONLINE` / `OFFLINE` của toàn bộ máy in qua ICMP Ping và kiểm tra cổng dịch vụ \(`9100`, `515`, `445`\). |
<!-- nme:-,172,- -->

### 3. Hệ thống & Print Spooler

| Phím | Chức năng | Mô tả chi tiết |
| --- | --- | --- |
| **`[R]`** | **Gỡ bỏ sạch trên Windows** | Liệt kê máy in đang cài trên máy trạm hiện tại để xóa máy in, dọn cổng `IP_`/`LPR_` thừa và tùy chọn xóa gói driver khỏi Driver Store. |
| **`[C]`** | **Xóa kẹt lệnh in** | Dừng dịch vụ `Spooler`, xóa toàn bộ tệp hàng đợi trong `System32\spool\PRINTERS` và khởi động lại dịch vụ. |
| **`[F]`** | **Fix lỗi Share & SMB** | Gọi module `Fix-SmbPrint.ps1` để vá lỗi kết nối máy in chia sẻ Windows \(`0x0000011b`, `0x00000709`\) và bật `AllowInsecureGuestAuth`. |
| **`[0]`** | **Thoát** | Đóng chương trình. |

---

## 🚀 Hướng dẫn triển khai nhanh cho Kỹ thuật viên

### Bước 1: Chuẩn bị gói công cụ \(Thực hiện 1 lần trên máy Admin\)

1. Tải bộ driver chuẩn 64\-bit của từng dòng máy in, giải nén vào các thư mục con bên trong `Drivers\` \(đảm bảo nhìn thấy tệp `.inf`\).
2. Nhấp đúp chạy **`Install-Printer.bat`** \(tự động yêu cầu quyền Administrator\).
3. Nhấn phím **`S`** để quét thư mục `Drivers\`:
    - Xác nhận `Y` với tệp `.inf` cần dùng \(`N` với tệp thừa như Fax/PostScript nếu không cần\).
    - Nhập tên gợi nhớ cho máy in \(hoặc nhấn `Enter` để giữ tên chuẩn của hãng\).
    - Chọn kiểu kết nối \(`[1] LAN`, `[2] USB`, `[3] SHARE`, `[4] LPD`\) và nhập IP/Queue tương ứng.
4. Nếu có máy in chia sẻ từ máy trạm khác, nhấn phím `M`→ chọn `[1]`, nhập IP máy trạm đó để công cụ tự quét danh sách Share và lưu vào `printers.json`.
5. Nhấn phím **`P`** để nén gọn các driver đang dùng thành `Drivers.zip` phục vụ lưu trữ hoặc đẩy lên kho nội bộ.

### Bước 2: Triển khai xuống máy trạm người dùng

1. Sao chép thư mục `Printer-AutoInstaller` vào máy trạm \(hoặc chạy trực tiếp từ USB / ổ mạng\).
2. Chạy **`Install-Printer.bat`**.
3. Nhấn phím **`T`** để kiểm tra nhanh tình trạng kết nối mạng tới các máy in \(tùy chọn\).
4. Nhập **số thứ tự** máy in cần cài cho bàn làm việc đó \(hoặc nhấn **`A`** để cài toàn bộ máy in mạng\), sau đó chọn **`Y`** khi được hỏi in trang thử nghiệm \(`Test Page`\) để bàn giao.

---

## 🛠️ Xử lý sự cố thường gặp

- **Không kết nối được máy in Share \(****`0x0000011b`**** hoặc ****`0x00000709`****\):** Nhấn phím **`F`** trên máy trạm \(và cả máy chủ đang chia sẻ máy in nếu cần\), sau đó thực hiện cài lại máy in.
- **Máy in USB báo lỗi không tìm thấy cổng ****`USB00x`****:** Đảm bảo cáp USB đã cắm chặt vào máy tính, máy in đã bật nguồn và Windows đã nhận diện thiết bị trong *Device Manager* trước khi bấm cài đặt.
- **Kiểm tra lịch sử cài đặt:** Mở tệp `install_log.txt` tại thư mục gốc để xem chi tiết thời gian, tên máy trạm và thông báo lỗi \(nếu có\).
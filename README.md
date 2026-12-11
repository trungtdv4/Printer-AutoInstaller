# 🖨️ Printer Auto\-Installer \(v3.4\)

> **Hệ thống tự động hóa cài đặt, cấu hình và khắc phục sự cố máy in doanh nghiệp trên Windows 10/11** — Vận hành theo kiến trúc **Thin\-App** \(Thực thi trực tiếp qua máy chủ nội bộ **IIS** kết hợp kho lưu trữ Driver tập trung qua **SMB Share**\).

---

## 🌟 Tính năng nổi bật

- **Đa giao thức kết nối:** Hỗ trợ toàn diện 4 mô hình máy in phổ biến trong văn phòng/doanh nghiệp:
    - **`LAN`**** \(Standard TCP/IP\):** Tự động tạo cổng mạng, nạp Driver `.inf` vào Driver Store và khởi tạo máy in.
    - **`USB`**** \(Direct\):** Nạp sẵn Driver vào hệ thống, tự động nhận diện cổng `USB00x` hoặc kích hoạt Plug & Play ngay khi cắm cáp.
    - **`SHARE`**** \(SMB Shared Printer\):** Hỗ trợ quét tự động danh sách máy in đang chia sẻ trên máy chủ \(`net view`\), tự động nạp Credential \(`cmdkey` \+ `IPC$`\) và vá lỗi chia sẻ máy in Windows \(`0x0000011b`, `0x00000709`, `0x00000040`\).
    - **`LPD`**** \(LPR Port Monitor\):** Tự động kích hoạt tính năng *LPR Port Monitor* trên Windows và ánh xạ hàng đợi in \(`Queue`\).
- **Bảo mật xác thực thông minh:**
    - Kho Driver dùng chung \(`\\<Server-IP>\Drivers`\) sử dụng phiên xác thực tạm thời trên RAM \(`net use IPC$`\), **không lưu mật khẩu** trên máy trạm.
    - Máy in chia sẻ \(`SHARE`\) tự động lưu thông tin đăng nhập an toàn vào Windows Credential Manager để không bị mất kết nối sau khi khởi động lại.
- **Quản trị cấu hình động \(****`printers.json`****\):**
    - Tự động sắp xếp danh sách máy in theo thứ tự bảng chữ cái \(**A → Z**\).
    - Quét thư mục Driver `.inf` \(64\-bit, `Class=Printer`\) và cho phép thêm nhiều cấu hình từ cùng một dòng máy \(phục vụ triển khai cùng model cho nhiều phòng ban qua LAN hoặc USB\).
- **Chẩn đoán & Kiểm thử tức thì:**
    - **`[T]`**** Test kết nối toàn diện:** Kiểm tra Ping \+ cổng TCP \(`9100`/`515`\) cho máy in mạng, kiểm tra host cho máy Share, và kiểm tra trạng thái cổng `USB00x` / `WorkOffline` cho máy in USB.
    - **`[P]`**** In trang thử \(Test Page\):** Gửi lệnh in thử tới bất kỳ máy in nào trên Windows \(hỗ trợ chọn nhanh máy in mặc định `[D]`\).
    - **`[F]`**** Fix lỗi chia sẻ SMB/RPC:** Tự động tinh chỉnh Registry và khởi động lại dịch vụ *Print Spooler*.

---

## 🏗️ Cấu trúc dự án

```text
Printer-Auto-Installer/
├── Install-Printer.bat      # Tệp thực thi chính (Polyglot Batch/PowerShell, tự nâng quyền Admin)
├── Scan-Drivers.ps1         # Module quét tệp .inf trong kho Drivers và xuất cấu hình ra JSON
├── Fix-SmbPrint.ps1         # Module khắc phục lỗi kết nối máy in chia sẻ qua mạng (SMB/RPC)
├── Masked-Password.ps1      # Module hỗ trợ nhập mật khẩu ẩn ký tự (*) trên Console
├── Deploy-To-IIS.ps1        # Script tự động đóng gói và đẩy bộ công cụ lên thư mục IIS
├── printers.json            # Tệp lưu trữ danh sách cấu hình máy in (tự động sắp xếp A-Z)
├── Drivers/                 # Kho lưu trữ các gói Driver (.inf, .cat, DLL) phân theo từng dòng máy
└── README.md                # Tài liệu hướng dẫn sử dụng
```

---

## 🚀 Hướng dẫn triển khai & Sử dụng

### 1. Chuẩn bị kho Driver & Máy chủ IIS

1. Chép các gói Driver đã giải nén đầy đủ \(bao gồm tệp `.inf`, `.cat` và thư mục kiến trúc `x64`/`WINX64`\) vào thư mục `Drivers/` trên máy chủ chia sẻ nội bộ \(ví dụ: `\\192.168.3.15\Drivers`\).
2. Mở tệp `Install-Printer.bat`, cập nhật địa chỉ IP máy chủ của bạn tại dòng:
  $IisServerIP = "192.168.3.15"
3. Chạy `Install-Printer.bat` trên máy quản trị, nhấn phím **`[S]`** để quét kho Driver và tạo danh sách máy in vào tệp `printers.json` \(hoặc nhấn **`[M]`** để thêm máy in Share\).
4. Đẩy bộ mã nguồn và `printers.json` lên thư mục Web của IIS.

### 2. Chạy trên máy trạm \(Không cần cài đặt\)

Mở **PowerShell** trên máy tính nhân viên và thực thi lệnh tải chạy trực tiếp từ máy chủ nội bộ \(hoặc chạy trực tiếp tệp `Install-Printer.bat`\):

```powershell
# Ví dụ tải và giải nén gói công cụ từ IIS nội bộ về thư mục tạm rồi khởi chạy
$url = "http://192.168.3.15/PrinterInstaller/Printer-Installer.zip"
$zip = "$env:TEMP\Printer-Installer.zip"
$dir = "$env:TEMP\Printer-Installer"
Invoke-WebRequest -Uri $url -OutFile $zip
Expand-Archive -Path $zip -DestinationPath $dir -Force
Start-Process -FilePath "$dir\Install-Printer.bat"
```

---

## 🎮 Bảng phím tắt chức năng

| Phím | Chức năng | Mô tả chi tiết |
| --- | --- | --- |
| **`1 - N`** | **Cài máy in lẻ** | Cài đặt máy in tương ứng với số thứ tự trong danh sách `printers.json`. |
| **`A`** | **Cài tất cả** | Tự động cài đặt hàng loạt toàn bộ máy in có trong danh sách cấu hình. |
| **`S`** | **Quét Driver** | Quét toàn bộ tệp `.inf` trong kho `Drivers` để thêm mới hoặc gộp cấu hình máy in. |
| **`M`** | **Thêm máy Share** | Nhập IP máy chủ chia sẻ, xác thực tài khoản và quét tự động tên máy in Share. |
| **`P`** | **In Test Page** | Chọn máy in trên Windows \(hoặc nhấn `[D]` cho máy mặc định\) để in trang kiểm tra. |
| **`T`** | **Test kết nối** | Kiểm tra trạng thái Online/Offline, cổng mạng `9100`/`515` và kết nối cáp `USB00x`. |
| **`D`** | **Xóa khỏi JSON** | Gỡ bỏ một cấu hình máy in khỏi tệp `printers.json`. |
| **`U`** | **Gỡ máy in Windows** | Gỡ bỏ máy in đã cài đặt khỏi hệ điều hành Windows hiện tại. |
| **`F`** | **Fix SMB/RPC** | Sửa lỗi chặn kết nối máy in mạng nội bộ Windows 10/11 và khởi động lại Spooler. |
| **`Z`** | **Đóng gói Drivers** | Nén toàn bộ thư mục `Drivers` thành tệp `Drivers.zip` phục vụ sao lưu/triển khai. |
| **`0`** | **Thoát** | Đóng chương trình. |

---

## 💡 Lưu ý kỹ thuật

- **Nhật ký hoạt động \(Logging\):** Mọi thao tác cài đặt và mã lỗi hệ thống đều được ghi nhận chi tiết tại tệp `Install-Printer.log` nằm cùng thư mục chạy công cụ.

---

Designed & Maintained by [**trungtdv4@gmail.com**](mailto:trungtdv4@gmail.com). All Rights Reserved.
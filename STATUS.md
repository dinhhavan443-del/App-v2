# STATUS

## Phiên bản hiện tại: 2.0.0 (build 3)

### Đã làm trong bản này
- Viết lại toàn bộ giao diện theo hướng **menu trượt + 7 màn hình** (Tổng quan, Aim Core, ESP/Radar, Patch 3105, Tệp của tôi, Hệ thống, Hướng dẫn), giữ bảng màu Cyber Neon Pedinhios.
- Bỏ toàn bộ chỗ báo sai: không còn "đã kết nối thành công", không còn "thiếu quyền" bịa.
  Mọi dòng trạng thái lấy từ `CapabilityProbe` đo thật (sandbox, task_for_pid, kernel RW,
  container game, app đã cài).
- `ContainerAccess` hỏi container thật qua `LSApplicationWorkspace`; không mở được thì trả nil
  và giao diện hiện "CHƯA TRUY CẬP ĐƯỢC" + lý do.
- `PDInstallProbe` có bước **hiệu chuẩn**: nếu API không nhận ra chính app này thì trả "unavailable"
  → app hiện "KHÔNG XÁC ĐỊNH", không đoán.
- Tích hợp bộ đọc/ghi gói `.3105` (định dạng của bản gốc, kèm 4 gói mẫu trong Resources/Patches),
  có sao lưu trước khi ghi và hoàn tác được.
- Chọn tệp bằng `UIDocumentPicker` (Files), lưu vào thư mục riêng, chia sẻ/xoá, giới hạn đuôi tệp.
- Tối ưu pin: dừng timer khi app ra nền, giãn nhịp khi máy nóng/pin yếu/low power,
  tắt hiệu ứng neon khi tiết kiệm pin.
- Thêm project mở được trực tiếp bằng Xcode (`AimlockPedinhios.xcodeproj` + scheme),
  script `build-ipa.sh`, và workflow GitHub Actions để build `.ipa` chưa ký.

### Đã loại trừ / đã biết
- Máy không có môi trường đặc biệt (Sideloadly/AltStore): entitlement `MobileHouseArrest`,
  `task_for_pid-allow`… sẽ **không** được cấp → app báo chưa truy cập được container. Đúng thiết kế.
- iOS 17–18: khả năng mở container gần như bằng 0 nếu máy thường.
- App **không** mang exploit kernel; bật aimlock thật trong game là ngoài khả năng của app thường.
  Bản này không hứa điều đó và không giả lập trạng thái.
- Chưa có icon riêng (Assets.car trống) — nếu cần icon thì thêm `Assets.xcassets` rồi bật
  `ASSETCATALOG_COMPILER_APPICON_NAME`.

### Chưa test được
- Chưa build/chạy thử trên máy thật hoặc simulator (môi trường hiện tại không có Xcode).
  Đã kiểm tra: cú pháp toàn bộ file Swift (parser), tính hợp lệ của `project.pbxproj`,
  khớp tên API giữa các tầng (engine ↔ view).

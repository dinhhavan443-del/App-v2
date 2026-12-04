# STATUS

## Phiên bản hiện tại: 2.2.0 (build 5)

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

---

## v2.1.0 — KERNEL / OFFSET (dựng từ IPA bạn gửi)

### Đã làm trong bản này
- Bóc IPA `FF*DS CRACK.ipa` (bundle `com.ff.darkspeed`) và lấy dữ liệu offset thật từ
  `Frameworks/libxpf.dylib` + `Frameworks/libgrabkernel2.dylib`:
  - libxpf: 234016 byte, sha256 `c2ed9422…30e6ea`, 27 export, 114 hàm `xpf_find_*`,
    79 item key (55 symbol · 10 gadget · 7 constant · 7 struct), 22 hàm resolver.
  - libgrabkernel2: 103712 byte, sha256 `2ad98644…942d6f`.
  - Kết quả đóng gói thành `Sources/Resources/Offsets/offset-manifest.json` (schema 1),
    có nhóm và tên hàm resolver. Không có bảng số cố định: libxpf giải mã lúc chạy
    từ kernelcache của đúng build (đã ghi rõ trong trường `note` của manifest).
- Màn mới **KERNEL / OFFSET** trong menu (8 mục): build máy đang chạy (iOS, `kern.osversion`,
  `kern.version`, machine, arm64e/arm64), độ phủ của bảng offset, nhập kernelcache, bảng offset,
  ma trận quyền, và ghi chú thật.
- `KernelImage.swift`: bóc Mach-O thật (`0xFEEDFACF`/`0xFEEDFACE`, 32/64 bit), duyệt
  `LC_SEGMENT_64` (0x19), lấy `__TEXT`/`__TEXT_EXEC` vmaddr, tính slide KASLR, cộng base
  `0xFFFFFFF007004000`; đọc `LC_SYMTAB` để tra symbol; thử 5 kiểu `LC_DYLD_INFO`/chained fixups
  để lấy chuỗi/template. Kernelcache nén IM4P/LZFSE/LZSS không bóc được thì báo rõ là không bóc được.
- `OffsetCore.swift`: quản lý bảng (đọc từ bundle, nhập JSON người dùng, xuất template có kèm
  manifest), so khớp theo build/iOS, ghi `offsets.json` vào container game khi bật AIMLOCK,
  và tính khoá chặn khi thiếu offset. Không suy diễn, không tự bịa địa chỉ.
- `AimEngine.armBlockers`: thêm điều kiện offset — máy/build chưa có bảng thì nút bật vẫn khoá
  và ghi rõ lý do, thay vì bật rồi báo thành công giả.

### Đã biết / chưa làm
- Không kèm exploit kernel. Trên iOS 17–18 máy thường, kernel RW và can thiệp trong game
  vẫn là **không khả dụng**, và app hiện đúng như vậy (đây là yêu cầu của bạn: không giả).
- Muốn có địa chỉ chạy được cho 18.7.10: nhập kernelcache đúng máy ở màn KERNEL / OFFSET.
  App bóc được bản chưa nén; bản nén kiểu mới sẽ báo không bóc được.
- Chưa build thử bằng Xcode ở đây (môi trường không có Xcode). Đã kiểm: cú pháp Swift (parser),
  pbxproj hợp lệ, khớp tên API giữa engine ↔ view ↔ project.

---

## v2.2.0 (build 5) — IPA LAB

### Đã thêm
- `Sources/Engine/ZipKit.swift`: đọc/ghi ZIP thật (EOCD, ZIP64, central directory, deflate qua zlib `-lz`,
  lưu trực tiếp và deflate-chép được), `readStoredRange` để đọc phần đầu tệp lớn không cần giải nén.
- `Sources/Engine/MachO.swift`: đọc Mach-O thật (thin + fat, 32/64 bit), `LC_SEGMENT_64`, `LC_SYMTAB`,
  `LC_LOAD_DYLIB`; chèn dylib bằng cách nới header (`__TEXT` grow, dời `__TEXT_EXEC`) hoặc thêm
  `LC_LOAD_DYLIB` vào chỗ trống header nếu đủ; sửa từng slice arm64 trong fat.
- `Sources/Engine/IPALab.swift`: mở gói (bản sao trong Documents, không sửa bản gốc), phân tích
  payload/frameworks/executable, dò chuỗi quen thuộc, sửa byte (tại chỗ khi cùng độ dài),
  nhúng dylib, xuất `.ipa` chưa ký, ghi lịch sử và trạng thái thật.
- `Sources/Views/LabView.swift`: màn IPA LAB (menu 9 mục): chọn IPA, thông tin gói, danh sách payload,
  sửa byte, nhúng dylib, xuất gói, phần giới hạn nói thật.
- `project.yml` / `Info.plist`: 2.2.0, build 5, `OTHER_LDFLAGS: -lz`.

### Đã kiểm / chưa kiểm
- Đã kiểm: cân bằng ngoặc cả 29 tệp Swift, `project.pbxproj` cân bằng + không trùng ID + 4 tệp mới
  đã nằm trong Sources phase, khớp tên API giữa engine ↔ view.
- **Chưa build bằng Xcode** (máy này không có Xcode/Swift compiler) — đây là hạn chế thật, không phải
  "đã build thành công". Workflow GitHub Actions trong `.github/workflows/build.yml` sẽ build ra `.ipa` chưa ký.
- Chưa chạy thử IPA LAB trên máy thật; phần ZIP/Mach-O viết theo spec, cần một lần chạy thật để chắc.

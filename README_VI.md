# PEDINHIOS AIMLOCK

## 2.7.0 — TỰ TÌM KERNEL, KHÔNG CẦN JAILBREAK

Trước bản này app đã đọc được kernelcache nhưng **bạn phải tự chọn tệp**. Bản 2.7 làm nốt khâu
còn thiếu: **app tự đi lấy kernelcache của đúng máy**.

### Nó tự làm gì
1. Đọc mã máy + build iOS đang chạy (`hw.machine`, `kern.osversion`).
2. Hỏi danh sách firmware của đúng mã máy (api.ipsw.me).
3. Chỉ nhận bản **trùng khít build**. Khác build thì **không tải** — vì offset của build khác
   dùng cho máy này là sai, thà báo thật còn hơn đưa số rác.
4. Mở gói `.ipsw` trên máy chủ Apple bằng **HTTP Range**:
   - đọc 128 KB cuối → End Of Central Directory (có xử lý ZIP64, IPSW hiện đại đều là ZIP64)
   - đọc central directory → tìm `kernelcache.release.*`
   - **chỉ tải đúng phần dữ liệu của mục đó** (thường 15–40 MB), không tải cả gói 5–8 GB
5. Giải nén ZIP (stored/deflate) → bóc vỏ IM4P → giải nén LZFSE (`bvx2`) → ra **Mach-O thật**.
6. Parse segment / section / symbol → **tự ghi bảng offset** cho đúng build đó
   → nút AIMLOCK và màn KERNEL/OFFSET dùng ngay, không nhập tay.
7. Lưu `Documents/PEDINHIOS/Kernel/kernelcache-<build>.kc` — lần sau khỏi tải lại.

### Nói thẳng: được gì, không được gì
- **Được (không JB)**: đọc kernel **trên đĩa** của đúng build → offset thật → dùng cho IPA LAB
  (patch tĩnh trong gói, nhúng dylib, tự ký). Đây là tầng A, chạy trên iOS 15 → 26.
- **Không được (không JB)**: đọc **RAM kernel đang chạy**. iOS chặn `task_for_pid(0)`.
  Bước 3 trong app sẽ báo đúng như vậy. Muốn đọc RAM cần exploit + môi trường (TrollStore/JB).
- App **không bao giờ** tự điền số nó không đọc được. Không có symbol thì nó nói không có symbol.

### Thử nghiệm đã chạy thật (trên máy build, không phải trên iPhone)
- Lấy firmware iPhone11,2 → IPSW iOS 18.7.12 (8.2 GB) → **chỉ đọc 128 KB cuối + 13 KB mục lục**.
- Tìm được `kernelcache.release.iphone11`, method 8, 18.1 MB.
- Tải đúng 18.1 MB đó, giải nén → 18.9 MB IM4P, payload `bvx2` đúng như mong đợi.
- Nghĩa là thuật toán Range-ZIP64 chạy đúng trên máy chủ Apple thật.

### Chưa kiểm
- Chưa build bằng Xcode trên máy này (không có swiftc). Build để GitHub Actions làm.
  `tools/preflight.py` đã chạy: 0 lỗi, 0 cảnh báo.

# PEDINHIOS AIMLOCK v2.6.0 — Universal iOS (15 → 26) · không cần jailbreak vẫn dùng được 4 đường

Bản này được làm lại từ giao diện bạn gửi, giữ nguyên phong cách **Cyber Neon Pedinhios**,
nhưng đổi hẳn nguyên tắc hoạt động: **app chỉ báo trạng thái thật**.

Không còn chuyện "đã kết nối thành công" hay "thiếu quyền" bịa ra để làm vui mắt.
Cái gì iOS cho phép thì app chạy, cái gì iOS chặn thì app ghi rõ là bị chặn, kèm lý do.

---

## 0. Bản 2.5.0 sửa gì (đọc mục này trước)

Bản IPA `PEDINHIOS AIMLOCK_2.4.0.ipa` bạn gửi lên **không có** 2 màn `MA TRẬN KERNEL`
và `QUẢN LÝ TỆP`. Không phải app hỏng — mà nguồn dùng để build **thiếu 2 tệp**:
`Sources/Views/MatrixView.swift` và `Sources/Views/BrowserView.swift`.

Lý do khó thấy: `project.yml` cho xcodegen quét cả thư mục `Sources`, nên **thiếu tệp thì nó
im lặng bỏ qua**, build vẫn xanh, app vẫn ra, chỉ là mất màn. (Còn nếu build bằng
`project.pbxproj` cũ thì lại fail, vì file đó có trỏ tới 2 tệp không tồn tại.)

Bản 2.5.0 này:
- trả lại đủ 2 màn (menu 12 mục);
- vá 2 lỗi biên dịch thật: `zlib.inflate(...)` trong `ZipKit.swift`, `Darwin.access(...)` trong `FileBrowser.swift`;
- thêm `tools/preflight.py` — chạy trước khi build, báo ngay nếu thiếu tệp / pbxproj trỏ tới tệp không có / ngoặc lệch / trùng tên kiểu;
- CI có thêm bước kiểm tra **trong binary**: thiếu chuỗi `MA TRẬN KERNEL` hoặc `QUẢN LÝ TỆP` là fail, không xuất IPA.

### Về chữ ký của file IPA bạn gửi
File đó đã bị **một công cụ ký bên ngoài ký lại**: chứng chỉ team `DKQ38YTAK2`,
entitlement `application-identifier = DKQ38YTAK2.app.brussels3024.kale7628`, trong khi
`CFBundleIdentifier` vẫn là `com.pedinhios.aimlock`, và gói **không có `embedded.mobileprovision`**.
Ba thứ đó lệch nhau nên iOS sẽ từ chối cài ("Unable to Install" / lỗi chữ ký), không liên quan code.

Cách đúng: lấy IPA **chưa ký** do workflow xuất ra, rồi tự ký bằng **chứng chỉ của bạn**
(Sideloadly / ESign / TrollStore) — đừng dùng lại bản đã bị ký bằng cert lạ.

---

## 0.1 Bản này có gì

| Khu vực | Nội dung |
|---|---|
| **Tổng quan** | Công tắc chính, trạng thái thật, nhịp tim của payload (nếu có), nút bật/tắt |
| **Aim Core** | Tâm ngắm: FOV, độ mượt, dự đoán, khoảng cách, bộ phận, ưu tiên mục tiêu |
| **ESP / Radar** | Khung, đường chỉ, tên, máu, khoảng cách, radar |
| **Patch 3105** | Xem / áp dụng / hoàn tác gói `.3105` (đúng định dạng của bản gốc) |
| **Tệp của tôi** | Chọn tệp bằng **Files** (UIDocumentPicker), lưu trong thư mục riêng, xoá, chia sẻ |
| **Hệ thống** | Máy gì, iOS nào, sandbox, task_for_pid, kernel RW, container game — đo thật |
| **Hướng dẫn** | Cách dùng và giới hạn thật của từng phần |

Điểm quan trọng theo đúng yêu cầu của bạn:

- **Nút ON/OFF đúng trạng thái**: bật là bật thật, tắt là tắt thật, trạng thái được lưu lại.
- **Không báo thiếu quyền giả, không báo kết nối thành công giả**: mọi dòng trạng thái lấy từ lần đo thật.
- **Tự nhận diện phiên bản iOS + thiết bị**: tên máy (iPhone XS, 11, 13 Pro Max…), chip, iOS, màn hình.
- **Tự kiểm tra Free Fire / FF MAX / FF SG**: hỏi iOS qua `LSApplicationWorkspace`, có hiệu chuẩn
  (nếu API không nhận ra chính app này thì app sẽ báo "KHÔNG XÁC ĐỊNH" chứ không đoán bừa).
- **Nhẹ máy, giảm hao pin**: xem mục 4.
- **Dùng Files để chọn và quản lý tệp**: xem mục 5.
- **Không phụ thuộc jailbreak**: app chạy được trên máy thường (iOS 15+); phần can thiệp vào game
  thì tuỳ máy có cấp quyền hay không, và app nói thẳng điều đó.

---

## 2. Cái gì thật, cái gì không thật (đọc kỹ mục này)

App **không** mang exploit bên trong và **không** giả vờ có.

| Tính năng | Trạng thái |
|---|---|
| Giao diện, menu, cấu hình, lưu/khôi phục cài đặt | ✅ chạy thật trên mọi máy iOS 15+ |
| Nhận diện thiết bị / iOS | ✅ thật |
| Kiểm tra FF / FF MAX đã cài | ✅ thật (qua LSApplicationWorkspace, có hiệu chuẩn) |
| Chọn & quản lý tệp bằng Files | ✅ thật |
| Áp dụng / hoàn tác gói `.3105` | ⚠️ chỉ khi app mở được container của game |
| Ghi cấu hình vào container game để payload đọc | ⚠️ chỉ khi mở được container **và** có payload đang chạy |
| Aimlock / ESP thật trong game | ⛔ cần kernel RW hoặc một cơ chế inject mà iOS không cấp cho app thường |
| Vượt sandbox bằng mẹo (entitlement) | ⛔ máy thường (Sideloadly/AltStore) không cấp; app sẽ báo "CHƯA TRUY CẬP ĐƯỢC" |

Nói gọn: **vỏ app + quản lý + đo đạc là thật 100%; phần can thiệp vào game phụ thuộc máy bạn**.
Nếu máy bạn đã có môi trường đủ quyền (TrollStore / jailbreak / device có kernel exploit phù hợp),
app tự nhận ra và bật được. Nếu không, app để công tắc ở OFF và ghi rõ lý do — đúng như bạn yêu cầu.

---

## 3. Build ra IPA

Có 2 cách, chọn 1.

### Cách A — Máy Mac có Xcode

```bash
cd PEDINHIOS-AIMLOCK-v2
./build_ipa.sh     # dùng XcodeGen: project luôn khớp project.yml, ra AimlockPedinhios-unsigned.ipa
# hoặc
./build-ipa.sh     # dùng project có sẵn trong repo, ra build/PEDINHIOS-AIMLOCK-v2.ipa
```

Cả hai đều build bằng `xcodebuild` rồi đóng gói `Payload/` thành `.ipa` chưa ký.

Nếu muốn tự sinh lại project sau khi thêm file mới:

```bash
brew install xcodegen
xcodegen generate
```

### Phần chạy trong game (tuỳ chọn, chỉ máy có môi trường đặc biệt)

Thư mục `Tweak/` là payload mẫu (Theos) đọc cấu hình ở
`<container game>/Documents/Pedinhios/aimlock.json` — trùng đúng đường dẫn app ghi ra.

```bash
cd Tweak
make clean && make package DEBUG=0     # cần THEOS
```

Cài bằng TrollFools (inject .dylib) hoặc Theos. **Lưu ý:** đây chỉ là khung chờ offset;
chưa có bảng offset của phiên bản FF cụ thể thì chưa khoá được tâm — app cũng không hứa điều đó.

### Cách B — Không có Mac: build trên GitHub Actions

1. Tạo repo mới, đẩy toàn bộ thư mục này lên.
2. Vào tab **Actions** → chọn workflow **Build Aimlock Pedinhios IPA** → **Run workflow**.
3. Đợi ~10 phút, tải artifact `AimlockPedinhios-unsigned-IPA` (bên trong là file `.ipa`).

File cấu hình đã có sẵn: `.github/workflows/build.yml` (dùng Xcode 16.4 + XcodeGen,
tự đóng gói `Payload/` và ký ad-hoc).

### Cài lên máy

- **Sideloadly / AltStore**: kéo file `.ipa` vào, đăng nhập Apple ID, cài. (Bản cài kiểu này
  **không** có các quyền đặc biệt → app sẽ báo chưa truy cập được container game, đó là thật.)
- **TrollStore / jailbreak**: cài như app bình thường, entitlement đi kèm có thể được cấp →
  app tự đo lại và bật phần container/patch.

Lưu ý: file `.ipa` xuất ra là **chưa ký**, cần ký bằng công cụ trên mới cài được.

---

## 4. Vì sao nhẹ pin

- Không có vòng lặp chạy nền. App rời màn hình (`.background`/`.inactive`) là **dừng toàn bộ timer**.
- Nhịp cập nhật tự giãn theo trạng thái máy: máy nóng / pin yếu / chế độ tiết kiệm pin → 5 giây/lần
  (bình thường 2 giây), và chỉ đọc đúng những gì cần.
- Không polling container game khi đang tắt; chỉ đọc khi bật hoặc khi bạn bấm đo lại.
- Hiệu ứng neon (thở, glow, animation) tự tắt khi bật Low Power Mode hoặc khi máy quá nóng.
- Không có network, không analytics, không thư viện ngoài.

---

## 5. Tệp: chọn và quản lý bằng Files

- Nút **CHỌN TỆP** mở đúng hộp chọn tệp của iOS (Files/iCloud/Drive…).
- Tệp được **sao chép vào thư mục riêng của app**, không sửa file gốc của bạn.
- Đuôi được nhận: `3105`, `json`, `zip`, `bin`, `txt`, `plist`, `dat`. Đuôi khác bị từ chối và có thông báo.
- Mỗi tệp: xem dung lượng, ngày, chia sẻ ra ngoài (AirDrop/Files), xoá. Có nút xoá hết.
- Bật `UIFileSharingEnabled` nên bạn cũng thấy thư mục app trong Files → “Trên iPhone → PEDINHIOS AIMLOCK”.

---

## 6. Bản đồ mã nguồn (muốn sửa chỗ nào thì vào đó)

```
Sources/
  App.swift              vòng đời app, dừng/tiếp tục theo foreground
  Theme.swift            bảng màu Neon + hiệu ứng glow
  Components.swift       công tắc, thẻ, slider, pill trạng thái
  DashboardView.swift    màn Tổng quan + sheet Thông tin
  Views/
    RootView.swift       khung + menu trượt
    Chrome.swift         DrawerMenu, nút, hàng thông số
    AimView.swift        cấu hình tâm ngắm
    VisualView.swift     ESP / Radar
    PatchView.swift      gói 3105: áp dụng / hoàn tác
    FilesView.swift      UIDocumentPicker + quản lý tệp
    KernelView.swift     KERNEL / OFFSET: build máy, độ phủ bảng, nhập kernelcache
    SystemView.swift     ma trận quyền thật + tình trạng pin
    GuideView.swift      hướng dẫn trong app
  Engine/
    DeviceProfile.swift  tên máy, iOS, chip, màn hình
    CapabilityProbe.swift đo sandbox / task_for_pid / kernel / app đã cài
    ContainerAccess.swift đường dẫn container thật của game
    Patch3105.swift      đọc/ghi gói .3105, sao lưu, áp dụng, hoàn tác
    FileVault.swift      thư mục tệp của app
    PowerGuard.swift     pin, nhiệt, low power → nhịp cập nhật
    AimEngine.swift      trạng thái trung tâm + ghi cấu hình cho payload
    EngineBridge.swift   ghi/đọc JSON, kiểm tra SHA-256
    KernelImage.swift    bóc Mach-O / kernelcache, slide KASLR, đọc symbol
    OffsetCore.swift     bảng offset: đọc, nhập, xuất, so khớp build
    ObjCProbe.m          cầu nối LSApplicationWorkspace
  Resources/
    Offsets/offset-manifest.json   79 khoá lấy từ libxpf.dylib
```

Muốn đổi tốc độ nhịp: `AimEngine.desiredInterval`.
Muốn đổi danh sách đuôi tệp: `FileVault.allowedExtensions`.
Muốn đổi bundle id game: `ContainerAccess.targets`.

---

## 7. Ghi chú

- App chỉ dành cho máy của bạn; không có cơ chế tự cập nhật, không gọi mạng.
- iOS 17–18 chặn mạnh hơn 15–16. Trên iOS 17+ khả năng mở container game gần như bằng 0
  nếu máy không có môi trường đặc biệt — app sẽ hiện đúng như vậy, không giả vờ.
- Nếu build báo lỗi ký (code signing), kiểm tra lại: mặc định project đã tắt ký
  (`CODE_SIGNING_ALLOWED = NO`), phần ký do công cụ sideload làm.

---

## 8. KERNEL / OFFSET (v2.1)

Menu có thêm mục **KERNEL / OFFSET**, lấy dữ liệu từ chính IPA bạn gửi:

- `Sources/Resources/Offsets/offset-manifest.json` — 79 item key bóc từ `libxpf.dylib`
  (55 symbol, 10 gadget, 7 constant, 7 struct), 22 hàm resolver, kèm tên hàm `xpf_find_*`
  mà bản gốc dùng để tra. Lưu ý: trong IPA **không** có sẵn bảng số cố định — libxpf giải mã
  offset lúc chạy từ kernelcache của đúng build, nên app không bịa số.
- Trong app: bấm **CHỌN KERNELCACHE** để nhập kernelcache đúng máy. App bóc Mach-O,
  lấy `__TEXT_EXEC`, trừ slide KASLR, rồi ghép với khoá trong bảng → ra địa chỉ cho build đó.
- **XUẤT TEMPLATE** để lấy file JSON mẫu (kèm toàn bộ manifest) rồi tự điền địa chỉ cho build khác,
  sau đó **NHẬP BẢNG** để nạp lại.
- Build/iOS không có trong bảng thì app ghi **"CHƯA CÓ OFFSET"** và nút bật vẫn khoá.
  Đây là chủ ý: không bịa, không giả kết nối.

Lưu ý thật: bảng offset chỉ trả lời "địa chỉ ở đâu". Nó **không** thay cho exploit kernel —
máy thường iOS 17–18 vẫn không đọc/ghi kernel được và app hiện đúng như vậy.

---

## 6. IPA LAB — chỗ này mới là "patch thật" (bản 2.2.0)

Đây là phần trả lời đúng câu bạn hỏi: *"phải tìm payload / tìm document của app rồi patch vào đó"*.

**Trong máy bạn không có "payload" nào để tìm cả.** Payload (dylib) nằm **trong gói .ipa của game**,
không nằm trong thư mục dữ liệu, và iOS không cho app này đọc/ghi thư mục của app khác.
Vì vậy bản 2.2.0 thêm màn **IPA LAB** — nơi sửa được gói thật, thay vì đi tìm đường dẫn không tồn tại:

| Việc | Cách làm trong app |
|---|---|
| Mở gói | Menu → **IPA LAB** → *Chọn IPA* (Files). App đọc bảng mục lục ZIP (EOCD/ZIP64) |
| Xem cấu trúc | Danh sách mục: `Payload/`, `Frameworks/`, `Assets.car`, `Info.plist` + kích thước thật |
| Xem chỗ nhúng payload | Đọc `LC_LOAD_DYLIB` trong Mach-O thật → liệt kê dylib đang được nạp |
| Xem trước khi sửa | Hiện chuỗi quen thuộc (`ContentCache`, `Compulsory`, `.3105`, `Documents/`, `assets/`) |
| Sửa byte | Nhập `tìm` / `thay` dạng HEX hoặc UTF-8. **Sửa tại chỗ khi cùng độ dài** (nhanh, không tốn RAM), khác độ dài thì dựng lại tệp |
| Nhúng dylib | Chọn tệp `.dylib` → app chèn `LC_LOAD_DYLIB` vào **từng kiến trúc arm64** trong gói, tự nới header nếu thiếu chỗ (fat binary xử lý riêng từng slice) |
| Xuất | *Xuất IPA* → ghi lại ZIP mới + chép tệp dylib vào `Payload/xxx.app/Frameworks/` |

Ràng buộc có thật, app ghi rõ chứ không giấu:

- Sửa **độ dài khác nhau** vào Mach-O sẽ **làm hỏng chữ ký của game** — gói xuất ra vẫn ký lại được
  (Sideloadly / ESign / TrollStore) nhưng game có tự chạy hay không thì do game quyết.
- Máy bạn là **iPhone XS, iOS 16.7.16 (20H392)**: TrollStore **không** hỗ trợ build này,
  và A12 không nằm trong nhóm checkm8 nên cũng không có jailbreak. Nghĩa là:
  **trên đúng máy này, không có đường nào cho một app đọc/ghi thẳng vào Free Fire.**
  App báo "KHÔNG MỞ ĐƯỢC" là báo đúng, không phải app lỗi.
- **Không ai bảo đảm được 100%** cho một build mới: ngoài việc inject, game còn kiểm tra chữ ký,
  kiểm tra độ dài tệp, và anti-cheat phía máy chủ. App làm phần nó làm được (sửa gói thật, đúng cấu trúc),
  và nói thẳng phần còn lại phụ thuộc máy + đúng offset của build.
- Tệp lớn: app đọc trong RAM, gói > ~400MB sẽ báo "quá lớn" và bảo dùng `tools/` trên máy tính
  thay vì làm treo máy.

---

## 7. Muốn phần trong game chạy thật thì cần gì

1. **Đúng máy cho phép** — TrollStore (iOS 14.0 → 16.6.1, 16.7 RC 20H18, 17.0) hoặc jailbreak. Không có thì dừng ở đây.
2. **Payload dylib viết đúng build FF của bạn** — `Tweak/` trong gói là khung thật (hook + cầu nối),
   nhưng mỗi build FF có địa chỉ hàm khác nhau, phải lấy offset bằng màn **KERNEL / OFFSET**
   (nhập kernelcache đúng máy) hoặc mang bảng của đúng build đó.
3. **Inject**: trên máy có TrollStore → bỏ dylib vào `Payload/FF.app/Frameworks` + `LC_LOAD_DYLIB`
   (đúng phần IPA LAB làm), rồi cài lại bằng TrollStore; hoặc dùng tweak loader sẵn có của máy đó.

Thiếu bước 2 thì mọi thứ phía trước chỉ là khung — app sẽ **không** giả vờ là đã hack được.


---

## 9. QUẢN LÝ TỆP — truy cập tệp kiểu Filza (bản 2.3.0)

Màn mới trong menu: **QUẢN LÝ TỆP**. Đây là chỗ trả lời đúng câu bạn hỏi:
"app thiếu quyền truy cập tệp như Filza".

### Có 3 mức, và app luôn nói bạn đang ở mức nào

| Mức | Khi nào | Làm được gì |
|---|---|---|
| **TOÀN QUYỀN HỆ THỐNG** | Cài bằng TrollStore, hoặc máy đã jailbreak | Duyệt `/`, container của mọi app, kể cả Free Fire. Đọc/ghi/xoá/chmod/sửa byte |
| **SANDBOX** | Cài bằng Sideloadly / ESign / chứng chỉ dev | Chỉ thư mục của chính app + thư mục bạn tự cấp quyền qua Files |
| **Bookmark** | Bạn bấm "CẤP QUYỀN THƯ MỤC TỪ FILES" | Thư mục đó được mở lại vĩnh viễn, kể cả sau khi khởi động lại app |

App đo bằng lệnh thật (`contentsOfDirectory` trên container của app khác), không suy đoán.
Bị chặn thì hiện đúng `errno` (EACCES / EPERM / EROFS…), không hiện "thành công".

### Trong trình duyệt tệp bạn làm được

- Xem danh sách: tên, kích thước, quyền `drwxr-xr-x`, chủ sở hữu, ngày sửa, symlink trỏ đi đâu
- Mở tệp: xem **HEX** (offset + ASCII) hoặc **văn bản**, sửa và lưu
- **SỬA BYTE**: nhập chuỗi HEX cần tìm + chuỗi thay → tìm thử trước (in ra offset), rồi mới ghi
- **GIẢI NÉN** zip/ipa ngay trên máy (bỏ qua mục lỗi, báo rõ số tệp bóc được)
- Tạo thư mục, đổi tên, sao chép, xoá, chia sẻ qua share sheet
- **ĐẶT LÀM ĐÍCH PATCH 3105**: thư mục đang mở trở thành đích cho màn PATCH 3105

### Patch 3105 với thư mục tự chọn

1. Vào **QUẢN LÝ TỆP** → mở thư mục chứa dữ liệu game (hoặc thư mục bạn đã cấp quyền)
2. Bấm **ĐẶT LÀM ĐÍCH PATCH**
3. Sang **PATCH 3105** → thẻ đích sẽ ghi "ĐÍCH PATCH (BẠN CHỌN)" + đường dẫn
4. Bấm **ÁP DỤNG** — app sao lưu tệp gốc trước, ghi xong báo số tệp thật; lỗi thì báo lỗi thật
5. Muốn quay lại: **BỎ ĐÍCH TỰ CHỌN**

### Vì sao máy bạn (iPhone XS · iOS 16.7.16) vẫn sẽ thấy SANDBOX

- TrollStore 2 chỉ hỗ trợ tới 16.6.1 / 16.7 RC 20H18 / 17.0 → 16.7.16 không cài được
- A12 không thuộc nhóm chip checkm8 → không jailbreak được bằng checkra1n
- Nên trên đúng cây máy đó, iOS **không có** đường nào cho app thường đọc container Free Fire

Đây không phải app lỗi, và mình không giả vờ. Ba đường thật sự:

1. **Files bookmark** — nếu iOS cho bạn thấy thư mục đó trong Files (game có bật chia sẻ tệp), cấp quyền là dùng được
2. **IPA LAB** — sửa gói game rồi ký lại (bản 2.2 đã có)
3. **Máy trong dải TrollStore hoặc đã jailbreak** — lúc đó màn QUẢN LÝ TỆP tự chuyển sang TOÀN QUYỀN

### iOS 15 → 26

- Deployment target giữ 15.0 → cài được từ iOS 15 trở lên, chạy được trên iOS 26
- Không dùng API nào mới hơn iOS 15 mà không có fallback (bookmark dùng raw option value)
- Workflow GitHub Actions tự chọn Xcode mới nhất trên runner (có Xcode 26 là build bằng SDK 26)
- Xuất **2 bản IPA**: bản thường (Sideloadly/ESign) và bản `-trollstore` (entitlements đầy đủ)

---

## 10. MA TRẬN KERNEL — kernel hỗ trợ những thiết bị nào (bản 2.4.0)

Đây là phần bạn yêu cầu: không thêm tính năng tệp nữa, mà **đưa bảng "kernel hỗ trợ máy nào" vào trong app**.

Menu giờ có mục **MA TRẬN KERNEL** (ngay dưới KERNEL / OFFSET). Trong đó có 3 khối:

### a) Máy đang chạy — kết luận từng đường
App đọc mã máy thật (`utsname.machine`), iOS và build, rồi trả lời từng mục: **CÓ / TÙY / KHÔNG**, kèm lý do:

| Mục | Nghĩa |
|---|---|
| Bóc offset từ kernelcache | chỉ cần tệp kernelcache đúng build — không cần jailbreak |
| Đọc kernel trong máy (kfd) | primitive đọc kernel từ userland: chỉ iOS 14.0 – 16.6 |
| Jailbreak | palera1n (chip checkm8) / Dopamine (arm64e, 15.0–16.6) |
| Kernel read/write | cần primitive thật + offset đúng build |
| TrollStore | 14.0–15.4 / 15.5–16.6 / 17.0; 16.7 chỉ đúng bản RC **20H18** |
| Tiến trình game | chỉ khi có môi trường đặc biệt |
| Ký IPA | luôn được (Sideloadly/ESign) — không cần quyền hệ thống |

Máy không có trong bảng → hiện **CHƯA RÕ**, app không đoán, không làm tròn lên.

### b) Bảng toàn bộ thiết bị × iOS 15 · 16 · 17 · 18 · 26
- 60 dòng máy: iPhone 16 series → iPhone 5s, kèm iPad tiêu biểu; mỗi dòng có mã máy, SoC, có checkm8 hay không.
- Ô ✓ / ~ / ✗ / ? theo từng cột iOS. Dòng máy bạn đang dùng được đánh dấu **MÁY BẠN** màu cyan.
- Ô tìm kiếm: gõ `iPhone XS`, `A12`, `iPhone11,2`… để lọc.
- Chạm một dòng → sheet giải thích **vì sao** ô đó CÓ hoặc KHÔNG (căn cứ bootrom / kfd / CoreTrust / palera1n / Dopamine).
- Nút **XUẤT BẢNG .JSON** → chia sẻ ra ngoài bằng Files.

### c) Đọc bảng thế nào
- ✓ / ~ / ✗ chỉ nói **có đường hay không**, không hứa tỉ lệ thành công.
- Bảng là dữ liệu tĩnh, có ghi ngày chốt ngay trên đầu màn. Tool ngoài đời cập nhật thì bảng này cũ đi — app nói rõ chứ không giả vờ "mới nhất".
- Cột iOS 26 để `?` vì chưa có dữ liệu công khai; app không điền bừa cho bảng đẹp.
- Phần này là **thông tin**. Nó không mang exploit, không tự mở quyền, không làm máy nóng hay tốn pin.

### File nào làm việc đó
- `Sources/Engine/KernelSupportMatrix.swift` — dữ liệu thiết bị, cửa sổ iOS của từng tool, hàm kết luận, xuất JSON.
- `Sources/Views/MatrixView.swift` — màn MA TRẬN KERNEL.
- `Sources/Views/Chrome.swift` + `RootView.swift` — thêm mục menu thứ 12.

### Máy bạn (iPhone XS · iOS 16.7.16 · A12) sẽ thấy gì trong bảng
- kfd: **KHÔNG** (16.7.16 ngoài cửa sổ 14.0–16.6)
- Jailbreak: **KHÔNG** (A12 không checkm8; Dopamine chỉ tới 16.6)
- TrollStore: **KHÔNG** (16.7.16 ≠ 20H18)
- Bóc offset từ kernelcache: **CÓ** (đưa kernelcache đúng build là ra số thật)
- Ký IPA: **CÓ**

Đúng như bạn dặn: báo thật, không giả.

---

## 11. Bản 2.6.0 — "KHÔNG HỖ TRỢ" đã được viết lại cho đúng (bản này)

### a) Vì sao phải sửa
Bản 2.4/2.5 hỏi sai câu. Bảng chỉ trả lời **"iOS này có jailbreak không?"**, nên máy nào không JB
cũng ra ✗ — nhìn như app vô dụng trên chính máy bạn, trong khi 4 đường ngoại tuyến vẫn chạy được.
Bản này đổi câu hỏi thành: **"MÁY NÀY DÙNG ĐƯỢC NHỮNG ĐƯỜNG NÀO"**.

### b) Ba tầng đường (A / B / C)
| Tầng | Nghĩa | Cần gì |
|---|---|---|
| **A** | Ngoại tuyến: bóc offset · sửa IPA · nhúng dylib · tự ký | Không cần gì cả — chạy trên **mọi iOS 15 → 26** |
| **B** | A + TrollStore: cài không cần chứng chỉ, chèn tweak vào app đã cài | iOS trong dải TrollStore |
| **C** | A + jailbreak: can thiệp được lúc game đang chạy | checkm8 (A5–A11) hoặc iOS 15.0–16.6 |

**Không còn ô ✗ nào trong bảng.** Mỗi máy × mỗi iOS đều có ít nhất tầng A. Cái duy nhất
không làm được khi thiếu môi trường là **can thiệp lúc game đang chạy** — và app ghi đúng như vậy,
kèm đường thay thế ngay bên dưới.

### c) "Lộ kernel" nghĩa là gì
"Lộ" = có đường đọc/ghi vào lõi iOS. Hai kiểu:
- **Qua bootrom checkm8 (A5–A11)** — lỗi phần cứng, Apple không vá được ⇒ lộ **vĩnh viễn**. Đây là những máy hiện **C**.
- **Qua phần mềm (kfd, iOS 14.0–16.6)** — chỉ đúng bản trong cửa sổ, bản sau Apple vá ⇒ lộ **tạm thời**.
- Máy không lộ kernel **không phải máy hỏng**: vẫn dùng tầng A bình thường, chỉ là lõi vẫn kín.

Màn MA TRẬN giờ có dòng **LỘ KERNEL** riêng cho máy bạn, ghi rõ lộ kiểu gì và lộ thì được thêm cái gì.

### d) 4 đường bấm được ngay trong app
Khối "LUÔN DÙNG ĐƯỢC · KHÔNG CẦN JAILBREAK" ở đầu màn MA TRẬN: chạm một dòng là nhảy thẳng
tới màn làm việc tương ứng (KERNEL / OFFSET · IPA LAB · HƯỚNG DẪN), không phải tự mò menu.

### e) Nút giải thích
Có nút **"KHÔNG HỖ TRỢ NGHĨA LÀ GÌ"** mở bảng giải thích 6 mục, viết bằng lời, không thuật ngữ.

### f) Máy bạn (iPhone XS · iOS 16.7.16 · A12) giờ hiện gì
- Tầng: **A** — 4 đường ngoại tuyến mở hết.
- Lộ kernel: **KHÔNG** (16.7.16 ngoài cửa sổ kfd; A12 không checkm8).
- kfd / JB / TrollStore: **KHÔNG** — nhưng không còn bị tô đỏ như app hỏng.
- Gắn vào tiến trình game: **KHÔNG** — kèm dòng "→ Thay bằng: IPA LAB: nhúng dylib vào gói → xuất IPA → tự ký".

### g) Mở gói .ipa từ Files là vào thẳng IPA LAB (mới)
Trước đây mở tệp từ Files chỉ nhận vào kho tệp. Giờ tệp `.ipa` mở bằng app sẽ:
nhận file → nạp thẳng vào IPA LAB → app tự chuyển sang màn IPA LAB.
Đã khai báo UTI `com.pedinhios.ipa` (conform `public.data` + `public.zip-archive`) nên iOS hiện
đúng mục "Mở bằng PEDINHIOS AIMLOCK" trong menu chia sẻ của Files.

### h) Còn lại vẫn là thật, không nới
- Không có kernel primitive thì nút can thiệp lúc game chạy vẫn OFF, kèm lý do.
- Không có kernelcache đúng build thì bảng offset vẫn ghi "CHƯA CÓ OFFSET".
- Không có Xcode trên máy mình thì mình **không** nói "đã build ra .ipa". Đẩy lên GitHub để workflow
  tự build .ipa chưa ký, hoặc mở `AimlockPedinhios.xcodeproj` bằng Xcode.

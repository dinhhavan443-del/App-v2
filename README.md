# Aimlock Pedinhios — Gaming Cyber Neon

App điều khiển aimlock cho Free Fire / FF MAX, giao diện neon đen–cyan–tím,
tối ưu cho iPhone XS (375×812), không che nội dung, không giật.

## Có gì trong gói này

```
AimlockPedinhios/
├─ project.yml                 # XcodeGen spec (không cần mở Xcode bằng tay)
├─ build_ipa.sh                # build ipa chưa ký trên macOS
├─ .github/workflows/          # build ipa tự động trên GitHub Actions
├─ Sources/
│  ├─ App.swift                # entry
│  ├─ Theme.swift              # màu neon + quầng sáng + lưới nền
│  ├─ Components.swift         # card, toggle phát sáng, pill trạng thái, nút
│  ├─ DashboardView.swift      # màn chính: AIM / VISUAL / PATCH 3105 / HỆ THỐNG
│  ├─ Engine/
│  │  ├─ AimEngine.swift       # state + đẩy cấu hình + đọc heartbeat + patch
│  │  ├─ ContainerAccess.swift # mở container game (MobileHouseArrest)
│  │  ├─ EngineBridge.swift    # JSON bridge + probe quyền
│  │  └─ Patch3105.swift       # codec .3105 (AES-GCM) + áp / backup / khôi phục
│  └─ Resources/
│     ├─ Info.plist
│     ├─ AimlockPedinhios.entitlements
│     └─ Patches/              # 4 gói .3105 đóng sẵn trong app
│        ├─ Neck_FFTH.3105     # Neck cho Free Fire (com.dts.freefireth)
│        ├─ NECK_FFM.3105      # Neck cho FF MAX (com.dts.freefiremax)
│        ├─ Goc_FFTH.3105      # bản gốc FF (để đối chiếu)
│        └─ Goc_FFM.3105       # bản gốc FF MAX
├─ tools/patch3105.py          # tool desktop: info / extract / diff / pack / apply
└─ Tweak/                      # payload chạy trong Free Fire (Theos)
   ├─ Makefile
   ├─ AimBridge.mm             # bảng offset (phần phải tự điền)
   ├─ AimRuntime.mm            # đọc config / ghi heartbeat
   └─ Tweak.xm                 # vòng aim 60Hz + world→screen
```

## Build ra IPA

**Trên GitHub (không cần Mac):**
1. Tạo repo mới, đẩy nguyên thư mục `AimlockPedinhios/` lên.
2. Vào tab **Actions** → chọn *Build IPA* → **Run workflow**.
3. Xong vào **Artifacts** tải `AimlockPedinhios-ipa` → trong đó là
   `AimlockPedinhios-unsigned.ipa`.

**Trên macOS có Xcode:**
```bash
cd AimlockPedinhios
./build_ipa.sh
```

## Ký app

File ipa build ra **chưa ký**. Ký bằng:
- **TrollStore** — giữ được entitlement (MobileHouseArrest), app mới mở được container game.
- **Cert riêng / AltStore / Sideloadly** — chạy được nhưng entitlement bị bỏ,
  phần "App đích" sẽ báo *Chưa mở được container* (app vẫn vào giao diện bình thường).
- Ký tay bằng ldid: `ldid -SSources/Resources/AimlockPedinhios.entitlements Payload/AimlockPedinhios.app/AimlockPedinhios`

## Cách nó chạy

```
[Aimlock Pedinhios]  --ghi aimlock.json-->  Documents/Pedinhios/  <--đọc--  [payload trong FF]
        ^                                                                        |
        └──────────────── heartbeat.json (3s/lần) ─────────────────────────────┘
```

App là bảng điều khiển. Nó mở container của game, ghi cấu hình;
payload nằm trong Free Fire đọc file đó mỗi giây và áp dụng.

## Patch 3105 (v1.1)

App đọc được gói `.3105` và tự áp vào container game.

**Định dạng gói** (đã dịch ngược từ iTech 1.0.18, schema v9):

```
"3105PATCH\0"                                    10 byte
binary plist {schemaVersion, packageID, isPasswordProtected,
              publicContentKey(32B), keyFingerprint(32B), encryptedPayload}
encryptedPayload = AES-256-GCM combined = nonce(12) | ciphertext | tag(16)
AAD  = "3105PATCH/v<schemaVersion>/payload/<packageID>"
key  = publicContentKey
keyFingerprint = SHA256(publicContentKey)
```

Giải mã ra plist `{project:{...rules}, replacementDigests}`. Mỗi **rule** = thay
đúng **1 file** trong container game:

```
Documents/contentcache/Compulsory/ios/gameassetbundles/avatar/assetindexer.<hash>~3D
```

Ví dụ gói "Neck FFTH" (com.dts.freefireth): thay `assetindexer.U6Zffc4YIR3DslNj3cXvYGAqz58~3D`
bằng một UnityFS bundle đã sửa — bên trong đổi tên slot `Left_Weapon` → `Head`
và scale 1.0 → **1.45** (FF MAX: `Left_Weapon` → `Head`, scale **1.5**).
Đây là lý do nó có tác dụng thật mà **không cần dylib**: game tự nạp asset đã thay.

**Trong app:** card *PATCH 3105* → chọn FF / FF MAX → bấm **ÁP**.
App backup bản gốc vào `.pedinhios_patch/` trong container rồi mới ghi;
bấm **KHÔI PHỤC GỐC** là trả lại nguyên trạng.

**Tool desktop:**

```bash
python3 tools/patch3105.py info    Neck_FFTH.3105
python3 tools/patch3105.py extract Neck_FFTH.3105 out/
python3 tools/patch3105.py diff    Goc_FFTH.3105 Neck_FFTH.3105
python3 tools/patch3105.py pack --name "My Patch" --author me \
    --bundle com.dts.freefireth \
    --path "Documents/contentcache/Compulsory/ios/gameassetbundles/avatar/assetindexer.U6Zffc4YIR3DslNj3cXvYGAqz58~3D" \
    --file assetindexer.bin -o MyPatch.3105
python3 tools/patch3105.py apply   Neck_FFTH.3105 /path/to/container
```

## Phần còn thiếu để aim thật (quan trọng)

App + bridge + khung payload đã xong. Muốn tâm thật sự khoá vào địch còn **2 thứ**:

1. **Bảng offset** trong `Tweak/AimBridge.mm` — vị trí `entityList`, `viewMatrix`,
   `localPlayer`, toạ độ, bone đầu/ngực của **đúng phiên bản FF** đang chơi.
   Chưa điền thì hàm aim tự thoát (không crash), app chỉ hiện giao diện.
2. **Bộ nạp payload** — dylib phải nằm trong tiến trình Free Fire:
   TrollFools (máy không jailbreak, iOS 14–16) hoặc Theos + jailbreak.

Còn "3105" (kernel R/W + sandbox escape trong iTech) chỉ là **đường mở quyền đọc/ghi**,
không chứa logic aim của Free Fire — nó không tự làm aim chạy được.

## Đã kiểm / chưa kiểm

- Code đã viết đầy đủ, cấu trúc file hoàn chỉnh, build script + CI đã dựng.
- **Chưa build và chưa chạy thử trên máy iOS thật** (môi trường soạn code không có
  Xcode/macOS). Lần build đầu trên GitHub Actions sẽ là lần compile thật đầu tiên —
  nếu Xcode báo lỗi cú pháp, gửi log mình sửa ngay.

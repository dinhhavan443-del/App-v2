//
//  KernelSupportMatrix.swift
//  PEDINHIOS AIMLOCK
//
//  Ma trận "kernel hỗ trợ những thiết bị nào" — nhưng trả lời ĐÚNG câu hỏi:
//  KHÔNG phải "máy này có jailbreak không", mà "MÁY NÀY DÙNG ĐƯỢC NHỮNG ĐƯỜNG NÀO".
//
//  Vì sao đổi (v2.6.0):
//    Bản cũ chỉ có ✓/~/✗ theo jailbreak → máy nào không JB cũng thành ✗, nhìn như app vô dụng,
//    trong khi 4 đường ngoại tuyến (bóc offset · sửa IPA · nhúng dylib · tự ký) chạy được trên
//    MỌI iOS 15 → 27, không cần jailbreak. Giờ mỗi ô là tầng A/B/C và không còn ô ✗ nào.
//
//  Nguyên tắc giữ nguyên:
//    · Chỉ kết luận từ (machine id + iOS + build) THẬT của máy.
//    · Máy không có trong bảng -> "CHƯA CÓ DỮ LIỆU", không đoán.
//    · Mỗi dòng ghi rõ DỰA VÀO CÁI GÌ (bootrom checkm8 / kfd / CoreTrust / palera1n / Dopamine).
//    · Bảng là dữ liệu TĨNH, có ngày. Có đường thay thế thì ghi đường thay thế, không bỏ trống.
//
//  Đây là phần thông tin: nó KHÔNG mang exploit, KHÔNG bật được gì thêm.
//

import Foundation

// MARK: - Mức hỗ trợ một đường

enum SupportVerdict: String, Codable {
    case yes
    case conditional
    case no
    case unknown

    var glyph: String {
        switch self {
        case .yes: return "✓"
        case .conditional: return "~"
        case .no: return "✗"
        case .unknown: return "?"
        }
    }

    var text: String {
        switch self {
        case .yes: return "CÓ"
        case .conditional: return "TÙY"
        case .no: return "KHÔNG"
        case .unknown: return "CHƯA RÕ"
        }
    }

    /// "Không có đường này" KHÔNG tô đỏ như app hỏng — nó chỉ là một đường không mở trên máy này.
    var level: Level {
        switch self {
        case .yes: return .ok
        case .conditional: return .warn
        case .no: return .idle
        case .unknown: return .idle
        }
    }
}

// MARK: - Ba tầng đường đi (A / B / C)

/// Câu trả lời đúng cho "máy này làm được gì":
///   A = đường NGOẠI TUYẾN — luôn có, mọi iOS 15 → 27, không cần jailbreak.
///   B = A + TrollStore (cài & chèn tweak vào app đã cài, không cần JB).
///   C = A + jailbreak (can thiệp được lúc game đang chạy).
enum PathGrade: String, Codable {
    case offline
    case troll
    case jailbreak

    var glyph: String {
        switch self {
        case .offline: return "A"
        case .troll: return "B"
        case .jailbreak: return "C"
        }
    }

    var title: String {
        switch self {
        case .offline: return "A · NGOẠI TUYẾN"
        case .troll: return "B · NGOẠI TUYẾN + TROLLSTORE"
        case .jailbreak: return "C · CÓ MÔI TRƯỜNG JAILBREAK"
        }
    }

    var level: Level {
        switch self {
        case .offline: return .ok
        case .troll: return .warn
        case .jailbreak: return .ok
        }
    }

    var meaning: String {
        switch self {
        case .offline:
            return "Dùng được ngay, không cần jailbreak: bóc offset từ kernelcache, sửa gói IPA, "
                + "nhúng dylib, tự ký. Chỉ KHÔNG can thiệp được lúc game đang chạy."
        case .troll:
            return "Như A, cộng thêm TrollStore: cài IPA không cần chứng chỉ và chèn tweak vào app đã cài. "
                + "Vẫn không có kernel R/W."
        case .jailbreak:
            return "Như A, cộng thêm môi trường jailbreak: can thiệp được vào tiến trình game — "
                + "nhưng vẫn cần bảng offset đúng build FF của bạn."
        }
    }
}

// MARK: - Một dòng kết luận

struct SupportItem: Identifiable {
    let id: String
    let title: String
    let verdict: SupportVerdict
    let tool: String
    let note: String
    /// true = đường này cần môi trường đặc biệt (JB / TrollStore / kernel primitive).
    let needsEnvironment: Bool
    /// Đường thay thế thật sự dùng được khi đường này không mở.
    let fallback: String
}

// MARK: - Đường luôn có

struct NoJBPath: Identifiable {
    let id: String
    let title: String
    let what: String
    let route: String
}

// MARK: - Mức "lộ kernel"

struct ExposureInfo {
    let title: String
    let level: Level
    let note: String
}

// MARK: - Thiết bị

struct DeviceRecord: Identifiable {
    var id: String { machine }
    let machine: String
    let name: String
    let soc: String
    /// "arm64e" (A12 trở lên) hoặc "arm64" (A11 trở xuống).
    let arch: String
    /// Bootrom checkm8 (CVE-2019-8900) — chỉ A5…A11.
    let checkm8: Bool
}

// MARK: - Báo cáo cho máy đang chạy

struct KernelSupportReport {
    let machine: String
    let device: DeviceRecord?
    let ios: String
    let build: String
    let items: [SupportItem]
    let noJBPaths: [NoJBPath]
    let exposure: ExposureInfo
    let grade: PathGrade
    let headline: String
    let headlineLevel: Level
    let dataDate: String
    let disclaimer: String

    var envItems: [SupportItem] { items.filter { $0.needsEnvironment } }
    var offlineItems: [SupportItem] { items.filter { !$0.needsEnvironment } }
    var envOpen: Int { envItems.filter { $0.verdict == .yes }.count }

    /// "3/3 đường ngoại tuyến mở, 0/3 đường cần môi trường"
    var ratioText: String {
        "\(offlineItems.filter { $0.verdict == .yes }.count)/\(offlineItems.count) đường ngoại tuyến · "
            + "\(envOpen)/\(envItems.count) đường cần môi trường"
    }
}

// MARK: - Ma trận

enum KernelSupportMatrix {

    /// Ngày chốt dữ liệu. Bảng không tự cập nhật — đây là con số để bạn biết nó cũ hay mới.
    static let dataDate = "2025"

    static let disclaimer =
        "Bảng là dữ liệu tĩnh, chốt ở thời điểm ghi trên. Công cụ ngoài đời (TrollStore, palera1n, Dopamine, kfd…) "
        + "cập nhật liên tục nên bảng này có thể cũ hơn thực tế. App không tự tải bảng mới và không hứa thay đổi theo. "
        + "Ô A/B/C nói CÓ ĐƯỜNG nào, không hứa tỉ lệ thành công."

    // MARK: Cửa sổ phiên bản

    struct OSWindow {
        let fromMajor: Int
        let fromMinor: Int
        let toMajor: Int
        let toMinor: Int

        init(_ fm: Int, _ fn: Int, _ tm: Int, _ tn: Int) {
            self.fromMajor = fm
            self.fromMinor = fn
            self.toMajor = tm
            self.toMinor = tn
        }

        func contains(_ major: Int, _ minor: Int) -> Bool {
            let v = major * 100 + minor
            return v >= fromMajor * 100 + fromMinor && v <= toMajor * 100 + toMinor
        }

        var text: String {
            let a = toMinor >= 99 ? "\(fromMajor)" : "\(fromMajor).\(fromMinor)"
            let b = toMinor >= 99 ? "\(toMajor)" : "\(toMajor).\(toMinor)"
            return a == b ? a : "\(a) – \(b)"
        }
    }

    /// TrollStore (CoreTrust / CVE-2023-41991) — dùng chung cho mọi thiết bị, không phụ thuộc bootrom.
    static let trollStoreWindows: [OSWindow] = [
        OSWindow(14, 0, 15, 4),
        OSWindow(15, 5, 16, 6),
        OSWindow(17, 0, 17, 0)
    ]

    /// Cửa sổ TrollStore 16.7 chỉ đúng với bản RC này.
    static let trollStoreBuildSpecial = "20H18"

    /// kfd — primitive đọc/ghi kernel từ userland.
    static let kfdWindow = OSWindow(14, 0, 16, 6)

    /// Dopamine (rootless jailbreak, cần PPL bypass).
    static let dopamineWindow = OSWindow(15, 0, 16, 6)

    /// palera1n — chỉ trên thiết bị checkm8.
    static let palera1nWindow = OSWindow(15, 0, 18, 99)

    // MARK: Bảng thiết bị (machine id -> SoC)

    static let devices: [DeviceRecord] = [
        // A18 / A18 Pro
        DeviceRecord(machine: "iPhone17,1", name: "iPhone 16 Pro",      soc: "A18 Pro", arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone17,2", name: "iPhone 16 Pro Max",  soc: "A18 Pro", arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone17,3", name: "iPhone 16",          soc: "A18",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone17,4", name: "iPhone 16 Plus",     soc: "A18",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone17,5", name: "iPhone 16e",         soc: "A18",     arch: "arm64e", checkm8: false),

        // A17 Pro
        DeviceRecord(machine: "iPhone16,1", name: "iPhone 15 Pro",      soc: "A17 Pro", arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone16,2", name: "iPhone 15 Pro Max",  soc: "A17 Pro", arch: "arm64e", checkm8: false),

        // A16
        DeviceRecord(machine: "iPhone15,2", name: "iPhone 14 Pro",      soc: "A16",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone15,3", name: "iPhone 14 Pro Max",  soc: "A16",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone15,4", name: "iPhone 15",          soc: "A16",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone15,5", name: "iPhone 15 Plus",     soc: "A16",     arch: "arm64e", checkm8: false),

        // A15
        DeviceRecord(machine: "iPhone14,2", name: "iPhone 13 Pro",      soc: "A15",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone14,3", name: "iPhone 13 Pro Max",  soc: "A15",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone14,4", name: "iPhone 13 mini",     soc: "A15",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone14,5", name: "iPhone 13",          soc: "A15",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone14,6", name: "iPhone SE (3)",      soc: "A15",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone14,7", name: "iPhone 14",          soc: "A15",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone14,8", name: "iPhone 14 Plus",     soc: "A15",     arch: "arm64e", checkm8: false),

        // A14
        DeviceRecord(machine: "iPhone13,1", name: "iPhone 12 mini",     soc: "A14",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone13,2", name: "iPhone 12",          soc: "A14",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone13,3", name: "iPhone 12 Pro",      soc: "A14",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone13,4", name: "iPhone 12 Pro Max",  soc: "A14",     arch: "arm64e", checkm8: false),

        // A13
        DeviceRecord(machine: "iPhone12,1", name: "iPhone 11",          soc: "A13",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone12,3", name: "iPhone 11 Pro",      soc: "A13",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone12,5", name: "iPhone 11 Pro Max",  soc: "A13",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone12,8", name: "iPhone SE (2)",      soc: "A13",     arch: "arm64e", checkm8: false),

        // A12
        DeviceRecord(machine: "iPhone11,2", name: "iPhone XS",          soc: "A12",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone11,4", name: "iPhone XS Max",      soc: "A12",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone11,6", name: "iPhone XS Max",      soc: "A12",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPhone11,8", name: "iPhone XR",          soc: "A12",     arch: "arm64e", checkm8: false),

        // A11 — mốc cuối của checkm8
        DeviceRecord(machine: "iPhone10,1", name: "iPhone 8",           soc: "A11",     arch: "arm64",  checkm8: true),
        DeviceRecord(machine: "iPhone10,4", name: "iPhone 8",           soc: "A11",     arch: "arm64",  checkm8: true),
        DeviceRecord(machine: "iPhone10,2", name: "iPhone 8 Plus",      soc: "A11",     arch: "arm64",  checkm8: true),
        DeviceRecord(machine: "iPhone10,5", name: "iPhone 8 Plus",      soc: "A11",     arch: "arm64",  checkm8: true),
        DeviceRecord(machine: "iPhone10,3", name: "iPhone X",           soc: "A11",     arch: "arm64",  checkm8: true),
        DeviceRecord(machine: "iPhone10,6", name: "iPhone X",           soc: "A11",     arch: "arm64",  checkm8: true),

        // A10
        DeviceRecord(machine: "iPhone9,1",  name: "iPhone 7",           soc: "A10",     arch: "arm64",  checkm8: true),
        DeviceRecord(machine: "iPhone9,3",  name: "iPhone 7",           soc: "A10",     arch: "arm64",  checkm8: true),
        DeviceRecord(machine: "iPhone9,2",  name: "iPhone 7 Plus",      soc: "A10",     arch: "arm64",  checkm8: true),
        DeviceRecord(machine: "iPhone9,4",  name: "iPhone 7 Plus",      soc: "A10",     arch: "arm64",  checkm8: true),

        // A9
        DeviceRecord(machine: "iPhone8,1",  name: "iPhone 6s",          soc: "A9",      arch: "arm64",  checkm8: true),
        DeviceRecord(machine: "iPhone8,2",  name: "iPhone 6s Plus",     soc: "A9",      arch: "arm64",  checkm8: true),
        DeviceRecord(machine: "iPhone8,4",  name: "iPhone SE (1)",      soc: "A9",      arch: "arm64",  checkm8: true),

        // A8 / A7 / A6 / A5
        DeviceRecord(machine: "iPhone7,2",  name: "iPhone 6",           soc: "A8",      arch: "arm64",  checkm8: true),
        DeviceRecord(machine: "iPhone7,1",  name: "iPhone 6 Plus",      soc: "A8",      arch: "arm64",  checkm8: true),
        DeviceRecord(machine: "iPhone6,1",  name: "iPhone 5s",          soc: "A7",      arch: "arm64",  checkm8: true),
        DeviceRecord(machine: "iPhone6,2",  name: "iPhone 5s",          soc: "A7",      arch: "arm64",  checkm8: true),
        DeviceRecord(machine: "iPhone5,1",  name: "iPhone 5",           soc: "A6",      arch: "arm64",  checkm8: true),
        DeviceRecord(machine: "iPhone5,2",  name: "iPhone 5",           soc: "A6",      arch: "arm64",  checkm8: true),

        // iPad tiêu biểu (cùng nguyên tắc: chỉ checkm8 mới có đường bootrom)
        DeviceRecord(machine: "iPad15,8",   name: "iPad (A16)",         soc: "A16",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPad13,18",  name: "iPad (10)",          soc: "A14",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPad13,19",  name: "iPad (10)",          soc: "A14",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPad14,3",   name: "iPad Pro 11 (M2)",   soc: "M2",      arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPad14,4",   name: "iPad Pro 11 (M2)",   soc: "M2",      arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPad8,1",    name: "iPad Pro 11 (2018)", soc: "A12X",    arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPad8,2",    name: "iPad Pro 11 (2018)", soc: "A12X",    arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPad11,1",   name: "iPad mini (5)",      soc: "A12",     arch: "arm64e", checkm8: false),
        DeviceRecord(machine: "iPad11,2",   name: "iPad mini (5)",      soc: "A12",     arch: "arm64e", checkm8: false)
    ]

    static func device(_ machine: String) -> DeviceRecord? {
        devices.first { $0.machine.caseInsensitiveCompare(machine) == .orderedSame }
    }


    // MARK: Phiên bản

    static func parse(_ ios: String) -> (major: Int, minor: Int, patch: Int) {
        let parts = ios.split(separator: ".").map { Int($0) ?? 0 }
        return (parts.count > 0 ? parts[0] : 0,
                parts.count > 1 ? parts[1] : 0,
                parts.count > 2 ? parts[2] : 0)
    }

    // MARK: - 4 đường LUÔN có (không phụ thuộc jailbreak)

    static let noJBPaths: [NoJBPath] = [
        NoJBPath(
            id: "kerneldump",
            title: "Bóc offset từ kernelcache",
            what: "Đọc thẳng tệp kernelcache đúng build, tách Mach-O, lấy offset symbol / gadget thật rồi trừ slide KASLR. "
                + "Chỉ là đọc một tệp bạn tự mở — iOS không chặn được.",
            route: "Menu → KERNEL / OFFSET"
        ),
        NoJBPath(
            id: "ipapatch",
            title: "Sửa gói IPA ngoại tuyến",
            what: "Mở .ipa, xem Payload/ · Frameworks/ · Assets.car, sửa byte hex/UTF-8 trong binary hoặc asset, ghi ra gói mới. "
                + "Đang sửa tệp trên máy bạn nên không cần quyền hệ thống.",
            route: "Menu → IPA LAB"
        ),
        NoJBPath(
            id: "ipainject",
            title: "Nhúng dylib vào gói + xuất IPA",
            what: "Chèn LC_LOAD_DYLIB vào từng kiến trúc arm64 (fat binary xử lý riêng từng slice), nới header nếu thiếu chỗ, "
                + "xuất .ipa chưa ký.",
            route: "Menu → IPA LAB"
        ),
        NoJBPath(
            id: "sign",
            title: "Ký và cài bằng chứng chỉ của bạn",
            what: "Sideloadly / ESign / AltStore / TrollStore. Bước này nằm ngoài app, không phụ thuộc iOS nào.",
            route: "README_VI.md · mục ký & cài"
        )
    ]

    // MARK: - Mức lộ kernel của máy đang chạy

    static func exposure(device: DeviceRecord?, ios: String) -> ExposureInfo {
        let v = parse(ios)
        if let d = device, d.checkm8 {
            return ExposureInfo(
                title: "LỘ QUA BOOTROM · VĨNH VIỄN",
                level: .ok,
                note: "\(d.soc) nằm trong dải checkm8 (A5–A11). Lỗi ở bootrom nên Apple KHÔNG vá được bằng bản iOS. "
                    + "Kernel đọc/ghi được ở mọi iOS trong giới hạn của tool — đây chính là những máy hiện C trong bảng. "
                    + "Vẫn cần tool chạy từ máy tính mỗi lần khởi động lại."
            )
        }
        if kfdWindow.contains(v.major, v.minor) {
            return ExposureInfo(
                title: "LỘ TẠM THỜI · QUA PHẦN MỀM",
                level: .warn,
                note: "iOS \(ios) nằm trong cửa sổ kfd \(kfdWindow.text): đọc kernel từ userland được. "
                    + "Nhưng đây là lỗi phần mềm — chỉ đúng bản trong cửa sổ, Apple vá ở bản sau. "
                    + "App không nhúng exploit sẵn, nên đây là thông tin chứ không phải nút bấm."
            )
        }
        return ExposureInfo(
            title: "KHÔNG LỘ · KERNEL VẪN KÍN",
            level: .idle,
            note: "iOS \(ios) trên \(device?.name ?? "máy này") không có đường đọc kernel công khai. "
                + "Không phải app hỏng — chỉ là tầng kernel không mở. Đường ngoại tuyến (A) vẫn dùng được đủ 4 bước: "
                + "bóc offset · sửa IPA · nhúng dylib · tự ký."
        )
    }

    // MARK: - Tầng đường đi

    static func jailbreakAvailable(_ dev: DeviceRecord, _ major: Int, _ minor: Int) -> Bool {
        if dev.checkm8 && palera1nWindow.contains(major, minor) { return true }
        if dev.arch == "arm64e" && dopamineWindow.contains(major, minor) { return true }
        return false
    }

    static func grade(device: DeviceRecord?, ios: String, build: String) -> PathGrade {
        let v = parse(ios)
        guard let dev = device else { return .offline }
        if jailbreakAvailable(dev, v.major, v.minor) { return .jailbreak }
        if trollStoreSupported(major: v.major, minor: v.minor, build: build) { return .troll }
        return .offline
    }

    // MARK: Đánh giá máy đang chạy

    static func report(machine: String, ios: String, build: String) -> KernelSupportReport {
        let v = parse(ios)
        let dev = device(machine)
        let g = grade(device: dev, ios: ios, build: build)
        let jb = dev.map { jailbreakAvailable($0, v.major, v.minor) } ?? false
        let troll = trollStoreSupported(major: v.major, minor: v.minor, build: build)

        // ── Nhóm 1: LUÔN CÓ (không cần jailbreak) ────────────────────────────

        let offsetItem = SupportItem(
            id: "offset",
            title: "Bóc offset từ kernelcache",
            verdict: .yes,
            tool: "Mach-O parser trong app",
            note: "Chỉ cần tệp kernelcache đúng build. Không cần jailbreak, không cần kernel R/W. "
                + "Bản kernelcache nén kiểu mới app sẽ báo không bóc được chứ không đoán số.",
            needsEnvironment: false,
            fallback: "—"
        )

        let patchItem = SupportItem(
            id: "ipapatch",
            title: "Sửa byte trong gói IPA",
            verdict: .yes,
            tool: "IPA LAB · Zip + Mach-O",
            note: "Mở .ipa bằng Files rồi sửa tại chỗ. Đây là tệp trên máy bạn — không xin quyền của app khác.",
            needsEnvironment: false,
            fallback: "—"
        )

        let injectItem = SupportItem(
            id: "ipainject",
            title: "Nhúng dylib vào gói IPA",
            verdict: .yes,
            tool: "IPA LAB · LC_LOAD_DYLIB",
            note: "Thêm lệnh load vào từng kiến trúc arm64, tự nới header nếu thiếu chỗ, xuất .ipa chưa ký.",
            needsEnvironment: false,
            fallback: "—"
        )

        let signItem = SupportItem(
            id: "sign",
            title: "Ký & cài IPA đã patch",
            verdict: .yes,
            tool: "Sideloadly / ESign / AltStore / TrollStore",
            note: "Luôn làm được. Chứng chỉ cá nhân: 7 ngày phải ký lại, tối đa 3 app. "
                + "IPA LAB xuất gói chưa ký, phần ký nằm ngoài app.",
            needsEnvironment: false,
            fallback: "—"
        )

        // ── Nhóm 2: CẦN MÔI TRƯỜNG ───────────────────────────────────────────

        let kfdOK = kfdWindow.contains(v.major, v.minor) && dev != nil
        let kfdItem = SupportItem(
            id: "kfd",
            title: "Đọc kernel trong máy (kfd)",
            verdict: kfdOK ? .yes : (dev == nil ? .unknown : .no),
            tool: "kfd (kernel file descriptor)",
            note: kfdOK
                ? "iOS \(ios) nằm trong cửa sổ kfd \(kfdWindow.text). Vẫn phải tự chạy primitive — app không nhúng sẵn."
                : "iOS \(ios) nằm ngoài cửa sổ kfd \(kfdWindow.text) → chưa có primitive đọc kernel từ userland. "
                    + "Không ảnh hưởng 4 đường ngoại tuyến ở trên.",
            needsEnvironment: true,
            fallback: "Bóc offset từ kernelcache đúng build (đường A) — vẫn ra số thật, chỉ không đọc được kernel đang chạy."
        )

        var jailVerdict: SupportVerdict = .no
        var jailTool = "—"
        var jailNote = "iOS \(ios) trên \(dev?.name ?? machine) không có jailbreak công khai trong dữ liệu \(dataDate). "
            + "Không sao — 4 đường ngoại tuyến vẫn nguyên."

        if jb, let d = dev {
            jailVerdict = .yes
            if d.checkm8 {
                jailTool = "palera1n (bootrom checkm8)"
                jailNote = "\(d.soc) thuộc dải checkm8 và iOS \(ios) nằm trong cửa sổ palera1n \(palera1nWindow.text). "
                    + "Cần máy tính để boot, mỗi lần khởi động lại phải chạy lại."
            } else {
                jailTool = "Dopamine (rootless)"
                jailNote = "iOS \(ios) nằm trong cửa sổ Dopamine \(dopamineWindow.text). Bản rootless: tweak phải là rootless."
            }
        } else if dev == nil {
            jailVerdict = .unknown
            jailNote = "Mã máy \(machine) không có trong bảng nên app không kết luận — không đoán."
        }

        let jailItem = SupportItem(id: "jailbreak", title: "Jailbreak", verdict: jailVerdict,
                                   tool: jailTool, note: jailNote,
                                   needsEnvironment: true,
                                   fallback: "Không cần JB vẫn patch và cài được IPA (đường A).")

        let kernelItem = SupportItem(
            id: "kernelrw",
            title: "Ghi kernel (R/W)",
            verdict: jb ? .yes : (dev == nil ? .unknown : .no),
            tool: jb ? "PPL bypass của bản jailbreak" : "—",
            note: jb
                ? "Có môi trường jailbreak là điều kiện cần. Vẫn phải có module primitive tương ứng đúng build."
                : "Không có jailbreak → không có đường ghi kernel. TrollStore một mình KHÔNG cho kernel R/W "
                    + "(nó chỉ lách kiểm tra chữ ký), nên đừng tin app nào nói ngược lại.",
            needsEnvironment: true,
            fallback: "Sửa tĩnh trong gói IPA (đường A) — không cần ghi kernel."
        )

        // ── Đường can thiệp lúc game đang chạy (đây là chỗ hay bị hiểu thành "app vô dụng") ──

        var procVerdict: SupportVerdict = .no
        var procTool = "task_for_pid + inject"
        var procNote = "iOS \(ios) trên máy này không cho app gắn vào tiến trình \(gameName). "
            + "Đây là giới hạn của iOS, KHÔNG phải app thiếu tính năng: mọi app ký thường đều bị chặn như nhau. "
            + "Đường thay thế thật: sửa gói IPA trong IPA LAB rồi cài lại."
        if jb {
            procVerdict = .conditional
            procNote = "Có môi trường jailbreak. Còn thiếu: bảng offset đúng build FF của bạn + module hook. "
                + "Có đủ hai thứ đó mới gọi là chạy thật."
        } else if troll {
            procVerdict = .conditional
            procTool = "TrollStore + inject vào app đã cài"
            procNote = "Có TrollStore: chèn dylib vào app đã cài được, không cần JB. "
                + "Nhưng task_for_pid vẫn bị chặn → đây là TÙY, không phải CÓ."
        } else if dev == nil {
            procVerdict = .unknown
            procNote = "Chưa có dữ liệu cho mã máy \(machine)."
        }
        let procItem = SupportItem(id: "process", title: "Gắn vào tiến trình \(gameName)",
                                   verdict: procVerdict, tool: procTool, note: procNote,
                                   needsEnvironment: true,
                                   fallback: "IPA LAB: nhúng dylib vào gói → xuất IPA → tự ký → cài (đường A).")

        let items = [offsetItem, patchItem, injectItem, signItem, kfdItem, jailItem, kernelItem, procItem]

        // ── Kết luận đầu trang ──────────────────────────────────────────────

        let headline: String
        var level: Level = .ok

        switch g {
        case .jailbreak:
            headline = "ĐỦ 4 ĐƯỜNG NGOẠI TUYẾN + CÓ MÔI TRƯỜNG JB"
        case .troll:
            headline = "4 ĐƯỜNG NGOẠI TUYẾN + TROLLSTORE"
        case .offline:
            headline = "4 ĐƯỜNG NGOẠI TUYẾN — DÙNG ĐƯỢC NGAY, KHÔNG CẦN JB"
        }

        if dev == nil {
            level = .warn
        }

        return KernelSupportReport(
            machine: machine,
            device: dev,
            ios: ios,
            build: build,
            items: items,
            noJBPaths: noJBPaths,
            exposure: exposure(device: dev, ios: ios),
            grade: g,
            headline: dev == nil ? "4 ĐƯỜNG NGOẠI TUYẾN VẪN DÙNG ĐƯỢC · MÁY CHƯA CÓ TRONG BẢNG" : headline,
            headlineLevel: level,
            dataDate: dataDate,
            disclaimer: disclaimer
        )
    }

    /// Tên game đang nhắm tới, dùng chung với AimEngine.targetName.
    static var gameName: String { "Free Fire / FF MAX" }

    // MARK: - Ma trận theo thiết bị × iOS

    /// Các cột iOS lớn hiển thị trong bảng.
    static let matrixColumns: [Int] = [15, 16, 17, 18, 26, 27]

    static func trollStoreSupported(major: Int, minor: Int, build: String) -> Bool {
        if major == 16 && minor == 7 { return build.uppercased() == trollStoreBuildSpecial }
        return trollStoreWindows.contains { $0.contains(major, minor) }
    }

    /// Ô trong bảng: KHÔNG còn ✗. Mọi máy × mọi iOS đều có ít nhất tầng A.
    static func grade(device: DeviceRecord, iosMajor: Int) -> PathGrade {
        if device.checkm8 && palera1nWindow.contains(iosMajor, 0) { return .jailbreak }
        if device.arch == "arm64e" && dopamineWindow.contains(iosMajor, 0) { return .jailbreak }
        if trollStoreWindows.contains(where: { $0.contains(iosMajor, 0) }) { return .troll }
        return .offline
    }

    /// true = tầng này CHỈ đúng một phần dòng iOS đó (ví dụ iOS 16 chỉ tới 16.6, 16.7+ thì không).
    /// Có cờ này để app không ghi một đằng rồi máy bạn lại khác.
    static func gradePartial(device: DeviceRecord, iosMajor: Int) -> Bool {
        // Dopamine: 15.0–16.6 → iOS 15 trọn vẹn, iOS 16 chỉ tới .6
        if device.arch == "arm64e" && dopamineWindow.contains(iosMajor, 0) && iosMajor == 16 { return true }
        // TrollStore: 16.7 chỉ đúng bản RC 20H18; 17 chỉ đúng 17.0
        if trollStoreWindows.contains(where: { $0.contains(iosMajor, 0) }) && iosMajor >= 16 { return true }
        // palera1n trên 18.x phụ thuộc bản palera1n
        if device.checkm8 && iosMajor >= 18 { return true }
        return false
    }

    /// Vì sao ô đó ở tầng đó — viết bằng lời, không mã hoá, nói rõ dải con.
    static func gradeNote(device: DeviceRecord, iosMajor: Int) -> String {
        switch grade(device: device, iosMajor: iosMajor) {
        case .jailbreak:
            if device.checkm8 {
                if iosMajor >= 18 {
                    return "A + C*: \(device.soc) có checkm8, palera1n chạy được trên iOS \(iosMajor).x nhưng tùy bản palera1n — "
                        + "phải thử, không hứa trước. Tầng A không phụ thuộc gì, luôn dùng được."
                }
                return "A + C: \(device.soc) có checkm8 và iOS \(iosMajor).x nằm trong cửa sổ palera1n → có JB. "
                    + "Can thiệp được lúc game chạy, nhưng cần offset đúng build."
            }
            if iosMajor == 16 {
                return "A + C*: iOS 16 chỉ có JB ở 16.0–16.6.1 (Dopamine). Từ 16.7 trở lên — như 16.7.16 — "
                    + "dòng này tụt về tầng A. Đây chính là lý do máy bạn hiện A chứ không phải C."
            }
            return "A + C: iOS 15.x nằm trong cửa sổ Dopamine \(dopamineWindow.text) → có JB rootless. "
                + "Cần offset đúng build mới hook được."
        case .troll:
            if iosMajor == 17 {
                return "A + B*: chỉ 17.0 nằm trong dải TrollStore. Từ 17.1 trở lên Apple đã vá → chỉ còn tầng A."
            }
            if iosMajor == 16 {
                return "A + B*: 16.0–16.6.1 có TrollStore; 16.7 chỉ đúng bản RC 20H18. Bản thường 16.7.x → chỉ còn tầng A."
            }
            return "A + B: iOS \(iosMajor).x nằm trong dải TrollStore → cài IPA không cần chứng chỉ, "
                + "chèn tweak vào app đã cài. Không có kernel R/W."
        case .offline:
            if device.checkm8 {
                return "A: bóc offset · sửa IPA · nhúng dylib · tự ký — luôn dùng được. "
                    + "iOS \(iosMajor).x nằm ngoài cửa sổ palera1n nên chưa có JB cho bản này."
            }
            return "A: bóc offset · sửa IPA · nhúng dylib · tự ký — dùng được ngay, không cần JB. "
                + "iOS \(iosMajor).x không có môi trường nào cho kernel, nên chỉ không can thiệp được lúc game đang chạy."
        }
    }

    // MARK: - Giải thích "KHÔNG HỖ TRỢ" cho người dùng

    struct ExplainBlock: Identifiable {
        let id: String
        let title: String
        let body: String
    }

    static let explainBlocks: [ExplainBlock] = [
        ExplainBlock(
            id: "what",
            title: "「KHÔNG HỖ TRỢ」 chỉ nói về MỘT đường",
            body: "Trước đây bảng chỉ trả lời một câu: “iOS này có jailbreak không?”. Không có jailbreak thì nó ghi KHÔNG — "
                + "nhìn như app vô dụng trên máy bạn. Nhưng app có 7 đường khác nhau; trong đó 4 đường KHÔNG cần "
                + "jailbreak và không phụ thuộc phiên bản iOS. Giờ bảng ghi theo tầng A/B/C để bạn thấy đúng cái đang dùng được."
        ),
        ExplainBlock(
            id: "a",
            title: "Tầng A — ngoại tuyến (mọi iOS 15 → 27)",
            body: "Bóc offset từ kernelcache đúng build · sửa byte trong gói IPA · nhúng dylib vào gói · tự ký và cài. "
                + "Bốn việc này chỉ đụng vào tệp trên máy bạn, iOS không có lý do gì chặn. "
                + "Đổi lại: bạn sửa gói TRƯỚC khi cài, không sửa được lúc game đang chạy."
        ),
        ExplainBlock(
            id: "b",
            title: "Tầng B — thêm TrollStore",
            body: "Cài IPA không cần chứng chỉ, chèn tweak vào app đã cài. Có trên một số dải iOS nhất định. "
                + "Vẫn KHÔNG có kernel R/W — ai nói TrollStore đọc được kernel là nói sai."
        ),
        ExplainBlock(
            id: "c",
            title: "Tầng C — thêm jailbreak",
            body: "Chỉ có khi máy thuộc dải checkm8 (A5–A11) hoặc iOS nằm trong cửa sổ Dopamine (15.0–16.6). "
                + "Đây là tầng duy nhất can thiệp được vào tiến trình game — và vẫn cần bảng offset đúng build FF của bạn."
        ),
        ExplainBlock(
            id: "exposure",
            title: "“Lộ kernel” là gì",
            body: "Kernel là lõi của iOS. “Lộ” = có đường đọc/ghi vào lõi đó. Có 2 kiểu: "
                + "① qua bootrom checkm8 (A5–A11) — lỗi ở phần cứng, Apple không vá được, nên lộ vĩnh viễn; "
                + "② qua lỗi phần mềm (kfd, iOS 14.0–16.6) — chỉ đúng bản đó, bản sau Apple vá. "
                + "Máy không lộ kernel thì không phải máy hỏng: vẫn dùng tầng A bình thường, chỉ là lõi vẫn kín."
        ),
        ExplainBlock(
            id: "honest",
            title: "App không hứa thay phần cứng",
            body: "Không app nào biến A12 thành checkm8 được, và không app nào tự tạo ra offset thật khi chưa có kernelcache "
                + "đúng build. Chỗ nào thiếu, app ghi thiếu — đó là lý do các dòng có thể hiện ✗ mà app vẫn chạy đúng việc."
        )
    ]

    // MARK: - Xuất bảng

    static func exportJSON() -> Data? {
        var rows: [[String: Any]] = []
        for d in devices {
            var row: [String: Any] = [
                "machine": d.machine,
                "name": d.name,
                "soc": d.soc,
                "arch": d.arch,
                "checkm8": d.checkm8
            ]
            var cells: [String: String] = [:]
            for major in matrixColumns {
                let g = grade(device: d, iosMajor: major)
                cells["iOS\(major)"] = g.rawValue + (gradePartial(device: d, iosMajor: major) ? "*" : "")
            }
            row["grade"] = cells
            row["partial"] = matrixColumns.reduce(into: [String: Bool]()) { dict, major in
                dict["iOS\(major)"] = gradePartial(device: d, iosMajor: major)
            }
            rows.append(row)
        }
        let root: [String: Any] = [
            "schema": 2,
            "data_date": dataDate,
            "game": gameName,
            "columns": matrixColumns,
            "grades": [
                "A": "ngoại tuyến — luôn có, không cần jailbreak",
                "B": "A + TrollStore",
                "C": "A + jailbreak"
            ],
            "always_available": noJBPaths.map { ["id": $0.id, "title": $0.title, "route": $0.route] },
            "windows": [
                "trollstore": trollStoreWindows.map { $0.text },
                "trollstore_build_special": trollStoreBuildSpecial,
                "kfd": kfdWindow.text,
                "dopamine": dopamineWindow.text,
                "palera1n": palera1nWindow.text
            ],
            "disclaimer": disclaimer,
            "devices": rows
        ]
        return try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
    }
}


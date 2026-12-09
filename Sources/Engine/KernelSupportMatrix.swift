//
//  KernelSupportMatrix.swift
//  PEDINHIOS AIMLOCK
//
//  Ma trận "kernel hỗ trợ những thiết bị nào" — dữ liệu tĩnh + đối chiếu với máy đang chạy.
//
//  Nguyên tắc:
//    · Chỉ kết luận từ (machine id + iOS + build) THẬT của máy.
//    · Máy không có trong bảng  ->  "CHƯA CÓ DỮ LIỆU", không đoán, không làm tròn lên.
//    · Mỗi dòng đều ghi rõ DỰA VÀO CÁI GÌ (bootrom checkm8 / kfd / CoreTrust / palera1n / Dopamine).
//    · Bảng là dữ liệu TĨNH, có ngày. Tool ngoài đời cập nhật thì bảng này cũ đi — app ghi ngày
//      để bạn tự biết mức tin cậy, không giả vờ là "mới nhất".
//
//  Đây là phần thông tin: nó KHÔNG mang exploit, KHÔNG bật được gì thêm.
//  Nó chỉ trả lời đúng một câu: máy này có đường nào thật, và vì sao.
//

import Foundation

// MARK: - Mức hỗ trợ

enum SupportVerdict: String, Codable {
    case yes
    case conditional
    case no
    case unknown

    var glyph: String {
        switch self {
        case .yes:          return "✓"
        case .conditional:  return "~"
        case .no:           return "✗"
        case .unknown:      return "?"
        }
    }

    var text: String {
        switch self {
        case .yes:          return "CÓ"
        case .conditional:  return "TÙY"
        case .no:           return "KHÔNG"
        case .unknown:      return "CHƯA RÕ"
        }
    }

    var level: Level {
        switch self {
        case .yes:          return .ok
        case .conditional:  return .warn
        case .no:           return .bad
        case .unknown:      return .idle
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
    let headline: String
    let headlineLevel: Level
    let dataDate: String
    let disclaimer: String
}

// MARK: - Ma trận

enum KernelSupportMatrix {

    /// Ngày chốt dữ liệu. Bảng không tự cập nhật — đây là con số để bạn biết nó cũ hay mới.
    static let dataDate = "2025"

    static let disclaimer =
        "Bảng là dữ liệu tĩnh, chốt ở thời điểm ghi trên. Công cụ ngoài đời (TrollStore, palera1n, Dopamine, kfd…) "
        + "cập nhật liên tục nên bảng này có thể cũ hơn thực tế. App không tự tải bảng mới và không hứa thay đổi theo."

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

    // MARK: Đánh giá máy đang chạy

    static func report(machine: String, ios: String, build: String) -> KernelSupportReport {
        let v = parse(ios)
        let dev = device(machine)

        // 1. Bóc offset từ kernelcache (thuần đọc tệp — không cần quyền hệ thống)
        let offsetItem = SupportItem(
            id: "offset",
            title: "Bóc offset từ kernelcache",
            verdict: .yes,
            tool: "Mach-O parser trong app",
            note: "Chỉ cần tệp kernelcache đúng build. Không cần jailbreak, không cần kernel R/W. "
                + "Bản kernelcache nén kiểu mới app sẽ báo không bóc được chứ không đoán số."
        )

        // 2. kfd — đọc kernel từ userland
        let kfdOK = kfdWindow.contains(v.major, v.minor) && dev != nil
        let kfdItem = SupportItem(
            id: "kfd",
            title: "Đọc kernel trong máy (kfd)",
            verdict: kfdOK ? .yes : (dev == nil ? .unknown : .no),
            tool: "kfd (kernel file descriptor)",
            note: kfdOK
                ? "iOS \(ios) nằm trong cửa sổ kfd \(kfdWindow.text). Vẫn phải tự chạy primitive — app không nhúng sẵn."
                : "iOS \(ios) nằm ngoài cửa sổ kfd \(kfdWindow.text) → không có primitive đọc kernel từ userland."
        )

        // 3. Jailbreak
        let checkm8JA = (dev?.checkm8 ?? false) && palera1nWindow.contains(v.major, v.minor)
        let dopamineJA = dev?.arch == "arm64e" && dopamineWindow.contains(v.major, v.minor)
        let troll = trollStoreSupported(major: v.major, minor: v.minor, build: build)

        var jailVerdict: SupportVerdict = .no
        var jailTool = "—"
        var jailNote = "iOS \(ios) trên \(dev?.name ?? machine) không có jailbreak công khai trong dữ liệu \(dataDate)."

        if checkm8JA {
            jailVerdict = .yes
            jailTool = "palera1n (bootrom checkm8)"
            jailNote = "\(dev?.soc ?? "SoC") thuộc dải checkm8 và iOS \(ios) nằm trong cửa sổ palera1n \(palera1nWindow.text). "
                + "Cần máy tính để boot, mỗi lần khởi động lại phải chạy lại."
        } else if dopamineJA {
            jailVerdict = .yes
            jailTool = "Dopamine (rootless)"
            jailNote = "iOS \(ios) nằm trong cửa sổ Dopamine \(dopamineWindow.text). Bản rootless: tweak phải là rootless."
        } else if dev == nil {
            jailVerdict = .unknown
            jailTool = "—"
            jailNote = "Mã máy \(machine) không có trong bảng nên app không kết luận — không đoán."
        }

        let jailItem = SupportItem(id: "jailbreak", title: "Jailbreak", verdict: jailVerdict, tool: jailTool, note: jailNote)

        // 4. Kernel R/W — cần primitive sau khi đã có môi trường
        let kernelItem = SupportItem(
            id: "kernelrw",
            title: "Ghi kernel (R/W)",
            verdict: jailVerdict,
            tool: jailVerdict == .yes ? "PPL bypass của bản jailbreak" : "—",
            note: jailVerdict == .yes
                ? "Có môi trường jailbreak là điều kiện cần. Vẫn phải có module primitive tương ứng đúng build."
                : "Không có jailbreak → không có đường ghi kernel. TrollStore một mình KHÔNG cho kernel R/W "
                    + "(nó chỉ lách kiểm tra chữ ký), nên đừng tin app nào nói ngược lại."
        )

        // 5. TrollStore
        let trollItem = SupportItem(
            id: "trollstore",
            title: "TrollStore",
            verdict: troll ? .yes : (dev == nil ? .unknown : .no),
            tool: "CoreTrust (CVE-2023-41991)",
            note: troll
                ? "iOS \(ios)\(v.major == 16 && v.minor == 7 ? " build \(build)" : "") nằm trong dải hỗ trợ TrollStore."
                : "iOS \(ios) nằm ngoài dải TrollStore (14.0–15.4.1 / 15.5–16.6.1 / 16.7 RC 20H18 / 17.0). "
                    + "16.7.1 trở lên và 18.x không có."
        )

        // 6. Can thiệp vào tiến trình game
        var procVerdict: SupportVerdict = .no
        var procNote = "Không có môi trường nào cho phép gắn vào tiến trình \(gameName) trên build này. "
            + "Trên máy này app sẽ hiện KHÔNG KHẢ DỤNG và khoá nút — đúng như bạn yêu cầu, không giả vờ."
        if jailVerdict == .yes {
            procVerdict = .conditional
            procNote = "Có môi trường jailbreak. Còn thiếu: bảng offset đúng build FF của bạn + module hook. "
                + "Có đủ hai thứ đó mới gọi là chạy thật."
        } else if troll {
            procVerdict = .conditional
            procNote = "TrollStore cho đọc/ghi được nhiều chỗ hơn app thường, nhưng task_for_pid vẫn bị chặn "
                + "nếu không có kernel primitive. Vì vậy đây chỉ là TÙY, không phải CÓ."
        } else if dev == nil {
            procVerdict = .unknown
            procNote = "Chưa có dữ liệu cho mã máy \(machine)."
        }
        let procItem = SupportItem(id: "process", title: "Gắn vào tiến trình \(gameName)",
                                   verdict: procVerdict, tool: "task_for_pid + inject", note: procNote)

        // 7. Ký IPA — luôn làm được, không phụ thuộc máy
        let signItem = SupportItem(
            id: "sign",
            title: "Ký & cài IPA đã patch",
            verdict: .yes,
            tool: "Sideloadly / ESign / TrollStore",
            note: "Luôn làm được. Chứng chỉ cá nhân: 7 ngày phải ký lại, tối đa 3 app. "
                + "IPA LAB xuất gói chưa ký, phần ký nằm ngoài app."
        )

        let items = [offsetItem, kfdItem, jailItem, kernelItem, trollItem, procItem, signItem]

        // Kết luận đầu trang
        var headline: String
        var level: Level
        if jailVerdict == .yes {
            headline = "CÓ ĐƯỜNG — nhưng vẫn cần offset đúng build"
            level = .ok
        } else if troll {
            headline = "CHỈ MỞ RỘNG ĐƯỢC QUYỀN ĐỌC — chưa can thiệp được tiến trình game"
            level = .warn
        } else if dev == nil {
            headline = "CHƯA CÓ DỮ LIỆU CHO MÁY NÀY"
            level = .idle
        } else {
            headline = "KHÔNG CÓ ĐƯỜNG can thiệp trong game trên build này"
            level = .bad
        }

        return KernelSupportReport(
            machine: machine,
            device: dev,
            ios: ios,
            build: build,
            items: items,
            headline: headline,
            headlineLevel: level,
            dataDate: dataDate,
            disclaimer: disclaimer
        )
    }

    /// Tên game đang nhắm tới, dùng chung với AimEngine.targetName.
    static var gameName: String { "Free Fire / FF MAX" }

    // MARK: - Ma trận theo thiết bị × iOS

    /// Các cột iOS lớn hiển thị trong bảng.
    static let matrixColumns: [Int] = [15, 16, 17, 18, 26]

    static func trollStoreSupported(major: Int, minor: Int, build: String) -> Bool {
        if major == 16 && minor == 7 { return build.uppercased() == trollStoreBuildSpecial }
        return trollStoreWindows.contains { $0.contains(major, minor) }
    }

    /// Ô trong bảng: thiết bị này ở iOS lớn này thì có đường nào.
    static func cell(device: DeviceRecord, iosMajor: Int) -> SupportVerdict {
        switch iosMajor {
        case 15:
            if device.checkm8 { return .yes }                       // palera1n
            if device.arch == "arm64e" { return .yes }              // Dopamine 15.0–15.8
            return .unknown
        case 16:
            if device.checkm8 { return .yes }                       // palera1n
            if device.arch == "arm64e" { return .conditional }      // 16.0–16.6.1 được, 16.7+ không
            return .unknown
        case 17:
            if device.checkm8 { return .yes }                       // palera1n 17.x
            return .no                                              // A12+: không có
        case 18:
            if device.checkm8 { return .conditional }               // palera1n, phụ thuộc bản
            return .no
        case 26:
            return .unknown                                         // chưa có dữ liệu công khai
        default:
            return .unknown
        }
    }

    static func cellNote(device: DeviceRecord, iosMajor: Int) -> String {
        switch iosMajor {
        case 15:
            if device.checkm8 { return "palera1n trên \(device.soc) (checkm8)." }
            if device.arch == "arm64e" { return "Dopamine rootless 15.0–15.8." }
            return "Không có dữ liệu."
        case 16:
            if device.checkm8 { return "palera1n trên \(device.soc) (checkm8)." }
            if device.arch == "arm64e" {
                return "16.0–16.6.1: Dopamine / kfd. Từ 16.7 trở đi: không còn (chỉ 16.7 RC 20H18 có TrollStore)."
            }
            return "Không có dữ liệu."
        case 17:
            if device.checkm8 { return "palera1n trên checkm8 vẫn chạy 17.x." }
            return "A12 trở lên: không có jailbreak/kfd công khai trên 17.x."
        case 18:
            if device.checkm8 { return "palera1n 18.x — phụ thuộc bản palera1n, cần máy tính để boot." }
            return "A12 trở lên: chỉ ký IPA + patch gói, không có kernel primitive."
        case 26:
            return "Chưa có dữ liệu công khai tính đến \(dataDate)."
        default:
            return "Không có dữ liệu."
        }
    }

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
                cells["iOS\(major)"] = cell(device: d, iosMajor: major).rawValue
            }
            row["support"] = cells
            rows.append(row)
        }
        let root: [String: Any] = [
            "schema": 1,
            "data_date": dataDate,
            "game": gameName,
            "columns": matrixColumns,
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

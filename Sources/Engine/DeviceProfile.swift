//
//  DeviceProfile.swift
//  PEDINHIOS AIMLOCK
//
//  Nhận diện thiết bị + phiên bản iOS bằng dữ liệu thật của máy.
//  Không đoán, không hard-code "iPhone XS" cho mọi máy.
//

import Foundation
import UIKit
import Darwin

struct DeviceProfile {

    // MARK: - Lấy thông tin thật từ kernel

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    /// Mã máy thật, ví dụ "iPhone11,2" (iPhone XS).
    static let machine: String = sysctlString("hw.machine") ?? "unknown"

    /// Tên thương mại suy ra từ mã máy.
    static let marketingName: String = DeviceProfile.name(for: machine)

    /// Phiên bản iOS người dùng đang chạy, ví dụ "18.7.1".
    static var iosVersion: String { UIDevice.current.systemVersion }

    static var iosParts: (major: Int, minor: Int) {
        let parts = iosVersion.split(separator: ".").compactMap { Int($0) }
        return (parts.first ?? 0, parts.count > 1 ? parts[1] : 0)
    }

    /// App yêu cầu iOS 15 trở lên.
    static var meetsMinimumOS: Bool { iosParts.major >= 15 }

    static var chipFamily: String {
        guard machine.hasPrefix("iPhone") else { return "—" }
        let generation = Int(machine.dropFirst("iPhone".count).split(separator: ",").first ?? "0") ?? 0
        switch generation {
        case 10, 11: return "A12 Bionic"
        case 12:     return "A13 Bionic"
        case 13:     return "A14 Bionic"
        case 14:     return "A15 Bionic"
        case 15:     return "A16 Bionic"
        case 16:     return "A17 Pro"
        case 17:     return "A18 / A18 Pro"
        case 18:     return "A19 / A19 Pro"
        default:     return "Apple Silicon"
        }
    }

    /// Máy dùng chip A12 trở lên (arm64e) hay chip cũ (arm64).
    static var isArm64e: Bool {
        // iPhone11,x bắt đầu từ A12 (arm64e); bổ sung các thế hệ mới hơn.
        // Đây là nhận diện theo mã máy, không phải bằng chứng app có quyền Kernel.
        let prefixes = ["iPhone11,", "iPhone12,", "iPhone13,", "iPhone14,",
                        "iPhone15,", "iPhone16,", "iPhone17,", "iPhone18,",
                        "iPad13,", "iPad14,", "iPad15,", "iPad16,"]
        return prefixes.contains { machine.hasPrefix($0) }
    }

    static var screenPoints: String {
        let b = UIScreen.main.bounds
        return "\(Int(b.width))×\(Int(b.height)) pt"
    }

    static var screenScale: String { "\(Int(UIScreen.main.scale))x" }

    /// Nhãn ngắn để hiện trên header.
    static var shortLabel: String { "\(marketingName) · iOS \(iosVersion)" }

    // MARK: - Ghi chú tương thích (nói thật, không hứa)

    /// App (giao diện + quản lý tệp + giải mã gói patch) chạy được trên mọi máy iOS 15+.
    /// Nhưng phần can thiệp vào tiến trình game thì phụ thuộc quyền thật của máy,
    /// và app sẽ tự đo chứ không tuyên bố trước.
    static var compatibilityNote: String {
        let (major, _) = iosParts
        if major < 15 {
            return "Máy đang chạy iOS \(iosVersion) — app cần iOS 15 trở lên."
        }
        if major >= 17 {
            return "iOS \(iosVersion): giao diện, quản lý tệp và quyền hệ thống chạy bình thường. Đường nạp payload vào game trên iOS 17–18 rất hạn chế; mục Hệ thống sẽ đo và báo đúng những gì máy này cho phép."
        }
        return "iOS \(iosVersion): app chạy đầy đủ phần giao diện/quản lý. Mức can thiệp vào game phụ thuộc quyền thật — xem mục Hệ thống."
    }

    // MARK: - Bảng mã máy → tên

    private static func name(for machine: String) -> String {
        let table: [String: String] = [
            "iPhone10,3": "iPhone X", "iPhone10,6": "iPhone X",
            "iPhone11,2": "iPhone XS", "iPhone11,4": "iPhone XS Max", "iPhone11,6": "iPhone XS Max",
            "iPhone11,8": "iPhone XR",
            "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max",
            "iPhone12,8": "iPhone SE (2)",
            "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12",
            "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
            "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max",
            "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13", "iPhone14,6": "iPhone SE (3)",
            "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
            "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max",
            "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
            "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
            "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max",
            "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus", "iPhone17,5": "iPhone 16e",
            "iPad13,18": "iPad (10)", "iPad14,3": "iPad Pro 11 (M2)"
        ]
        if let n = table[machine] { return n }
        if machine.hasPrefix("iPhone") { return "iPhone" }
        if machine.hasPrefix("iPad") { return "iPad" }
        if machine == "x86_64" || machine == "arm64" { return "Simulator" }
        return machine
    }
}

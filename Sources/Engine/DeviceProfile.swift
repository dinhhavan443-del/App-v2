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

    /// Chỉ hiện SoC khi mã máy đã được đối chiếu; mã lạ để CHƯA RÕ.
    static var chipFamily: String {
        let known: [String: String] = [
            "iPhone11,2": "A12 Bionic", "iPhone11,4": "A12 Bionic", "iPhone11,6": "A12 Bionic", "iPhone11,8": "A12 Bionic",
            "iPhone12,1": "A13 Bionic", "iPhone12,3": "A13 Bionic", "iPhone12,5": "A13 Bionic", "iPhone12,8": "A13 Bionic",
            "iPhone13,1": "A14 Bionic", "iPhone13,2": "A14 Bionic", "iPhone13,3": "A14 Bionic", "iPhone13,4": "A14 Bionic",
            "iPhone14,2": "A15 Bionic", "iPhone14,3": "A15 Bionic", "iPhone14,4": "A15 Bionic", "iPhone14,5": "A15 Bionic", "iPhone14,6": "A15 Bionic", "iPhone14,7": "A15 Bionic", "iPhone14,8": "A15 Bionic",
            "iPhone15,2": "A16 Bionic", "iPhone15,3": "A16 Bionic", "iPhone15,4": "A16 Bionic", "iPhone15,5": "A16 Bionic",
            "iPhone16,1": "A17 Pro", "iPhone16,2": "A17 Pro",
            "iPhone17,1": "A18 Pro", "iPhone17,2": "A18 Pro", "iPhone17,3": "A18", "iPhone17,4": "A18", "iPhone17,5": "A18",
            "iPad15,7": "A16 Bionic", "iPad15,8": "A16 Bionic"
        ]
        return known[machine] ?? "CHƯA RÕ"
    }

    /// Nhận diện arm64e chỉ với họ máy đã biết; không suy diễn từ mọi mã máy mới.
    static var isArm64e: Bool {
        let knownPrefixes = ["iPhone11,", "iPhone12,", "iPhone13,", "iPhone14,", "iPhone15,", "iPhone16,", "iPhone17,"]
        return knownPrefixes.contains { machine.hasPrefix($0) }
            || ["iPad15,7", "iPad15,8"].contains(machine)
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
            return "iOS \(iosVersion): nhận diện thiết bị và kiểm tra quyền bằng API hệ thống. Khả năng đọc kernel trực tiếp không được suy ra từ phiên bản iOS; mục Hệ thống chỉ báo quyền thực tế mà app được cấp."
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
            "iPad13,18": "iPad (10)", "iPad14,3": "iPad Pro 11 (M2)",
            "iPad15,7": "iPad (A16)", "iPad15,8": "iPad (A16)"
        ]
        if let n = table[machine] { return n }
        if machine.hasPrefix("iPhone") { return "iPhone" }
        if machine.hasPrefix("iPad") { return "iPad" }
        if machine == "x86_64" || machine == "arm64" { return "Simulator" }
        return machine
    }
}

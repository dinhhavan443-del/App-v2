//
//  CapabilityProbe.swift
//  PEDINHIOS AIMLOCK
//
//  Đo quyền THẬT của máy. Không giá trị nào được mặc định là "OK".
//  iOS chặn việc kiểm tra -> "KHÔNG XÁC ĐỊNH", không phải "đã cài", cũng không phải "chưa cài".
//

import Foundation
import UIKit
import Darwin

// MARK: - Kết quả "app đích có trên máy hay không"

enum InstallState: Equatable {
    case installed(via: String)
    case notInstalled(via: String)
    case unknown(reason: String)

    var isInstalled: Bool {
        if case .installed = self { return true }
        return false
    }

    var text: String {
        switch self {
        case .installed:    return "ĐÃ CÀI"
        case .notInstalled: return "KHÔNG THẤY"
        case .unknown:      return "KHÔNG XÁC ĐỊNH"
        }
    }

    var detail: String {
        switch self {
        case .installed(let via):    return "Phát hiện trên máy (qua \(via))."
        case .notInstalled(let via): return "Đã kiểm tra bằng \(via) nhưng không thấy app này."
        case .unknown(let why):      return why
        }
    }

    var level: Level {
        switch self {
        case .installed:    return .ok
        case .notInstalled: return .warn
        case .unknown:      return .idle
        }
    }
}

// MARK: - Ảnh chụp quyền

struct CapabilitySnapshot {
    var sandboxEscaped: Bool = false
    var taskForPid: Bool = false
    var kernelRW: Bool = false
    var kernelNote: String = "Không có API công khai cho app thường đọc/ghi bộ nhớ kernel trực tiếp. Kernel R/W được giữ KHÔNG nếu không có primitive đã xác minh."
    var installs: [String: InstallState] = [:]
    var containers: [String: String] = [:]
    var probedAt: Date?

    static let empty = CapabilitySnapshot()

    func install(_ bundleID: String) -> InstallState {
        installs[bundleID] ?? .unknown(reason: "Chưa đo.")
    }

    func container(_ bundleID: String) -> String? {
        containers[bundleID]
    }
}

// MARK: - Probe

@MainActor
final class CapabilityProbe {

    static let shared = CapabilityProbe()
    private init() {}

    // MARK: Sandbox

    /// Thử đọc những thư mục mà app nằm trong sandbox tuyệt đối không đọc được.
    /// Đọc được = máy đã mở sandbox (jailbreak / TrollStore + entitlement thật).
    var sandboxEscaped: Bool {
        let probes = [
            "/private/var/mobile/Containers/Data/Application",
            "/private/var/mobile/Containers/Bundle/Application",
            "/var/mobile/Library"
        ]
        for path in probes {
            if (try? FileManager.default.contentsOfDirectory(atPath: path)) != nil {
                return true
            }
        }
        return false
    }

    /// Gọi thật task_for_pid lên launchd (pid 1). Không có quyền thì thất bại.
    var taskForPidGranted: Bool {
        var port: mach_port_t = 0
        let result = task_for_pid(mach_task_self_, 1, &port)
        if result == KERN_SUCCESS {
            if port != 0 { mach_port_deallocate(mach_task_self_, port) }
            return true
        }
        return false
    }

    // MARK: Ảnh chụp tổng

    func snapshot() -> CapabilitySnapshot {
        var snap = CapabilitySnapshot()
        snap.probedAt = Date()
        snap.sandboxEscaped = sandboxEscaped
        snap.taskForPid = taskForPidGranted
        // Không đánh đồng jailbreak marker, task_for_pid hay kernelcache ngoại tuyến
        // với quyền đọc/ghi kernel trực tiếp. Chỉ báo CÓ khi có primitive được xác minh.
        snap.kernelRW = false
        snap.kernelNote = "Không có primitive kernel R/W được xác minh. Đọc kernelcache là phân tích tệp ngoại tuyến, không phải đọc RAM kernel đang chạy."
        for target in ContainerAccess.targets {
            snap.installs[target.id] = installState(bundleID: target.id)
            if let path = containerPath(bundleID: target.id) {
                snap.containers[target.id] = path
            }
        }
        return snap
    }

    // MARK: App đích

    func installState(bundleID: String) -> InstallState {
        let ownID = Bundle.main.bundleIdentifier ?? ""
        let result = PDInstallProbe(bundleID, ownID)

        if let state = result["state"] as? String {
            let via = (result["via"] as? String) ?? "LSApplicationWorkspace"
            if state == "installed" {
                return .installed(via: via)
            }
            if state == "notInstalled" {
                return .notInstalled(via: via)
            }
        }

        // Fallback: URL scheme của game (đã khai báo trong Info.plist).
        if let scheme = Self.schemeName(bundleID: bundleID),
           let url = URL(string: "\(scheme)://"),
           UIApplication.shared.canOpenURL(url) {
            return .installed(via: "URL scheme \(scheme)://")
        }

        // Fallback: nếu đã thoát sandbox thì đọc thẳng danh sách app.
        if sandboxEscaped, let found = Self.scanBundleFolders(bundleID: bundleID) {
            return .installed(via: found)
        }

        return .unknown(reason: "iOS chặn cả 3 cách kiểm tra trên máy này nên app không kết luận được — không đoán bừa.")
    }

    /// Đường dẫn container dữ liệu của app/game khác.
    /// Máy không có quyền đặc biệt -> nil, và đó là sự thật.
    func containerPath(bundleID: String) -> String? {
        PDContainerPath(bundleID)
    }

    private static func schemeName(bundleID: String) -> String? {
        switch bundleID {
        case "com.dts.freefireth":  return "freefire"
        case "com.dts.freefiremax": return "freefiremax"
        case "com.dts.freefiresg":  return "ffsg"
        default: return nil
        }
    }

    private static func scanBundleFolders(bundleID: String) -> String? {
        let roots = ["/var/containers/Bundle/Application",
                     "/private/var/containers/Bundle/Application"]
        for root in roots {
            guard let dirs = try? FileManager.default.contentsOfDirectory(atPath: root) else { continue }
            for dir in dirs {
                let appsRoot = root + "/" + dir
                guard let apps = try? FileManager.default.contentsOfDirectory(atPath: appsRoot) else { continue }
                for app in apps where app.hasSuffix(".app") {
                    let plist = appsRoot + "/" + app + "/Info.plist"
                    if let dict = NSDictionary(contentsOfFile: plist),
                       let bid = dict["CFBundleIdentifier"] as? String,
                       bid == bundleID {
                        return "quét Bundle"
                    }
                }
            }
        }
        return nil
    }
}

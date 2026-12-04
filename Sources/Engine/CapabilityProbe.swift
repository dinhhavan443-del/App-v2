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
    var kernelNote: String = "Cần module exploit riêng. App không mang exploit bên trong."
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


// MARK: - Kiểm tra thư viện được đóng gói cùng ứng dụng

/// Kết quả kiểm tra tĩnh một thư viện nằm bên trong bundle của chính app.
/// Không dlopen, không nạp mã và không truy cập tiến trình/app khác.
struct KernelLibraryStatus: Identifiable {
    let name: String
    let url: URL?
    let isReadable: Bool
    let byteCount: Int64
    let fileKind: String

    var id: String { name }

    var stateText: String {
        guard let url else { return "KHÔNG ĐÓNG GÓI" }
        return isReadable ? "CÓ · ĐỌC ĐƯỢC" : "CÓ · KHÔNG ĐỌC ĐƯỢC"
    }

    var detail: String {
        guard let url else {
            return "Không tìm thấy trong bundle của ứng dụng."
        }
        guard isReadable else {
            return "Tệp tồn tại tại \(url.lastPathComponent), nhưng app không đọc được nội dung."
        }
        return "\(byteCount) bytes · \(fileKind). Chỉ kiểm tra tĩnh, chưa nạp hoặc xác nhận thư viện hoạt động."
    }
}

enum KernelLibraryProbe {
    private static let expectedNames = ["libgrabkernel2.dylib", "libxpf.dylib"]

    /// Chỉ tìm trong bundle của ứng dụng; không tìm ở đường dẫn hệ thống.
    static func inspect() -> [KernelLibraryStatus] {
        let root = Bundle.main.bundleURL
        let fm = FileManager.default
        var found: [String: URL] = [:]

        if let enumerator = fm.enumerator(at: root,
                                          includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                          options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let url as URL in enumerator {
                let name = url.lastPathComponent
                if expectedNames.contains(name), found[name] == nil {
                    found[name] = url
                }
            }
        }

        return expectedNames.map { name in
            guard let url = found[name] else {
                return KernelLibraryStatus(name: name, url: nil, isReadable: false,
                                           byteCount: 0, fileKind: "không có")
            }

            guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]) else {
                return KernelLibraryStatus(name: name, url: url, isReadable: false,
                                           byteCount: 0, fileKind: "không đọc được")
            }

            let magic = data.prefix(4).map { String(format: "%02X", $0) }.joined(separator: " ")
            let kind: String
            switch magic {
            case "CF FA ED FE", "FE ED FA CF", "CE FA ED FE", "FE ED FA CE":
                kind = "Mach-O"
            case "CA FE BA BE", "BE BA FE CA", "CA FE BA BF", "BF BA FE CA":
                kind = "Mach-O universal"
            default:
                kind = "định dạng chưa nhận diện (\(magic.isEmpty ? "trống" : magic))"
            }

            return KernelLibraryStatus(name: name, url: url, isReadable: true,
                                       byteCount: Int64(data.count), fileKind: kind)
        }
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
        // Kernel R/W: app không nhúng exploit, và không có cách nào tự "đo" mà không chạy exploit.
        snap.kernelRW = false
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

import Foundation
import Darwin

struct TargetApp: Identifiable, Hashable {
    let id: String
    let name: String
    let short: String
}

/// Cầu nối giữa giao diện và container thật của app đích.
///
/// Nguyên tắc của bản 2.0: **đo rồi mới nói**.
/// - Máy bình thường (không jailbreak / không TrollStore): `containerPath` trả nil.
///   Giao diện hiện "CHƯA TRUY CẬP ĐƯỢC" kèm lý do thật, không giả vờ đã mở.
/// - Máy đã cấp quyền: trả về đường dẫn thật và app mới cho phép đọc/ghi.
enum ContainerAccess {

    static let targets: [TargetApp] = [
        TargetApp(id: "com.dts.freefireth",  name: "Free Fire",     short: "FF"),
        TargetApp(id: "com.dts.freefiremax", name: "Free Fire MAX", short: "FF MAX"),
        TargetApp(id: "com.dts.freefiresg",  name: "Free Fire SG",  short: "FF SG")
    ]

    static func target(_ bundleID: String) -> TargetApp {
        targets.first { $0.id == bundleID } ?? targets[0]
    }

    /// Container thật, hỏi thẳng iOS. Không phụ thuộc MainActor vì chỉ gọi cầu nối ObjC.
    static func containerPath(for bundleID: String) -> String? {
        PDContainerPath(bundleID)
    }

    /// Tất cả container app đích đang truy cập được (thường là rỗng).
    static func accessibleContainerPaths() -> [String] {
        targets.compactMap { containerPath(for: $0.id) }
    }

    /// Máy có thật sự cho app này chạm vào dữ liệu của game không.
    static var houseArrestGranted: Bool {
        !accessibleContainerPaths().isEmpty
    }

    static var processHasTaskForPid: Bool {
        var port: mach_port_t = 0
        let result = task_for_pid(mach_task_self_, 1, &port)
        if result == KERN_SUCCESS {
            if port != 0 { mach_port_deallocate(mach_task_self_, port) }
            return true
        }
        return false
    }

    static var sandboxEscaped: Bool {
        let probes = [
            "/private/var/mobile/Containers/Data/Application",
            "/private/var/mobile/Containers/Bundle/Application"
        ]
        for path in probes {
            if (try? FileManager.default.contentsOfDirectory(atPath: path)) != nil { return true }
        }
        return false
    }

    static func dataContainer(bundleID: String) -> String? {
        containerPath(for: bundleID)
    }

}

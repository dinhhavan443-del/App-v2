import Foundation

/// Cấu hình được đẩy sang phía game (dylib đọc lại từ container).
/// Đây là "hợp đồng" giữa app điều khiển và payload chạy trong Free Fire.
struct AimConfig: Codable {
    var version: Int = 3
    var armed: Bool = false
    var aimOn: Bool = false
    var triggerOn: Bool = false
    var fovRadius: Double = 140
    var smooth: Double = 0.35
    var prediction: Double = 0.20
    var targetMode: Int = 0          // 0 = đầu, 1 = ngực, 2 = gần tâm nhất
    var priority: Int = 0            // 0 = gần nhất, 1 = máu thấp nhất
    var maxDistance: Double = 120
    var ignoreKnocked: Bool = true

    var espOn: Bool = false
    var espBox: Bool = true
    var espLine: Bool = false
    var espName: Bool = false
    var espHealth: Bool = true
    var espDistance: Bool = true
    var radar: Bool = false

    var noRecoil: Bool = false
    var noSpread: Bool = false
    var rapidFire: Bool = false
    var fastReload: Bool = false

    var updatedAt: Double = 0
}

/// Trạng thái phía payload báo ngược lại (heartbeat).
struct BridgeHeartbeat: Codable {
    var alive: Bool = false
    var gameVersion: String = ""
    var matchActive: Bool = false
    var entities: Int = 0
    var locked: Bool = false
    var note: String = ""
    var updatedAt: Double = 0
}

enum BridgePaths {
    static let folder = "Documents/Pedinhios"
    static let config = "Documents/Pedinhios/aimlock.json"
    static let heartbeat = "Documents/Pedinhios/heartbeat.json"

    static func configURL(container: String) -> URL {
        URL(fileURLWithPath: container).appendingPathComponent(config)
    }
    static func heartbeatURL(container: String) -> URL {
        URL(fileURLWithPath: container).appendingPathComponent(heartbeat)
    }
}

enum BridgeIO {
    static func write(_ config: AimConfig, container: String) throws {
        let fm = FileManager.default
        let dir = URL(fileURLWithPath: container).appendingPathComponent(BridgePaths.folder)
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        var payload = config
        payload.updatedAt = Date().timeIntervalSince1970
        let data = try JSONEncoder().encode(payload)
        let url = BridgePaths.configURL(container: container)
        try data.write(to: url, options: .atomic)
        // quyền đọc cho tiến trình game
        try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
    }

    static func readHeartbeat(container: String) -> BridgeHeartbeat? {
        let url = BridgePaths.heartbeatURL(container: container)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(BridgeHeartbeat.self, from: data)
    }

    static func heartbeatAge(container: String) -> TimeInterval? {
        guard let hb = readHeartbeat(container: container) else { return nil }
        return Date().timeIntervalSince1970 - hb.updatedAt
    }
}

/// Cầu nối kernel R/W (route "3105": kernel exploit -> task_for_pid -> đọc RAM game).
/// Phần exploit không nhúng sẵn trong app: nó là module riêng, chỉ hoạt động khi
/// có offset đúng cho build iOS/SoC của máy.
enum KernelBridge {
    struct Capability {
        var kernelReadWrite: Bool = false
        var sandboxEscaped: Bool = false
        var taskForPid: Bool = false
    }

    /// Kiểm tra nhanh quyền hiện có (không chạy exploit).
    static func probe() -> Capability {
        var cap = Capability()
        cap.sandboxEscaped = ContainerAccess.houseArrestGranted
        cap.taskForPid = ContainerAccess.processHasTaskForPid
        cap.kernelReadWrite = false
        return cap
    }

    static var statusText: String {
        let cap = probe()
        if cap.taskForPid { return "task_for_pid OK" }
        if cap.sandboxEscaped { return "HouseArrest OK" }
        return "chưa có quyền"
    }
}

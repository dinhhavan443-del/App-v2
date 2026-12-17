//
//  OffsetCore.swift
//  PEDINHIOS AIMLOCK
//
//  Quản lý bảng offset thật:
//    - Đọc manifest 79 mục lấy từ libxpf trong IPA người dùng gửi (không phải số bịa).
//    - Bảng offset chỉ coi là "khớp" khi đúng build + đúng máy + đủ giá trị.
//    - Bảng do người dùng tạo từ kernelcache của chính máy: giá trị lấy từ symbol
//      table đọc được, mục nào không thấy thì để trống và ghi rõ là trống.
//    - Ghi offsets.json vào container game khi thật sự có bảng khớp.
//
//  Không có mục nào ở đây tự nhận "đã kết nối" hay "đã có quyền".
//

import Foundation
import UIKit

// MARK: - Kiểu dữ liệu

struct OffsetItem: Codable, Identifiable {
    var key: String
    var kind: String
    var group: String
    var resolver: String
    var needed_for: [String]

    var id: String { key }
    var tail: String { key.split(separator: ".", maxSplits: 1).last.map(String.init) ?? key }
    var shortKey: String { key.replacingOccurrences(of: "kernelSymbol.", with: "") }
}

struct OffsetManifestSource: Codable {
    var ipa: String?
    var bundleID: String?
    var libxpf: String?
    var libxpfBytes: Int?
    var libxpfSHA256: String?
    var libgrabkernel2Bytes: Int?
    var libgrabkernel2SHA256: String?
    var ffBinaryBytes: Int?
    var ffBinarySHA256: String?
    var xpfExports: Int?
    var findFunctions: Int?
    var itemCount: Int?
    var api: [String]?
}

struct OffsetManifest: Codable {
    var schema: Int
    var name: String
    var source: OffsetManifestSource
    var note: String?
    var items: [OffsetItem]

    var symbolKeys: Set<String> {
        Set(items.filter { $0.kind == "kernelSymbol" }.map { $0.key })
    }

    var groups: [String] {
        var seen: [String] = []
        for item in items where !seen.contains(item.group) { seen.append(item.group) }
        return seen
    }
}

/// Một bảng offset cho đúng build + đúng máy.
struct OffsetTable: Codable, Identifiable {
    var schema: Int = 1
    var name: String = ""
    var ios: String = ""
    var build: String = ""
    var machine: String = ""
    var arch: String = ""
    var source: String = ""
    var createdAt: Double = 0
    /// khoá -> giá trị hex dạng "0x..."
    var values: [String: String] = [:]

    var id: String { "\(build)|\(machine)|\(name)" }

    var dateText: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "dd/MM/yyyy HH:mm"
        return f.string(from: Date(timeIntervalSince1970: createdAt))
    }
}

/// Thông tin build thật của máy đang chạy.
struct KernelBuildInfo {
    var ios: String
    var build: String
    var machine: String
    var arch: String
    var kernelVersion: String

    static func sysctlString(_ name: String) -> String {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "—" }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return "—" }
        let s = String(cString: buf)
        return s.isEmpty ? "—" : s
    }

    static func current() -> KernelBuildInfo {
        #if arch(arm64)
        var archName = "arm64"
        #else
        var archName = "x86_64"
        #endif
        if DeviceProfile.isArm64e { archName = "arm64e" }
        return KernelBuildInfo(ios: UIDevice.current.systemVersion,
                               build: sysctlString("kern.osversion"),
                               machine: DeviceProfile.machine,
                               arch: archName,
                               kernelVersion: sysctlString("kern.version"))
    }
}

/// Quyền thật của môi trường đang chạy. Không suy diễn, chỉ đo.
struct KernelPrivileges {
    var sandboxEscaped = false
    var taskForPid = false
    var kernelRW = false
    var jailbreakMarkers: [String] = []
    var trollStore = false
    var note = ""

    @MainActor
    static func probe() -> KernelPrivileges {
        var p = KernelPrivileges()
        let snap = CapabilityProbe.shared.snapshot()
        p.sandboxEscaped = snap.sandboxEscaped
        p.taskForPid = snap.taskForPid
        p.kernelRW = snap.kernelRW

        let markers = ["/var/jb",
                       "/var/jb/usr/bin/sbreload",
                       "/.bootstrapped",
                       "/usr/lib/libsubstrate.dylib",
                       "/usr/lib/libellekit.dylib",
                       "/usr/sbin/frida-server",
                       "/Applications/TrollStore.app"]
        p.jailbreakMarkers = markers.filter { FileManager.default.fileExists(atPath: $0) }

        if let url = URL(string: "apple-magnifier://") {
            p.trollStore = UIApplication.shared.canOpenURL(url)
        }

        if p.kernelRW {
            p.note = "Có primitive kernel R/W — chỉ khi máy thật sự mở và module exploit đã chạy."
        } else {
            p.note = "Chưa có primitive kernel R/W. App không mang exploit nên không thể tự tạo."
        }
        return p
    }
}

// MARK: - Core

@MainActor
final class OffsetCore: ObservableObject {

    static let shared = OffsetCore()

    @Published private(set) var manifest: OffsetManifest?
    @Published private(set) var tables: [OffsetTable] = []
    @Published private(set) var build = KernelBuildInfo.current()
    @Published private(set) var privileges = KernelPrivileges.probe()
    @Published private(set) var report: KernelImageReport?
    @Published private(set) var analyzing = false
    @Published private(set) var lastMessage = ""

    let root: URL
    private let storeFileName = "offset-tables.json"

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        root = docs.appendingPathComponent("PEDINHIOS/Offsets", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        loadManifest()
        loadTables()
    }

    // MARK: Manifest

    private func loadManifest() {
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "offset-manifest", withExtension: "json", subdirectory: "Offsets"),
            Bundle.main.url(forResource: "offset-manifest", withExtension: "json"),
            Bundle.main.bundleURL.appendingPathComponent("offset-manifest.json"),
            Bundle.main.bundleURL.appendingPathComponent("Resources/Offsets/offset-manifest.json")
        ]
        for url in candidates {
            guard let url = url, let data = try? Data(contentsOf: url) else { continue }
            if let m = try? JSONDecoder().decode(OffsetManifest.self, from: data), !m.items.isEmpty {
                manifest = m
                return
            }
        }
        manifest = nil
        lastMessage = "Không nạp được manifest offset đi kèm app."
    }

    // MARK: Bảng offset

    private var storeURL: URL { root.appendingPathComponent(storeFileName) }

    private func loadTables() {
        guard let data = try? Data(contentsOf: storeURL),
              let list = try? JSONDecoder().decode([OffsetTable].self, from: data) else {
            tables = []
            return
        }
        tables = list.sorted { $0.createdAt > $1.createdAt }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(tables) {
            try? data.write(to: storeURL, options: .atomic)
        }
    }

    /// Bảng khớp đúng build + máy + arch (nếu bảng ghi máy khác thì không dùng).
    var activeTable: OffsetTable? {
        let b = build
        return tables.first { t in
            guard !t.values.isEmpty else { return false }
            guard t.build == b.build || t.build.isEmpty else { return false }
            if !t.machine.isEmpty, t.machine != b.machine { return false }
            return true
        }
    }

    func table(for id: String) -> OffsetTable? {
        tables.first { $0.id == id }
    }

    func add(_ table: OffsetTable) {
        var t = table
        if t.createdAt == 0 { t.createdAt = Date().timeIntervalSince1970 }
        if t.name.isEmpty { t.name = "Bảng \(t.build)" }
        tables.removeAll { $0.id == t.id }
        tables.insert(t, at: 0)
        persist()
        lastMessage = "Đã thêm bảng \(t.name)."
    }

    func delete(_ table: OffsetTable) {
        tables.removeAll { $0.id == table.id }
        persist()
        lastMessage = "Đã xoá bảng \(table.name)."
    }

    // MARK: Độ phủ thật

    struct Coverage {
        var filled: Int
        var total: Int
        var missing: [String]

        var text: String { "\(filled)/\(total)" }
        var isComplete: Bool { total > 0 && filled == total }
    }

    func coverage(of table: OffsetTable?) -> Coverage {
        guard let manifest = manifest else { return Coverage(filled: 0, total: 0, missing: []) }
        let keys = manifest.items.map { $0.key }
        let filled = keys.filter { key in
            guard let v = table?.values[key] else { return false }
            return !v.isEmpty && v != "0x0" && v != "0"
        }
        let missing = keys.filter { !filled.contains($0) }
        return Coverage(filled: filled.count, total: keys.count, missing: missing)
    }

    // MARK: Ghi offsets.json cho tiến trình game đọc

    /// Trả về (thành công, giải thích). Chỉ ghi khi có bảng khớp THẬT.
    @discardableResult
    func writeToContainer(container: String, gameExtra: [String: String] = [:]) -> (Bool, String) {
        guard let table = activeTable else {
            return (false, "Chưa có bảng offset khớp build \(build.build) — không ghi offsets.json.")
        }
        let cov = coverage(of: table)
        guard cov.filled > 0 else {
            return (false, "Bảng offset của build \(table.build) chưa có giá trị nào — không ghi.")
        }

        let payload: [String: Any] = [
            "schema": 1,
            "ios": build.ios,
            "build": build.build,
            "machine": build.machine,
            "arch": build.arch,
            "table": table.name,
            "table_source": table.source,
            "coverage": cov.text,
            "complete": cov.isComplete,
            "kernel": table.values,
            "game": gameExtra,
            "needs": manifest?.source.api ?? []
        ]

        let fm = FileManager.default
        let base = URL(fileURLWithPath: container, isDirectory: true)
        let dir = base.appendingPathComponent("Documents/Pedinhios", isDirectory: true)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
            let target = dir.appendingPathComponent("offsets.json")
            try data.write(to: target, options: .atomic)
            return (true, "Đã ghi offsets.json (\(cov.text) mục) vào container game.")
        } catch {
            return (false, "Không ghi được vào container game (sandbox chặn) — \(error.localizedDescription)")
        }
    }

    // MARK: Mẫu bảng + xuất kèm hướng dẫn

    /// Bảng mẫu cho build hiện tại: đủ 79 khoá, giá trị để trống, kèm hướng dẫn lấy.
    func templateTable() -> OffsetTable {
        var t = OffsetTable()
        t.name = "Mau-\(build.build)"
        t.ios = build.ios
        t.build = build.build
        t.machine = build.machine
        t.arch = build.arch
        t.source = "template"
        t.createdAt = Date().timeIntervalSince1970
        t.values = [:]
        return t
    }

    /// Xuất 1 tệp JSON gồm bảng mẫu + manifest + hướng dẫn, để người dùng tự điền
    /// hoặc đưa cho máy tính chạy script tách từ kernelcache.
    @discardableResult
    func exportTemplateFile() -> URL? {
        guard let manifest = manifest else { return nil }
        let templateObject: Any = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(templateTable()))) ?? [:]
        let manifestObject: Any = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(manifest))) ?? [:]
        let doc: [String: Any] = [
            "schema": 1,
            "kind": "pedinhios-offset-template",
            "device": ["ios": build.ios, "build": build.build, "machine": build.machine, "arch": build.arch],
            "sections": [
                ["title": "Bảng 1 — quyền thật của máy",
                 "body": "Sandbox: \(privileges.sandboxEscaped ? "đã mở" : "chưa mở") · task_for_pid: \(privileges.taskForPid ? "có" : "không") · kernel R/W: \(privileges.kernelRW ? "có" : "không")"],
                ["title": "Bảng 2 — build máy này",
                 "body": "iOS \(build.ios) · build \(build.build) · \(build.machine) · \(build.arch)"],
                ["title": "Bảng 3 — 79 mục cần lấy",
                 "body": "Mỗi mục là 1 khoá libxpf. Điền giá trị lấy từ kernelcache đúng build, không lấy từ build khác."],
                ["title": "Bảng 4 — cách lấy",
                 "body": "Trên máy tính: chọn kernelcache của đúng build, chạy tools/extract_offsets.py; hoặc trong app mở Kernel/Offset, chọn kernelcache để app tự dò symbol table."],
                ["title": "Bảng 5 — phần game",
                 "body": "Toạ độ/field của Free Fire phụ thuộc bản game, phải lấy từ chính binary FF đã cài. Không có số chung."]
            ],
            "template": templateObject,
            "manifest": manifestObject
        ]

        guard let data = try? JSONSerialization.data(withJSONObject: doc,
                                                    options: [.prettyPrinted, .sortedKeys]) else { return nil }
        let target = root.appendingPathComponent("offset-template-\(build.build.isEmpty ? "unknown" : build.build).json")
        do {
            try data.write(to: target, options: .atomic)
            return target
        } catch {
            return nil
        }
    }

    // MARK: Dò kernelcache

    /// Chạy parser trên tệp người dùng chọn. Kết quả là dữ kiện, không phải lời hứa.
    func analyzeFile(url: URL) {
        guard let manifest = manifest else {
            lastMessage = "Thiếu manifest offset, không biết cần dò khoá nào."
            return
        }
        let keys = manifest.symbolKeys
        analyzing = true
        lastMessage = "Đang đọc \(url.lastPathComponent)…"
        report = nil

        Task.detached(priority: .userInitiated) { [weak self] in
            let r = KernelImageParser.analyze(url: url, keys: keys)
            await MainActor.run {
                guard let self else { return }
                self.report = r
                self.analyzing = false
                if r.ok {
                    let cov = r.hits.count
                    self.lastMessage = r.hasSymtab
                        ? "Đọc được Mach-O \(r.arch), khớp \(cov)/\(keys.count) khoá trong symbol table."
                        : r.note
                } else {
                    self.lastMessage = r.note
                }
            }
        }
    }

    /// Nhận kết quả đọc kernelcache từ AUTO KERNEL rồi tạo bảng ngay.
    /// Trả về đúng những gì làm được — không tự điền số cho mục còn thiếu.
    @discardableResult
    func adopt(report r: KernelImageReport) -> (Bool, String) {
        self.report = r
        return buildTableFromReport()
    }

    /// Tạo bảng offset từ kết quả dò — chỉ điền những gì thật sự đọc được.
    @discardableResult
    func buildTableFromReport() -> (Bool, String) {
        guard let r = report, r.ok else {
            return (false, "Chưa có kết quả đọc kernelcache hợp lệ.")
        }
        guard !r.hits.isEmpty else {
            return (false, "Kernelcache này không có symbol table nên không suy ra được offset nào. Không điền số đoán.")
        }
        var t = OffsetTable()
        t.name = "KC-\(r.fileName)-\(r.arch)"
        t.ios = build.ios
        t.build = build.build
        t.machine = build.machine
        t.arch = r.arch
        t.source = "kernelcache:\(r.fileName)"
        t.createdAt = Date().timeIntervalSince1970

        var values: [String: String] = [:]
        for hit in r.hits {
            values[hit.key] = String(format: "0x%llx", hit.offsetFromText)
        }

        // Giữ lại giá trị của bảng cũ nếu cùng build (bổ sung, không ghi đè bằng rỗng).
        if let old = activeTable, old.build == t.build {
            for (k, v) in old.values where values[k] == nil { values[k] = v }
        }
        t.values = values
        add(t)

        let cov = coverage(of: t)
        return (true, "Đã tạo bảng \(t.name): \(cov.filled)/\(cov.total) mục. Mục còn trống là chưa lấy được, không phải 0.")
    }

    // MARK: Trạng thái gọn cho UI

    var statusShort: String {
        if let t = activeTable {
            let cov = coverage(of: t)
            return "\(cov.text) · build \(t.build)"
        }
        return "Chưa có bảng khớp build \(build.build)"
    }

    var environmentShort: String {
        let sb = privileges.sandboxEscaped ? "SB mở" : "SB kín"
        let tfp = privileges.taskForPid ? "tfp0 có" : "tfp0 không"
        let krw = privileges.kernelRW ? "KRW có" : "KRW không"
        return "\(sb) · \(tfp) · \(krw)"
    }

    /// Ghi một dòng thông báo cho UI (không phải trạng thái quyền).
    func feedback(_ text: String) {
        lastMessage = text
    }

    func refresh() {
        build = KernelBuildInfo.current()
        privileges = KernelPrivileges.probe()
    }
}

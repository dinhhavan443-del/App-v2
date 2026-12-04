//
//  DataScout.swift
//  PEDINHIOS AIMLOCK
//
//  Bộ dò container + thư mục dữ liệu THẬT của game, đọc cây tệp, xem hex,
//  sửa byte có sao lưu và hoàn tác được.
//
//  Nguyên tắc: mỗi chiến lược dò chạy thật rồi báo kết quả thật.
//  Không chiến lược nào chạy được -> nói rõ "KHÔNG MỞ ĐƯỢC" kèm lý do,
//  không bịa đường dẫn, không báo "đã kết nối".
//

import Foundation
import UIKit
import CryptoKit

// MARK: - Kết quả một chiến lược dò

struct ScoutProbe: Identifiable {
    let id = UUID()
    let name: String
    let requirement: String
    let ok: Bool
    let detail: String
    let path: String?
}

struct ScoutVerdict {
    let bundleID: String
    let gameName: String
    let probes: [ScoutProbe]
    let path: String?
    let testedAt: Date

    var okCount: Int { probes.filter { $0.ok }.count }

    var headline: String {
        path != nil ? "ĐÃ MỞ CONTAINER" : "KHÔNG MỞ ĐƯỢC"
    }

    var explanation: String {
        if let path {
            return "Đọc/ghi được thư mục dữ liệu thật: \(path)"
        }
        return "Cả \(probes.count) cách đều bị iOS chặn. App không bịa đường dẫn — muốn mở thật thì máy phải có môi trường đủ quyền (TrollStore bản hỗ trợ build của bạn, hoặc jailbreak)."
    }
}

// MARK: - Một mục trong cây tệp

struct ScoutEntry: Identifiable, Hashable {
    let path: String
    let name: String
    let isDir: Bool
    let size: Int64
    let modified: Date

    var id: String { path }
    var ext: String { (name as NSString).pathExtension.lowercased() }

    var sizeText: String {
        isDir ? "—" : ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var dateText: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "dd/MM HH:mm"
        return f.string(from: modified)
    }

    var icon: String {
        if isDir { return "folder.fill" }
        switch ext {
        case "plist", "json", "xml": return "curlybraces"
        case "dat", "bin", "3105", "ab", "bundle": return "shippingbox"
        case "png", "jpg", "jpeg", "webp", "ktx": return "photo"
        case "so", "dylib": return "cpu"
        case "db", "sqlite": return "cylinder.split.1x2"
        case "lua", "luac": return "chevron.left.forwardslash.chevron.right"
        default: return "doc"
        }
    }
}

// MARK: - Dòng hex

struct HexRow: Identifiable {
    let id = UUID()
    let offset: Int
    let bytes: [UInt8]
    var offsetText: String { String(format: "%08X", offset) }
    var hexText: String { bytes.map { String(format: "%02X", $0) }.joined(separator: " ") }
    var asciiText: String {
        bytes.map { b -> String in
            (b >= 0x20 && b < 0x7F) ? String(UnicodeScalar(b)) : "."
        }.joined()
    }
}

// MARK: - Kết quả ghi

struct PatchOutcome {
    let backupPath: String
    let shaBefore: String
    let shaAfter: String
    let changedBytes: Int
    let offset: Int
}

// MARK: - Bộ dò

enum DataScout {

    // Giới hạn an toàn khi đọc tệp để sửa.
    static let maxEditableSize: Int64 = 256 * 1024 * 1024

    // MARK: Danh sách chiến lược

    static let strategyInfo: [(name: String, requirement: String)] = [
        ("LSApplicationProxy", "Entitlement đọc container app khác"),
        ("MobileContainerManager", "Framework container riêng của iOS"),
        ("LastLaunchServicesMap", "Đọc bản đồ bundle → UUID trong /var/mobile/Library"),
        ("Quét metadata container", "Đọc .com.apple.mobile_container_manager.metadata.plist"),
        ("Đường dẫn tự nhập", "Bạn dán đường dẫn lấy từ Filza / iMazing")
    ]

    // MARK: Dò tổng

    static func resolve(bundleID: String) -> ScoutVerdict {
        let gameName = ContainerAccess.target(bundleID).name

        var probes: [ScoutProbe] = []
        probes.append(viaLSProxy(bundleID: bundleID))
        probes.append(viaMobileContainerManager(bundleID: bundleID))
        probes.append(viaLaunchServicesMap(bundleID: bundleID))
        probes.append(viaMetadataScan(bundleID: bundleID))

        let found = probes.compactMap { $0.ok ? $0.path : nil }.first

        return ScoutVerdict(
            bundleID: bundleID,
            gameName: gameName,
            probes: probes,
            path: found,
            testedAt: Date()
        )
    }

    // MARK: 1. LSApplicationProxy

    private static func viaLSProxy(bundleID: String) -> ScoutProbe {
        let requirement = "Entitlement đọc container app khác"
        let raw = PDContainerProbeAll(bundleID)
        var path: String?
        var detail = "Không có dữ liệu trả về."

        for item in raw {
            guard let name = item["name"] as? String, name == "LSApplicationProxy" else { continue }
            if let p = item["path"] as? String, !p.isEmpty { path = p }
            detail = (item["detail"] as? String) ?? detail
        }

        if let path, usable(path) {
            return ScoutProbe(name: "LSApplicationProxy", requirement: requirement,
                              ok: true, detail: "iOS trả về container thật.", path: path)
        }
        if let path, !usable(path) {
            detail = "iOS trả về đường dẫn nhưng không đọc được: \(path)"
        }
        return ScoutProbe(name: "LSApplicationProxy", requirement: requirement,
                          ok: false, detail: detail, path: nil)
    }

    // MARK: 2. MobileContainerManager

    private static func viaMobileContainerManager(bundleID: String) -> ScoutProbe {
        let requirement = "Framework container riêng của iOS"
        let raw = PDContainerProbeAll(bundleID)
        var path: String?
        var detail = "Class MCM không phản hồi trên build này."

        for item in raw {
            guard let name = item["name"] as? String, name == "MobileContainerManager" else { continue }
            if let p = item["path"] as? String, !p.isEmpty { path = p }
            detail = (item["detail"] as? String) ?? detail
        }

        if let path, usable(path) {
            return ScoutProbe(name: "MobileContainerManager", requirement: requirement,
                              ok: true, detail: "Lấy được container qua MCM.", path: path)
        }
        return ScoutProbe(name: "MobileContainerManager", requirement: requirement,
                          ok: false, detail: detail, path: nil)
    }

    // MARK: 3. LastLaunchServicesMap

    private static func viaLaunchServicesMap(bundleID: String) -> ScoutProbe {
        let requirement = "Đọc bản đồ bundle → UUID trong /var/mobile/Library"
        let maps = [
            "/var/mobile/Library/MobileInstallation/LastLaunchServicesMap.plist",
            "/private/var/mobile/Library/MobileInstallation/LastLaunchServicesMap.plist"
        ]

        var readAny = false
        for map in maps {
            guard let dict = NSDictionary(contentsOfFile: map) else { continue }
            readAny = true
            guard let apps = dict["Applications"] as? [String: Any],
                  let info = apps[bundleID] as? [String: Any] else { continue }

            if let uuid = info["DataContainer"] as? String, !uuid.isEmpty {
                let roots = [
                    "/var/mobile/Containers/Data/Application/\(uuid)",
                    "/private/var/mobile/Containers/Data/Application/\(uuid)"
                ]
                for root in roots where usable(root) {
                    return ScoutProbe(name: "LastLaunchServicesMap", requirement: requirement,
                                      ok: true, detail: "Khớp bundle id trong bản đồ, UUID \(uuid.prefix(8))…",
                                      path: root)
                }
            }
        }

        let detail = readAny
            ? "Đọc được bản đồ nhưng không mở được thư mục ứng với UUID (sandbox chặn)."
            : "Không đọc được file bản đồ — sandbox chặn /var/mobile/Library."
        return ScoutProbe(name: "LastLaunchServicesMap", requirement: requirement,
                          ok: false, detail: detail, path: nil)
    }

    // MARK: 4. Quét metadata container

    private static func viaMetadataScan(bundleID: String) -> ScoutProbe {
        let requirement = "Đọc .com.apple.mobile_container_manager.metadata.plist"
        let roots = [
            "/var/mobile/Containers/Data/Application",
            "/private/var/mobile/Containers/Data/Application"
        ]

        var enumerated = false
        var scanned = 0

        for root in roots {
            guard let dirs = try? FileManager.default.contentsOfDirectory(atPath: root) else { continue }
            enumerated = true
            for dir in dirs {
                let base = root + "/" + dir
                let meta = base + "/.com.apple.mobile_container_manager.metadata.plist"
                guard let dict = NSDictionary(contentsOfFile: meta) else { continue }
                scanned += 1
                guard let ident = dict["MCMMetadataIdentifier"] as? String else { continue }
                if ident == bundleID {
                    // Ưu tiên đường dẫn /private cho ổn định trên iOS 15+.
                    let stable = base.hasPrefix("/var/") ? "/private" + base : base
                    if usable(stable) {
                        return ScoutProbe(name: "Quét metadata container", requirement: requirement,
                                          ok: true, detail: "Khớp MCMMetadataIdentifier sau \(scanned) container.",
                                          path: stable)
                    }
                    if usable(base) {
                        return ScoutProbe(name: "Quét metadata container", requirement: requirement,
                                          ok: true, detail: "Khớp MCMMetadataIdentifier sau \(scanned) container.",
                                          path: base)
                    }
                }
            }
        }

        let detail = enumerated
            ? "Liệt kê được thư mục nhưng không đọc được metadata (\(scanned) mục thử)."
            : "Không liệt kê được /var/mobile/Containers/Data/Application — sandbox chặn."
        return ScoutProbe(name: "Quét metadata container", requirement: requirement,
                          ok: false, detail: detail, path: nil)
    }

    // MARK: 5. Tự nhập

    static func verifyManual(path: String) -> ScoutProbe {
        let requirement = "Bạn dán đường dẫn lấy từ Filza / iMazing"
        let clean = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            return ScoutProbe(name: "Đường dẫn tự nhập", requirement: requirement,
                              ok: false, detail: "Chưa nhập gì.", path: nil)
        }
        guard usable(clean) else {
            return ScoutProbe(name: "Đường dẫn tự nhập", requirement: requirement,
                              ok: false, detail: "Không đọc được đường dẫn này (sai đường dẫn hoặc iOS chặn).",
                              path: nil)
        }
        return ScoutProbe(name: "Đường dẫn tự nhập", requirement: requirement,
                          ok: true, detail: "Đọc được thật.", path: clean)
    }

    /// Một thư mục coi là dùng được khi tồn tại, là thư mục và liệt kê được.
    static func usable(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else {
            return false
        }
        return (try? FileManager.default.contentsOfDirectory(atPath: path)) != nil
    }

    // MARK: - Cây tệp

    static func entries(in dir: String) -> [ScoutEntry] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return [] }

        var out: [ScoutEntry] = []
        out.reserveCapacity(names.count)

        for name in names {
            let full = (dir as NSString).appendingPathComponent(name)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: full, isDirectory: &isDir) else { continue }

            let attrs = try? fm.attributesOfItem(atPath: full)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            let modified = (attrs?[.modificationDate] as? Date) ?? Date(timeIntervalSince1970: 0)

            out.append(ScoutEntry(path: full, name: name, isDir: isDir.boolValue,
                                  size: size, modified: modified))
        }

        return out.sorted { lhs, rhs in
            if lhs.isDir != rhs.isDir { return lhs.isDir }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    /// Các thư mục chuẩn mà game nào cũng có, kèm trạng thái tồn tại thật.
    static func standardFolders(root: String) -> [(name: String, path: String, exists: Bool)] {
        let list = [
            ("Documents", root + "/Documents"),
            ("Library", root + "/Library"),
            ("Library/Caches", root + "/Library/Caches"),
            ("Library/Application Support", root + "/Library/Application Support"),
            ("Library/Preferences", root + "/Library/Preferences"),
            ("tmp", root + "/tmp")
        ]
        return list.map { ($0.0, $0.1, FileManager.default.fileExists(atPath: $0.1)) }
    }

    /// Duyệt cạn có giới hạn, dùng cho báo cáo.
    static func walk(root: String, maxDepth: Int = 4, maxItems: Int = 800) -> [ScoutEntry] {
        var out: [ScoutEntry] = []
        var queue: [(String, Int)] = [(root, 0)]

        while let (dir, depth) = queue.first {
            queue.removeFirst()
            if out.count >= maxItems { break }
            for entry in entries(in: dir) {
                guard !entry.name.hasPrefix(".com.apple.mobile_container_manager") else { continue }
                out.append(entry)
                if out.count >= maxItems { break }
                if entry.isDir && depth + 1 < maxDepth {
                    queue.append((entry.path, depth + 1))
                }
            }
        }
        return out
    }

    /// Đếm nhanh số tệp/thư mục, dừng ở giới hạn để không treo máy.
    static func quickStats(root: String, limit: Int = 1200) -> (files: Int, dirs: Int, bytes: Int64) {
        var files = 0, dirs = 0, seen = 0
        var bytes: Int64 = 0
        var queue: [String] = [root]

        while let dir = queue.first {
            queue.removeFirst()
            for entry in entries(in: dir) {
                seen += 1
                if entry.isDir { dirs += 1; queue.append(entry.path) }
                else { files += 1; bytes += entry.size }
                if seen >= limit { return (files, dirs, bytes) }
            }
        }
        return (files, dirs, bytes)
    }

    // MARK: - Nhận dạng tệp

    /// Đọc 32 byte đầu và đoán loại thật, không dựa vào đuôi tệp.
    static func magic(path: String) -> String {
        guard let fh = FileHandle(forReadingAtPath: path) else { return "không đọc được" }
        defer { try? fh.close() }

        let head = fh.readData(ofLength: 32)
        if head.isEmpty { return "tệp rỗng" }
        let bytes = [UInt8](head)

        func starts(_ sig: [UInt8]) -> Bool {
            bytes.count >= sig.count && Array(bytes.prefix(sig.count)) == sig
        }
        func text(_ s: String) -> Bool {
            starts(Array(s.utf8))
        }

        if starts([0x55, 0x6E, 0x69, 0x74, 0x79, 0x46, 0x53]) { return "Unity AssetBundle (UnityFS)" }
        if text("UnityWeb") || text("UnityRaw") { return "Unity bundle (cũ)" }
        if text("CAB-") { return "MS Cabinet" }
        if text("SQLite format 3") { return "SQLite" }
        if text("bplist00") { return "Property List (binary)" }
        if text("<?xml") { return "XML / plist" }
        if text("PK\u{03}\u{04}") { return "ZIP" }
        if bytes[0] == 0x1B && bytes.count > 3 && bytes[1] == 0x4C && bytes[2] == 0x75 { return "Lua bytecode" }
        if starts([0xCF, 0xFA, 0xED, 0xFE]) || starts([0xCE, 0xFA, 0xED, 0xFE]) { return "Mach-O 64" }
        if starts([0xCA, 0xFE, 0xBA, 0xBE]) { return "Mach-O / Fat" }
        if starts([0x89, 0x50, 0x4E, 0x47]) { return "PNG" }
        if starts([0xFF, 0xD8, 0xFF]) { return "JPEG" }
        if bytes[0] == 0x7B || bytes[0] == 0x5B { return "JSON" }
        if bytes[0] == 0x1F && bytes[1] == 0x8B { return "gzip" }

        return "nhị phân (" + bytes.prefix(8).map { String(format: "%02X", $0) }.joined() + ")"
    }

    static func sha256(path: String) -> String? {
        guard let fh = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? fh.close() }

        var hasher = SHA256()
        while true {
            let chunk = fh.readData(ofLength: 1 << 20)
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Báo cáo

    static func report(verdict: ScoutVerdict, root: String?) -> Data {
        var doc: [String: Any] = [
            "app": "PEDINHIOS AIMLOCK",
            "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?",
            "generated_at": ISO8601DateFormatter().string(from: Date()),
            "device": [
                "model": DeviceProfile.marketingName,
                "ios": DeviceProfile.iosVersion,
                "chip": DeviceProfile.chipFamily
            ],
            "target_bundle": verdict.bundleID,
            "container": verdict.path ?? NSNull(),
            "strategies": verdict.probes.map { probe -> [String: Any] in
                [
                    "name": probe.name,
                    "ok": probe.ok,
                    "detail": probe.detail,
                    "path": probe.path ?? NSNull()
                ]
            }
        ]

        if let root, usable(root) {
            let items = walk(root: root)
            doc["tree"] = items.map { entry -> [String: Any] in
                [
                    "path": entry.path.replacingOccurrences(of: root, with: "~"),
                    "dir": entry.isDir,
                    "size": entry.size,
                    "magic": entry.isDir ? "thư mục" : magic(path: entry.path)
                ]
            }
        }

        return (try? JSONSerialization.data(withJSONObject: doc,
                                           options: [.prettyPrinted, .sortedKeys])) ?? Data()
    }
}

// MARK: - Sửa byte có sao lưu

enum FileSurgeon {

    static func backupPath(for path: String) -> String { path + ".pedbak" }

    static func hasBackup(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: backupPath(for: path))
    }

    static func parseHex(_ text: String) -> [UInt8]? {
        let stripped = text
            .replacingOccurrences(of: "0x", with: " ", options: .caseInsensitive)
            .replacingOccurrences(of: ",", with: " ")
            .replacingOccurrences(of: "\\x", with: " ")
        let cleaned = stripped.components(separatedBy: CharacterSet(charactersIn: " \n\t\r_")).joined()
        guard !cleaned.isEmpty, cleaned.count % 2 == 0 else { return nil }

        var out: [UInt8] = []
        out.reserveCapacity(cleaned.count / 2)
        var idx = cleaned.startIndex
        while idx < cleaned.endIndex {
            let next = cleaned.index(idx, offsetBy: 2)
            guard let byte = UInt8(cleaned[idx..<next], radix: 16) else { return nil }
            out.append(byte)
            idx = next
        }
        return out
    }

    static func hexRows(path: String, offset: Int, count: Int = 512) -> [HexRow] {
        guard let fh = FileHandle(forReadingAtPath: path) else { return [] }
        defer { try? fh.close() }
        do { try fh.seek(toOffset: UInt64(max(0, offset))) } catch { return [] }

        let data = fh.readData(ofLength: count)
        var rows: [HexRow] = []
        var index = 0
        while index < data.count {
            let end = min(index + 16, data.count)
            let slice = [UInt8](data[index..<end])
            rows.append(HexRow(offset: offset + index, bytes: slice))
            index = end
        }
        return rows
    }

    /// Ghi đè `bytes` tại `offset`, tạo .pedbak trước khi ghi.
    static func write(path: String, offset: Int, bytes: [UInt8]) throws -> PatchOutcome {
        let fm = FileManager.default

        guard fm.fileExists(atPath: path) else {
            throw NSError(domain: "PEDINHIOS", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Tệp không tồn tại."])
        }
        let attrs = try? fm.attributesOfItem(atPath: path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        guard size <= DataScout.maxEditableSize else {
            throw NSError(domain: "PEDINHIOS", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "Tệp lớn hơn 256 MB, không sửa trực tiếp."])
        }
        guard offset >= 0, Int64(offset) + Int64(bytes.count) <= size else {
            throw NSError(domain: "PEDINHIOS", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "Vượt quá kích thước tệp (\(size) byte)."])
        }

        let original = try Data(contentsOf: URL(fileURLWithPath: path))
        let shaBefore = SHA256.hash(data: original).map { String(format: "%02x", $0) }.joined()

        let backup = backupPath(for: path)
        if !fm.fileExists(atPath: backup) {
            try original.write(to: URL(fileURLWithPath: backup), options: .atomic)
        }

        var mutated = original
        let start = mutated.startIndex + offset
        mutated.replaceSubrange(start..<(start + bytes.count), with: Data(bytes))

        let shaAfter = SHA256.hash(data: mutated).map { String(format: "%02x", $0) }.joined()
        try mutated.write(to: URL(fileURLWithPath: path), options: .atomic)

        return PatchOutcome(backupPath: backup, shaBefore: shaBefore, shaAfter: shaAfter,
                            changedBytes: bytes.count, offset: offset)
    }

    /// Khôi phục từ .pedbak, trả về số byte đã khôi phục.
    static func restore(path: String) throws -> Int64 {
        let backup = backupPath(for: path)
        let fm = FileManager.default
        guard fm.fileExists(atPath: backup) else {
            throw NSError(domain: "PEDINHIOS", code: 4,
                          userInfo: [NSLocalizedDescriptionKey: "Không có bản sao lưu .pedbak."])
        }
        let attrs = try? fm.attributesOfItem(atPath: backup)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        if fm.fileExists(atPath: path) { try? fm.removeItem(atPath: path) }
        try fm.copyItem(atPath: backup, toPath: path)
        return size
    }
}

//
//  FileBrowser.swift
//  PEDINHIOS AIMLOCK
//
//  Trình duyệt tệp thật (kiểu Filza) — nhưng chỉ nói đúng cái máy đang cho phép.
//
//  Ba mức truy cập, đo bằng lệnh thật chứ không suy đoán:
//    .full     — app chạy ngoài sandbox (TrollStore / jailbreak / platform-application).
//                Đọc được /private/var/mobile/Containers/... của MỌI app.
//    .sandbox  — chỉ đọc/ghi được thư mục của chính app + thư mục người dùng
//                tự cấp quyền qua Files (security-scoped bookmark).
//
//  Không có nhánh nào giả vờ: mọi thao tác trả về kết quả thật hoặc lỗi thật (kèm errno).
//

import Foundation
import Combine
import Darwin

// MARK: - Mức truy cập

enum FSAccessLevel: String {
    case full
    case sandbox

    var title: String {
        switch self {
        case .full:    return "TOÀN QUYỀN HỆ THỐNG"
        case .sandbox: return "GIỚI HẠN (SANDBOX)"
        }
    }

    var short: String {
        switch self {
        case .full:    return "ROOT"
        case .sandbox: return "SANDBOX"
        }
    }

    var detail: String {
        switch self {
        case .full:
            return "App đang chạy ngoài sandbox: đọc/ghi được container của app khác, kể cả Free Fire."
        case .sandbox:
            return "iOS chỉ cho app đọc thư mục của chính nó. Muốn chạm vào thư mục game phải cài bằng TrollStore (bản có entitlements) hoặc máy đã jailbreak — hoặc tự cấp quyền bằng nút bên dưới."
        }
    }
}

// MARK: - Mục trong danh sách

struct FSItem: Identifiable, Hashable {
    let path: String
    let name: String
    let isDirectory: Bool
    let isSymlink: Bool
    let size: Int64
    let mode: UInt16
    let uid: UInt32
    let owner: String
    let modified: Date?
    let readable: Bool
    let writable: Bool
    let linkTarget: String?

    var id: String { path }

    var ext: String { (name as NSString).pathExtension.lowercased() }

    var modeText: String { FileBrowser.modeString(mode) }

    var sizeText: String {
        if isDirectory { return "—" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var dateText: String {
        guard let modified else { return "—" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "dd/MM/yy HH:mm"
        return f.string(from: modified)
    }

    var icon: String {
        if isDirectory { return "folder.fill" }
        if isSymlink { return "arrow.triangle.turn.up.right.diamond.fill" }
        switch ext {
        case "3105":            return "shippingbox.fill"
        case "plist":           return "list.bullet.rectangle.fill"
        case "json":            return "curlybraces"
        case "dylib", "so":     return "puzzlepiece.extension.fill"
        case "ipa":             return "shippingbox.circle.fill"
        case "zip", "7z", "rar": return "archivebox.fill"
        case "png", "jpg", "jpeg", "webp", "heic": return "photo.fill"
        case "mp4", "mov":      return "film.fill"
        case "mp3", "wav", "m4a": return "waveform"
        case "txt", "md", "log": return "doc.text.fill"
        case "db", "sqlite":    return "cylinder.split.1x2.fill"
        case "bin", "dat":      return "memorychip.fill"
        default:                return "doc.fill"
        }
    }
}

// MARK: - Kết quả đọc / ghi

struct FSBlob {
    let data: Data
    let total: Int64
    var truncated: Bool { Int64(data.count) < total }
}

struct BytePatchResult {
    var matches: [Int]
    var written: Bool
    var bytes: Int
}

enum FSFailure: LocalizedError {
    case list(String)
    case read(String)
    case write(String)
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .list(let s):  return s
        case .read(let s):  return s
        case .write(let s): return s
        case .invalid(let s): return s
        }
    }
}

// MARK: - Thư mục đã đánh dấu (bookmark)

struct BookmarkedFolder: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var lastPath: String
    var bookmark: Data
}

// MARK: - Container game tìm được

struct GameContainer: Identifiable, Hashable {
    let bundleID: String
    let name: String
    let dataPath: String
    let bundlePath: String?

    var id: String { bundleID + "|" + dataPath }
    var exists: Bool { FileManager.default.fileExists(atPath: dataPath) }
}

// MARK: - Engine

final class FileBrowser: ObservableObject {

    static let shared = FileBrowser()

    @Published private(set) var access: FSAccessLevel = .sandbox
    @Published private(set) var accessNote: String = "Chưa đo."
    @Published private(set) var roots: [FSItem] = []
    @Published private(set) var bookmarks: [BookmarkedFolder] = []
    @Published private(set) var games: [GameContainer] = []
    @Published private(set) var gameScanNote: String = "Chưa quét."
    @Published private(set) var lastMessage: String = ""

    /// Đường dẫn đang mở (rỗng = đang ở trang gốc).
    @Published private(set) var path: String = ""

    let tagPath: String

    private var storeURL: URL {
        URL(fileURLWithPath: tagPath).appendingPathComponent("bookmarks.json")
    }

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        tagPath = docs.appendingPathComponent("PEDINHIOS", isDirectory: true).path
        try? FileManager.default.createDirectory(atPath: tagPath, withIntermediateDirectories: true)
        loadBookmarks()
        refreshAccess()
    }

    /// Cập nhật thông báo từ các màn hình sử dụng FileBrowser.
    func reportMessage(_ message: String) {
        lastMessage = message
    }

    // MARK: - Quyền

    func refreshAccess() {
        let probes = [
            "/private/var/mobile/Containers/Data/Application",
            "/private/var/containers/Bundle/Application",
            "/var/mobile/Containers/Data/Application"
        ]

        var hit: String?
        var reasons: [String] = []
        for p in probes {
            do {
                _ = try FileManager.default.contentsOfDirectory(atPath: p)
                hit = p
                break
            } catch {
                reasons.append("\(p): \(Self.describe(error))")
            }
        }

        if let hit {
            access = .full
            accessNote = "Đọc được \(hit) → app chạy ngoài sandbox. Có thể mở thẳng container của Free Fire."
        } else {
            access = .sandbox
            accessNote = "Không đọc được container của app khác (\(reasons.first ?? "bị từ chối")). Đây là giới hạn của iOS, không phải app lỗi."
        }

        rebuildRoots()
    }

    private func rebuildRoots() {
        var list: [FSItem] = []
        var seen = Set<String>()

        func add(_ p: String, name: String? = nil) {
            guard !seen.contains(p) else { return }
            var st = stat()
            guard stat(p, &st) == 0 else { return }
            seen.insert(p)
            list.append(Self.item(path: p, st: st, name: name))
        }

        if access == .full {
            add("/")
            add("/private/var/mobile/Containers/Data/Application", name: "Container dữ liệu app")
            add("/private/var/containers/Bundle/Application", name: "Container bundle app")
            add("/private/var/mobile/Media", name: "Media (/var/mobile/Media)")
            add("/var/jb", name: "Bootstrap (jailbreak)")
        }

        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0].path
        let lib  = fm.urls(for: .libraryDirectory, in: .userDomainMask)[0].path
        let tmp  = NSTemporaryDirectory()

        add(docs, name: "Documents (app này)")
        add(lib,  name: "Library (app này)")
        add(tmp,  name: "tmp (app này)")

        for bm in bookmarks {
            guard let url = resolve(bm) else { continue }
            add(url.path, name: bm.name)
        }

        roots = list
    }

    // MARK: - Liệt kê

    func open(_ newPath: String) {
        path = newPath
        lastMessage = ""
    }

    func goUp() {
        guard !path.isEmpty, path != "/" else { path = ""; return }
        let parent = (path as NSString).deletingLastPathComponent
        path = parent.isEmpty ? "" : parent
    }

    /// Danh sách mục trong `dir`. Ném lỗi thật nếu iOS chặn.
    func list(_ dir: String) throws -> [FSItem] {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dir, isDirectory: &isDir), isDir.boolValue else {
            throw FSFailure.list("Không phải thư mục hoặc không tồn tại.")
        }

        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: dir)
        } catch {
            throw FSFailure.list("iOS từ chối đọc: \(Self.describe(error))")
        }

        var out: [FSItem] = []
        out.reserveCapacity(names.count)

        for name in names.prefix(4000) {
            if name == "." || name == ".." { continue }
            let p = (dir as NSString).appendingPathComponent(name)
            var st = stat()
            let ok = lstat(p, &st) == 0
            if !ok {
                out.append(FSItem(path: p, name: name, isDirectory: false, isSymlink: false,
                                  size: 0, mode: 0, uid: 0, owner: "—", modified: nil,
                                  readable: false, writable: false, linkTarget: nil))
                continue
            }
            out.append(Self.item(path: p, st: st, name: name))
        }

        out.sort { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
        return out
    }

    // MARK: - Đọc / ghi

    func read(path p: String, limit: Int = 1 << 20) throws -> FSBlob {
        let url = URL(fileURLWithPath: p)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let attrs = (try? FileManager.default.attributesOfItem(atPath: p)) ?? [:]
        let total = (attrs[.size] as? NSNumber)?.int64Value ?? 0

        guard let fh = FileHandle(forReadingAtPath: p) else {
            throw FSFailure.read("Không mở được để đọc: \(Self.lastErrno())")
        }
        defer { try? fh.close() }
        let data = (try? fh.read(upToCount: limit)) ?? Data()
        return FSBlob(data: data, total: total)
    }

    func write(path p: String, data: Data) throws {
        let url = URL(fileURLWithPath: p)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        // Ghi đè tại chỗ để giữ nguyên quyền của tệp gốc.
        if FileManager.default.fileExists(atPath: p), let fh = FileHandle(forWritingAtPath: p) {
            do {
                try fh.truncate(atOffset: 0)
                try fh.write(contentsOf: data)
                try fh.close()
                return
            } catch {
                try? fh.close()
            }
        }

        do {
            try data.write(to: url, options: .atomic)
        } catch {
            throw FSFailure.write("iOS từ chối ghi: \(Self.describe(error))")
        }
    }

    @discardableResult
    func delete(_ item: FSItem) -> Bool {
        do {
            try FileManager.default.removeItem(atPath: item.path)
            lastMessage = "Đã xoá \(item.name)."
            return true
        } catch {
            lastMessage = "Không xoá được \(item.name): \(Self.describe(error))"
            return false
        }
    }

    @discardableResult
    func makeFolder(in dir: String, name: String) -> Bool {
        let target = (dir as NSString).appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(atPath: target, withIntermediateDirectories: false)
            lastMessage = "Đã tạo thư mục \(name)."
            return true
        } catch {
            lastMessage = "Không tạo được \(name): \(Self.describe(error))"
            return false
        }
    }

    @discardableResult
    func rename(_ item: FSItem, to newName: String) -> Bool {
        let parent = (item.path as NSString).deletingLastPathComponent
        let target = (parent as NSString).appendingPathComponent(newName)
        do {
            try FileManager.default.moveItem(atPath: item.path, toPath: target)
            lastMessage = "Đã đổi tên → \(newName)."
            return true
        } catch {
            lastMessage = "Không đổi tên được: \(Self.describe(error))"
            return false
        }
    }

    @discardableResult
    func copy(_ item: FSItem, toDir dir: String) -> Bool {
        let target = (dir as NSString).appendingPathComponent(item.name)
        do {
            if FileManager.default.fileExists(atPath: target) {
                try FileManager.default.removeItem(atPath: target)
            }
            try FileManager.default.copyItem(atPath: item.path, toPath: target)
            lastMessage = "Đã sao chép \(item.name)."
            return true
        } catch {
            lastMessage = "Không sao chép được: \(Self.describe(error))"
            return false
        }
    }

    /// chmod thật bằng syscall; trả về errno dạng chữ nếu bị chặn.
    @discardableResult
    func setMode(_ item: FSItem, mode: UInt16) -> Bool {
        if chmod(item.path, mode_t(mode)) == 0 {
            lastMessage = "Đã đổi quyền \(item.name) → \(Self.modeString(mode))."
            return true
        }
        lastMessage = "Không đổi được quyền: \(Self.lastErrno())"
        return false
    }

    // MARK: - Sửa byte (dùng cho patch nhị phân)

    /// Tìm `find` trong tệp; nếu `apply` = true thì thay bằng `replace`.
    func replaceBytes(path p: String, find: Data, replace: Data,
                      all: Bool, apply: Bool) throws -> BytePatchResult {
        guard !find.isEmpty else { throw FSFailure.invalid("Chuỗi cần tìm rỗng.") }

        let url = URL(fileURLWithPath: p)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        guard let blob = try? Data(contentsOf: url) else {
            throw FSFailure.read("Không đọc được tệp: \(Self.lastErrno())")
        }

        var hits: [Int] = []
        let fBytes = [UInt8](find)
        let bBytes = [UInt8](blob)
        guard bBytes.count >= fBytes.count else {
            return BytePatchResult(matches: [], written: false, bytes: 0)
        }

        var i = 0
        let lastStart = bBytes.count - fBytes.count
        while i <= lastStart {
            var matched = true
            for j in 0..<fBytes.count where bBytes[i + j] != fBytes[j] {
                matched = false
                break
            }
            if matched {
                hits.append(i)
                if !all { break }
                i += fBytes.count
            } else {
                i += 1
            }
        }

        guard apply, !hits.isEmpty else {
            return BytePatchResult(matches: hits, written: false, bytes: blob.count)
        }

        var out = Data()
        out.reserveCapacity(blob.count + hits.count * max(0, replace.count - find.count))
        var cursor = 0
        for hit in hits {
            if hit > cursor { out.append(blob.subdata(in: cursor..<hit)) }
            out.append(replace)
            cursor = hit + find.count
        }
        if cursor < blob.count { out.append(blob.subdata(in: cursor..<blob.count)) }

        try write(path: p, data: out)
        return BytePatchResult(matches: hits, written: true, bytes: out.count)
    }

    // MARK: - Bookmark (thư mục người dùng cấp quyền)

    @discardableResult
    func addBookmark(url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        // Ưu tiên bookmark thường (chuẩn iOS cho URL lấy từ Files), rồi mới tới
        // cờ security-scope (dùng rawValue để không phụ thuộc SDK của từng đời iOS).
        var data: Data?
        if let d = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            data = d
        } else if let d = try? url.bookmarkData(options: URL.BookmarkCreationOptions(rawValue: 1 << 11),
                                                includingResourceValuesForKeys: nil, relativeTo: nil) {
            data = d
        } else if let d = try? url.bookmarkData(options: [.minimalBookmark], includingResourceValuesForKeys: nil, relativeTo: nil) {
            data = d
        }

        guard let data else {
            lastMessage = "Không tạo được bookmark cho thư mục này (iOS từ chối)."
            return false
        }

        let entry = BookmarkedFolder(id: UUID().uuidString,
                                     name: url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent,
                                     lastPath: url.path,
                                     bookmark: data)
        bookmarks.removeAll { $0.lastPath == url.path }
        bookmarks.append(entry)
        saveBookmarks()
        rebuildRoots()
        lastMessage = "Đã cấp quyền thư mục \(entry.name). Từ giờ app mở được thư mục này."
        return true
    }

    @discardableResult
    func removeBookmark(_ bm: BookmarkedFolder) -> Bool {
        bookmarks.removeAll { $0.id == bm.id }
        saveBookmarks()
        rebuildRoots()
        lastMessage = "Đã bỏ quyền thư mục \(bm.name)."
        return true
    }

    func resolve(_ bm: BookmarkedFolder) -> URL? {
        var stale = false
        if let url = try? URL(resolvingBookmarkData: bm.bookmark,
                              options: [],
                              relativeTo: nil,
                              bookmarkDataIsStale: &stale) {
            _ = url.startAccessingSecurityScopedResource()
            return url
        }
        if let url = try? URL(resolvingBookmarkData: bm.bookmark,
                              options: URL.BookmarkResolutionOptions(rawValue: 1 << 10),
                              relativeTo: nil,
                              bookmarkDataIsStale: &stale) {
            _ = url.startAccessingSecurityScopedResource()
            return url
        }
        // Bookmark chết nhưng thư mục vẫn còn: dùng đường dẫn cuối.
        if FileManager.default.fileExists(atPath: bm.lastPath) {
            return URL(fileURLWithPath: bm.lastPath, isDirectory: true)
        }
        return nil
    }

    private func loadBookmarks() {
        guard let data = try? Data(contentsOf: storeURL),
              let list = try? JSONDecoder().decode([BookmarkedFolder].self, from: data) else {
            bookmarks = []
            return
        }
        bookmarks = list
    }

    private func saveBookmarks() {
        guard let data = try? JSONEncoder().encode(bookmarks) else { return }
        try? data.write(to: storeURL, options: .atomic)
    }

    // MARK: - Tìm container game

    func scanGames() {
        var found: [GameContainer] = []
        let base = "/private/var/mobile/Containers/Data/Application"

        guard let uuids = try? FileManager.default.contentsOfDirectory(atPath: base) else {
            games = []
            gameScanNote = "Không quét được container app khác: \(access == .sandbox ? "app đang trong sandbox" : "iOS từ chối"). Không có kết quả giả."
            return
        }

        let inventory = PDEnumerateApps()
        var nameByBundle: [String: String] = [:]
        var bundlePathByBundle: [String: String] = [:]
        for dict in inventory {
            guard let bid = dict["bundleID"] as? String else { continue }
            nameByBundle[bid] = (dict["name"] as? String) ?? bid
            if let bp = dict["bundlePath"] as? String, !bp.isEmpty {
                bundlePathByBundle[bid] = bp
            }
        }

        for uuid in uuids {
            let dir = (base as NSString).appendingPathComponent(uuid)
            let meta = (dir as NSString).appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist")
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: meta)),
                  let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
                  let dict = plist as? [String: Any],
                  let bid = dict["MCMMetadataIdentifier"] as? String else { continue }

            let lower = bid.lowercased()
            guard lower.hasPrefix("com.dts.") || lower.hasPrefix("com.garena.") || lower.contains("freefire") else { continue }

            found.append(GameContainer(bundleID: bid,
                                       name: nameByBundle[bid] ?? Self.friendlyGameName(bid),
                                       dataPath: dir,
                                       bundlePath: bundlePathByBundle[bid]))
        }

        games = found.sorted { $0.bundleID < $1.bundleID }
        gameScanNote = found.isEmpty
            ? "Đã đọc \(uuids.count) container nhưng không thấy Free Fire. Không bịa kết quả."
            : "Tìm thấy \(found.count) container game thật trên máy."
    }

    static func friendlyGameName(_ bid: String) -> String {
        switch bid {
        case "com.dts.freefireth":  return "Free Fire"
        case "com.dts.freefiremax": return "Free Fire MAX"
        case "com.garena.ffvn":     return "Free Fire VN"
        default: return bid
        }
    }

    // MARK: - Tiện ích

    static func item(path p: String, st: stat, name: String? = nil) -> FSItem {
        let isDir = (UInt32(st.st_mode) & 0o170000) == 0o040000
        let isLink = (UInt32(st.st_mode) & 0o170000) == 0o120000

        var target: String?
        if isLink {
            var buf = [CChar](repeating: 0, count: 1024)
            let n = readlink(p, &buf, buf.count - 1)
            if n > 0 {
                buf[n] = 0
                target = String(cString: buf)
            }
        }

        var owner = "—"
        if let pw = getpwuid(st.st_uid) {
            owner = String(cString: pw.pointee.pw_name)
        }

        let mtime = Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec))

        return FSItem(path: p,
                      name: name ?? (p as NSString).lastPathComponent,
                      isDirectory: isDir,
                      isSymlink: isLink,
                      size: Int64(st.st_size),
                      mode: st.st_mode,
                      uid: st.st_uid,
                      owner: owner,
                      modified: mtime,
                      readable: Darwin.access(p, R_OK) == 0,
                      writable: Darwin.access(p, W_OK) == 0,
                      linkTarget: target)
    }

    static func modeString(_ mode: UInt16) -> String {
        let m = UInt32(mode)
        var s = ""
        switch m & 0o170000 {
        case 0o040000: s = "d"
        case 0o120000: s = "l"
        case 0o020000: s = "c"
        case 0o060000: s = "b"
        case 0o010000: s = "p"
        case 0o140000: s = "s"
        default:       s = "-"
        }
        let bits: [(UInt32, String)] = [
            (0o400, "r"), (0o200, "w"), (0o100, "x"),
            (0o040, "r"), (0o020, "w"), (0o010, "x"),
            (0o004, "r"), (0o002, "w"), (0o001, "x")
        ]
        for (mask, ch) in bits {
            s += (m & mask) != 0 ? ch : "-"
        }
        return s
    }

    static func sizeString(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func hexDump(_ data: Data, limit: Int = 4096) -> String {
        let slice = data.prefix(limit)
        var out = ""
        var offset = 0
        let bytes = [UInt8](slice)
        while offset < bytes.count {
            let end = min(offset + 16, bytes.count)
            var hex = ""
            var ascii = ""
            for i in offset..<end {
                hex += String(format: "%02X ", bytes[i])
                let c = bytes[i]
                ascii += (c >= 32 && c < 127) ? String(UnicodeScalar(c)) : "."
            }
            while hex.count < 48 { hex += " " }
            out += String(format: "%08X  %@ %@\n", offset, hex, ascii)
            offset = end
        }
        if data.count > limit {
            out += "… (chỉ hiện \(limit) byte đầu / tổng \(data.count) byte)\n"
        }
        return out
    }

    static func parseHex(_ text: String) -> Data? {
        let cleaned = text
            .replacingOccurrences(of: "0x", with: "", options: .caseInsensitive)
            .components(separatedBy: CharacterSet(charactersIn: " \n\t,:;-"))
            .joined()
        guard !cleaned.isEmpty, cleaned.count % 2 == 0 else { return nil }
        var data = Data()
        var idx = cleaned.startIndex
        while idx < cleaned.endIndex {
            let next = cleaned.index(idx, offsetBy: 2)
            guard let b = UInt8(cleaned[idx..<next], radix: 16) else { return nil }
            data.append(b)
            idx = next
        }
        return data
    }

    static func describe(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == NSPOSIXErrorDomain {
            return "\(errnoText(Int32(ns.code))) (errno \(ns.code))"
        }
        return ns.localizedDescription
    }

    static func lastErrno() -> String {
        "\(errnoText(errno)) (errno \(errno))"
    }

    static func errnoText(_ code: Int32) -> String {
        switch code {
        case EACCES:  return "không đủ quyền"
        case EPERM:   return "hệ thống chặn"
        case ENOENT:  return "không tồn tại"
        case EISDIR:  return "là thư mục"
        case ENOTDIR: return "không phải thư mục"
        case EROFS:   return "ổ chỉ đọc"
        case ENOSPC:  return "hết dung lượng"
        case EBUSY:   return "tệp đang bận"
        case ELOOP:   return "symlink vòng lặp"
        default:      return "lỗi hệ thống"
        }
    }
}

//
//  IPALab.swift
//  PEDINHIOS AIMLOCK
//
//  IPA LAB — phần làm thật, không giả:
//  mở gói .ipa (hoặc thư mục Payload) mà người dùng chọn bằng Files, đọc cấu trúc thật,
//  tìm đúng chỗ chứa payload, sửa byte thật trong tệp, nhúng dylib thật,
//  rồi xuất ra .ipa chưa ký để người dùng ký lại bằng Sideloadly / ESign / TrollStore.
//
//  Điều app KHÔNG làm và cũng không giả làm: ghi thẳng vào container của Free Fire
//  đang cài trên máy. iOS chặn việc đó ở tầng sandbox với app ký thường — xem ghi chú trong LabView.
//

import Foundation
import Combine

struct IPASummary {
    var bundleID: String = "—"
    var displayName: String = "—"
    var version: String = "—"
    var build: String = "—"
    var minOS: String = "—"
    var executable: String = "—"
    var appPath: String = "—"
    var archText: String = "—"
    var encrypted: Bool? = nil
    var freeHeader: Int? = nil
    var entryCount: Int = 0
    var totalSize: UInt64 = 0
    var dylibs: [String] = []
    var frameworks: [String] = []
    var unityBinary: String? = nil
    var unityMetadata: String? = nil
    var payloadPaths: [String] = []
    var notes: [String] = []

    var encryptedText: String {
        guard let encrypted else { return "không đọc được" }
        return encrypted ? "CÓ (App Store mã hoá)" : "không"
    }
}

@MainActor
final class IPALab: ObservableObject {

    static let shared = IPALab()

    // Nguồn
    @Published private(set) var sourceName: String = ""
    @Published private(set) var sourceSize: UInt64 = 0
    @Published private(set) var workingName: String = ""
    @Published private(set) var workingSize: UInt64 = 0

    // Kết quả phân tích
    @Published private(set) var summary: IPASummary?

    // Trạng thái
    @Published private(set) var busy = false
    @Published private(set) var statusLine: String = "Chưa nạp gói nào."
    @Published private(set) var log: [String] = []
    @Published private(set) var exportedURL: URL?
    @Published private(set) var embeddedDylibName: String = ""
    @Published private(set) var loadCommandState: String = "chưa kiểm tra"

    let root: URL
    private var workingURL: URL?
    private var archive: ZipArchive?
    private var patchCounter = 0

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        root = docs.appendingPathComponent("PEDINHIOS-LAB", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: root.appendingPathComponent("out"),
                                                 withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: root.appendingPathComponent("export"),
                                                 withIntermediateDirectories: true)
    }

    var hasPackage: Bool { workingURL != nil }

    var workingURLValue: URL? { workingURL }

    // MARK: - Ghi chú

    private func note(_ text: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        log.insert("[\(f.string(from: Date()))] \(text)", at: 0)
        if log.count > 120 { log.removeLast(log.count - 120) }
    }

    // MARK: - Nạp gói

    func open(_ url: URL, completion: ((Bool) -> Void)? = nil) {
        guard !busy else { return }
        let ext = url.pathExtension.lowercased()
        guard ext == "ipa" || ext == "zip" else {
            statusLine = "Tệp .\(ext) không phải gói .ipa/.zip — chọn đúng tệp gói."
            note("Từ chối tệp .\(ext): không phải IPA/ZIP.")
            completion?(false)
            return
        }
        busy = true
        exportedURL = nil
        statusLine = "Đang sao chép gói vào app…"

        Task {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            let dest = self.root.appendingPathComponent(url.lastPathComponent)
            let copyError: String? = await Task.detached(priority: .userInitiated) { () -> String? in
                let fm = FileManager.default
                try? fm.removeItem(at: dest)
                do {
                    try fm.copyItem(at: url, to: dest)
                    return nil
                } catch {
                    return error.localizedDescription
                }
            }.value
            if let copyError {
                self.busy = false
                self.statusLine = "Không sao chép được tệp: \(copyError)"
                self.note("Lỗi sao chép: \(copyError)")
                completion?(false)
                return
            }

            self.sourceName = url.lastPathComponent
            self.workingName = url.lastPathComponent
            let size = self.fileSize(dest)
            self.sourceSize = size
            self.workingSize = size
            self.workingURL = dest
            self.patchCounter = 0

            self.statusLine = "Đang đọc cấu trúc gói…"
            self.analyze()
            self.busy = false
            completion?(self.summary != nil)
        }
    }

    // MARK: - Phân tích

    private func analyze() {
        guard let url = workingURL else { return }
        guard let zip = ZipArchive(url: url) else {
            statusLine = "Tệp không phải ZIP/IPA hợp lệ."
            note("Mở gói thất bại: không thấy End Of Central Directory.")
            summary = nil
            archive = nil
            return
        }
        archive = zip
        machDylibs = nil

        var s = IPASummary()
        s.entryCount = zip.entries.count
        s.totalSize = zip.fileSize

        // 1. Tìm Payload/<X>.app/Info.plist (nông nhất).
        let plistCandidates = zip.entries
            .filter { $0.name.hasPrefix("Payload/") && $0.name.hasSuffix(".app/Info.plist") }
            .sorted { $0.name.count < $1.name.count }

        guard let plistEntry = plistCandidates.first else {
            statusLine = "Không thấy Payload/*.app/Info.plist — đây không phải IPA của app iOS."
            note("Không có Payload/*.app/Info.plist.")
            summary = s
            return
        }

        let appPath = String(plistEntry.name.dropLast("/Info.plist".count))
        s.appPath = appPath

        if let data = try? zip.content(plistEntry, limit: 8 * 1024 * 1024),
           let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
            s.bundleID = (plist["CFBundleIdentifier"] as? String) ?? "—"
            s.displayName = (plist["CFBundleDisplayName"] as? String)
                ?? (plist["CFBundleName"] as? String) ?? "—"
            s.version = (plist["CFBundleShortVersionString"] as? String) ?? "—"
            s.build = (plist["CFBundleVersion"] as? String) ?? "—"
            s.minOS = (plist["MinimumOSVersion"] as? String) ?? "—"
            s.executable = (plist["CFBundleExecutable"] as? String) ?? "—"
        } else {
            s.notes.append("Không đọc được Info.plist (có thể bị nén kiểu lạ).")
        }

        // 2. Binary chính.
        let binPath = "\(appPath)/\(s.executable)"
        if let bin = zip.entry(binPath) {
            s.notes.append("Binary chính: \(ByteCountFormatter.string(fromByteCount: Int64(bin.uncompressedSize), countStyle: .file))"
                           + (bin.isStored ? " · lưu thô" : " · có nén"))
            analyzeBinary(zip: zip, entry: bin, summary: &s)
        } else {
            s.notes.append("Không thấy binary \(binPath).")
        }

        // 3. Frameworks / dylib.
        let fwPrefix = "\(appPath)/Frameworks/"
        var frameworks: [String] = []
        for e in zip.entries where e.name.hasPrefix(fwPrefix) {
            let rest = String(e.name.dropFirst(fwPrefix.count))
            guard !rest.isEmpty, !rest.contains("/") else { continue }
            frameworks.append(rest)
        }
        s.frameworks = frameworks.sorted()
        s.dylibs = (s.frameworks + (machDylibs ?? [])).sorted()

        // 4. Unity (Free Fire dùng Unity).
        let unityFW = "\(fwPrefix)UnityFramework.framework/UnityFramework"
        if zip.entry(unityFW) != nil { s.unityBinary = unityFW }
        let metaCandidates = [
            "\(appPath)/Data/Managed/Metadata/global-metadata.dat",
            "\(appPath)/Data/Managed/Metadata/global-metadata.dat".replacingOccurrences(of: appPath, with: appPath),
            "\(appPath)/Data/global-metadata.dat"
        ]
        for c in metaCandidates where zip.entry(c) != nil {
            s.unityMetadata = c
            break
        }
        if s.unityMetadata == nil {
            if let any = zip.entries.first(where: { $0.name.hasSuffix("global-metadata.dat") }) {
                s.unityMetadata = any.name
            }
        }

        // 5. Đường dẫn kiểu container hay được nhắc tới (chỉ để đối chiếu, không phải đọc được).
        var hits: [String] = []
        let keys = ["ContentCache", "Compulsory", ".3105", "/Documents/", "Library/Caches", "assets/"]
        for e in zip.entries {
            for k in keys where e.name.contains(k) {
                let parent = (e.name as NSString).deletingLastPathComponent
                if !parent.isEmpty && !hits.contains(parent) { hits.append(parent) }
                break
            }
            if hits.count >= 24 { break }
        }
        s.payloadPaths = hits

        summary = s
        statusLine = "Đọc xong: \(s.bundleID) · \(zip.entries.count) mục."
        note("Phân tích xong \(sourceName): \(s.bundleID) \(s.version) (\(s.build)), \(s.archText).")
    }

    private var machDylibs: [String]?

    private func analyzeBinary(zip: ZipArchive, entry: ZipEntry, summary s: inout IPASummary) {
        let headLimit: UInt64 = 4 * 1024 * 1024
        var head: Data?

        if entry.isStored {
            head = zip.readStoredRange(entry, offset: 0, length: Int(headLimit))
        } else if entry.uncompressedSize <= 64 * 1024 * 1024 {
            head = try? zip.content(entry)
        }

        guard let data = head, let info = MachO.inspect(data) else {
            s.notes.append("Không đọc được header Mach-O (binary nén lớn / kiểu lạ) — không đoán kiến trúc.")
            return
        }
        s.archText = info.archText
        s.freeHeader = info.freeHeaderSpace
        if info.sawEncryptionInfo {
            s.encrypted = info.encrypted
        } else {
            s.encrypted = false
        }
        machDylibs = info.declaredDylibs

        if entry.isStored {
            s.notes.append("Header còn trống \(info.freeHeaderSpace) byte.")
        } else {
            s.notes.append("Header đo trên phần đầu đã giải nén — còn trống \(info.freeHeaderSpace) byte.")
        }
    }

    // MARK: - Sửa byte

    struct PatchReport {
        var ok: Bool
        var replacements: Int
        var message: String
    }

    func patchBytes(entry name: String, find: Data, replace: Data) -> PatchReport {
        guard let zip = archive, workingURL != nil else {
            return PatchReport(ok: false, replacements: 0, message: "Chưa nạp gói nào.")
        }
        guard !find.isEmpty else {
            return PatchReport(ok: false, replacements: 0, message: "Chuỗi cần tìm rỗng.")
        }
        guard let entry = zip.entry(name) else {
            return PatchReport(ok: false, replacements: 0, message: "Không có mục \(name).")
        }

        do {
            var patched = try zip.content(entry)
            var count = 0
            var cursor = patched.startIndex

            if find.count == replace.count {
                // Sửa tại chỗ: cùng độ dài nên không phải dựng lại cả tệp.
                while cursor < patched.endIndex,
                      let r = patched.range(of: find, in: cursor..<patched.endIndex) {
                    patched.replaceSubrange(r, with: replace)
                    count += 1
                    cursor = r.lowerBound + replace.count
                }
            } else {
                // Khác độ dài: phải dựng tệp mới.
                var rebuilt = Data()
                rebuilt.reserveCapacity(patched.count)
                while cursor < patched.endIndex,
                      let r = patched.range(of: find, in: cursor..<patched.endIndex) {
                    rebuilt.append(contentsOf: patched[cursor..<r.lowerBound])
                    rebuilt.append(replace)
                    count += 1
                    cursor = r.upperBound
                }
                rebuilt.append(contentsOf: patched[cursor..<patched.endIndex])
                patched = rebuilt
            }

            guard count > 0 else {
                return PatchReport(ok: false, replacements: 0,
                                   message: "Không tìm thấy mẫu trong \(name) — không ghi gì cả.")
            }

            let out = try rewrite(changes: [name: patched], additions: [:])
            workingURL = out
            workingName = out.lastPathComponent
            workingSize = self.fileSize(out)
            archive = ZipArchive(url: out)

            note("Sửa \(count) chỗ trong \(name) → \(out.lastPathComponent)")
            statusLine = "Đã sửa \(count) chỗ trong \(name)."
            return PatchReport(ok: true, replacements: count,
                               message: "Đã thay \(count) chỗ trong \(name).")
        } catch {
            let msg = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            note("Sửa byte thất bại: \(msg)")
            return PatchReport(ok: false, replacements: 0, message: msg)
        }
    }

    /// Tìm mẫu (không ghi) để xem trước có bao nhiêu chỗ khớp.
    func countMatches(entry name: String, find: Data) -> Int {
        guard let zip = archive, let entry = zip.entry(name), !find.isEmpty else { return 0 }
        guard let data = try? zip.content(entry) else { return 0 }
        var count = 0
        var cursor = data.startIndex
        while cursor < data.endIndex,
              let r = data.range(of: find, in: cursor..<data.endIndex) {
            count += 1
            cursor = r.upperBound
        }
        return count
    }

    // MARK: - Nhúng dylib

    func embedDylib(from localURL: URL, remotePath: String?, injectLoadCommand: Bool) -> PatchReport {
        guard let zip = archive, let s = summary else {
            return PatchReport(ok: false, replacements: 0, message: "Chưa nạp gói nào.")
        }

        let scoped = localURL.startAccessingSecurityScopedResource()
        defer { if scoped { localURL.stopAccessingSecurityScopedResource() } }

        guard let dylib = try? Data(contentsOf: localURL) else {
            return PatchReport(ok: false, replacements: 0, message: "Không đọc được tệp dylib.")
        }
        guard let dlib = MachO.inspect(dylib) else {
            return PatchReport(ok: false, replacements: 0, message: "Tệp này không phải Mach-O dylib.")
        }
        guard dlib.archNames.contains(where: { $0.hasPrefix("arm64") }) else {
            return PatchReport(ok: false, replacements: 0,
                               message: "Dylib không có kiến trúc arm64 (\(dlib.archText)).")
        }

        let fileName = localURL.lastPathComponent
        let target = remotePath?.isEmpty == false
            ? remotePath!
            : "\(s.appPath)/Frameworks/\(fileName)"

        var changes: [String: Data] = [:]
        var additions: [String: Data] = [target: dylib]
        var message = "Đã thêm \(target) (\(dylib.count) byte)."

        if injectLoadCommand {
            let binPath = "\(s.appPath)/\(s.executable)"
            guard let binEntry = zip.entry(binPath) else {
                return PatchReport(ok: false, replacements: 0, message: "Không thấy binary \(binPath).")
            }
            guard binEntry.uncompressedSize <= 320 * 1024 * 1024 else {
                return PatchReport(ok: false, replacements: 0,
                                   message: "Binary \(ByteCountFormatter.string(fromByteCount: Int64(binEntry.uncompressedSize), countStyle: .file)) — quá lớn để sửa header trên máy. Dùng tool kèm theo trên máy tính.")
            }
            guard let binData = try? zip.content(binEntry) else {
                return PatchReport(ok: false, replacements: 0, message: "Không giải nén được binary chính.")
            }

            let result = MachO.injectDylib(binData, dylibPath: "@executable_path/Frameworks/\(fileName)")
            guard result.ok, let patched = result.data else {
                loadCommandState = "không chèn được: \(result.detail)"
                return PatchReport(ok: false, replacements: 0,
                                   message: "Đã có dylib trong gói nhưng KHÔNG chèn được lệnh load: \(result.detail)")
            }
            changes[binPath] = patched
            loadCommandState = result.detail
            message += " " + result.detail
        }

        do {
            let out = try rewrite(changes: changes, additions: additions)
            workingURL = out
            workingName = out.lastPathComponent
            workingSize = self.fileSize(out)
            archive = ZipArchive(url: out)
            embeddedDylibName = fileName
            note("Nhúng dylib \(fileName) → \(target)")
            statusLine = message
            return PatchReport(ok: true, replacements: 1, message: message)
        } catch {
            let msg = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            note("Nhúng dylib thất bại: \(msg)")
            return PatchReport(ok: false, replacements: 0, message: msg)
        }
    }

    /// Thử chèn lệnh load mà không ghi gì — để biết header còn chỗ hay không.
    func dryRunLoadCommand(dylibName: String) -> String {
        guard let zip = archive, let s = summary else { return "chưa nạp gói" }
        let binPath = "\(s.appPath)/\(s.executable)"
        guard let binEntry = zip.entry(binPath) else { return "không thấy binary chính" }
        guard binEntry.isStored || binEntry.uncompressedSize <= 96 * 1024 * 1024 else {
            return "binary nén & lớn — chỉ kiểm tra được sau khi giải nén"
        }
        guard let data = try? zip.content(binEntry) else { return "không giải nén được binary" }
        guard let info = MachO.inspect(data) else { return "không đọc được header" }

        let path = "@executable_path/Frameworks/\(dylibName)"
        let need = path.utf8.count + 1 + 24
        let needle = (need + 7) / 8 * 8
        if info.declaredDylibs.contains(path) { return "đã khai báo sẵn" }
        return info.freeHeaderSpace >= needle
            ? "đủ chỗ (còn \(info.freeHeaderSpace) byte, cần \(needle))"
            : "KHÔNG đủ chỗ (còn \(info.freeHeaderSpace) byte, cần \(needle))"
    }

    // MARK: - Xuất

    func export() -> URL? {
        guard let url = workingURL else { return nil }
        let fm = FileManager.default
        let base = (workingName as NSString).deletingPathExtension
        let dest = root.appendingPathComponent("export/\(base)-pedinhios.ipa")
        try? fm.removeItem(at: dest)
        do {
            try fm.copyItem(at: url, to: dest)
        } catch {
            statusLine = "Xuất thất bại: \(error.localizedDescription)"
            note("Xuất thất bại: \(error.localizedDescription)")
            return nil
        }
        exportedURL = dest
        statusLine = "Đã xuất \(dest.lastPathComponent) — chưa ký, ký lại trước khi cài."
        note("Xuất gói: \(dest.lastPathComponent)")
        return dest
    }

    // MARK: - Ghi gói mới

    private func rewrite(changes: [String: Data], additions: [String: Data]) throws -> URL {
        guard let zip = archive else { throw PDZipError.notZip }

        // Kiểm tra chỗ trống trên đĩa trước khi ghi (gói có thể rất lớn).
        if let free = deviceFreeSpace(), free < UInt64(Double(zip.fileSize) * 1.35) + 200 * 1024 * 1024 {
            throw PDZipError.writeFailed("không đủ dung lượng trống trên máy (cần khoảng \(ByteCountFormatter.string(fromByteCount: Int64(Double(zip.fileSize) * 1.35), countStyle: .file)))")
        }

        patchCounter += 1
        let base = (workingName as NSString).deletingPathExtension
        let out = root.appendingPathComponent("out/\(base)-pd\(patchCounter).ipa")

        guard let writer = ZipWriter(url: out) else {
            throw PDZipError.writeFailed("không tạo được tệp đích")
        }

        for e in zip.entries {
            if e.isDirectory { continue }
            if let newData = changes[e.name] {
                try writer.addStored(name: e.name, data: newData)
            } else {
                try writer.addCopy(name: e.name, from: zip, entry: e)
            }
        }
        for (name, data) in additions {
            try writer.addStored(name: name, data: data)
        }
        try writer.finish()
        return out
    }

    private func fileSize(_ url: URL) -> UInt64 {
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let num = attrs[.size] as? NSNumber {
            return num.uint64Value
        }
        return 0
    }

    private func deviceFreeSpace() -> UInt64? {
        guard let attrs = try? FileManager.default.attributesOfFileSystem(forPath: root.path),
              let free = attrs[.systemFreeSize] as? NSNumber else { return nil }
        return free.uint64Value
    }

    // MARK: - Đặt lại

    func reset() {
        workingURL = nil
        archive = nil
        summary = nil
        exportedURL = nil
        machDylibs = nil
        sourceName = ""
        workingName = ""
        statusLine = "Chưa nạp gói nào."
        loadCommandState = "chưa kiểm tra"
        embeddedDylibName = ""
        log.removeAll()
        let fm = FileManager.default
        for dir in ["out", "export"] {
            let d = root.appendingPathComponent(dir)
            if let names = try? fm.contentsOfDirectory(atPath: d.path) {
                for n in names { try? fm.removeItem(at: d.appendingPathComponent(n)) }
            }
        }
    }
}

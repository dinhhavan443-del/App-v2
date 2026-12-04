//
//  FileVault.swift
//  PEDINHIOS AIMLOCK
//
//  Người dùng chọn tệp bằng Files (UIDocumentPicker), app sao chép vào thư mục riêng
//  của mình để quản lý. Chỉ nhận những đuôi tệp khai báo trước, có kiểm tra thật.
//

import Foundation
import Combine

struct BundledAppFile: Identifiable, Hashable {
    let url: URL
    let relativePath: String
    let size: Int64
    let isDirectory: Bool

    var id: String { relativePath }
    var name: String { url.lastPathComponent }
    var ext: String { url.pathExtension.lowercased() }

    var sizeText: String {
        isDirectory ? "Thư mục" : ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var kindText: String {
        if isDirectory { return "Thư mục" }
        if ext == "dylib" { return "Thư viện động · DYLIB" }
        if ext == "3105" { return "Gói PATCH 3105" }
        if ext == "json" { return "Dữ liệu JSON" }
        if ext == "plist" { return "Property List" }
        if ext == "framework" { return "Framework" }
        return ext.isEmpty ? "Tệp ứng dụng" : ext.uppercased()
    }
}

struct VaultFile: Identifiable, Hashable {
    let path: String
    let name: String
    let size: Int64
    let modified: Date

    var id: String { path }
    var url: URL { URL(fileURLWithPath: path) }
    var ext: String { (name as NSString).pathExtension.lowercased() }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var dateText: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "dd/MM/yyyy HH:mm"
        return f.string(from: modified)
    }

    var isPatch: Bool { ext == "3105" }
}

@MainActor
final class FileVault: ObservableObject {

    static let shared = FileVault()

    static let allowedExtensions: Set<String> = ["3105", "json", "zip", "bin", "txt", "plist", "dat"]

    @Published private(set) var files: [VaultFile] = []
    @Published private(set) var bundledFiles: [BundledAppFile] = []
    @Published private(set) var bundleScanMessage: String = "Chưa quét gói ứng dụng."
    @Published private(set) var lastMessage: String = ""
    @Published private(set) var appStorageWritable: Bool = false
    @Published private(set) var documentAccessMessage: String = "Chưa chọn tài liệu từ Files."
    @Published private(set) var lastDocumentAccessGranted: Bool? = nil

    let root: URL

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        root = docs.appendingPathComponent("PEDINHIOS", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        refreshAccessStatus()
        reload()
        scanAppBundle()
    }

    var patchFiles: [VaultFile] { files.filter { $0.isPatch } }

    /// Quét các tài nguyên được đóng gói bên trong chính ứng dụng đã cài.
    /// Đây là vùng chỉ đọc; không truy cập container của ứng dụng khác.
    func scanAppBundle() {
        let bundleURL = Bundle.main.bundleURL.standardizedFileURL
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .fileSizeKey]
        guard let enumerator = fm.enumerator(
            at: bundleURL,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles],
            errorHandler: { _, _ in true }
        ) else {
            bundledFiles = []
            bundleScanMessage = "iOS không cho phép liệt kê gói ứng dụng."
            return
        }

        var found: [BundledAppFile] = []
        for case let url as URL in enumerator {
            let pathParts = url.pathComponents
            if pathParts.contains("_CodeSignature") {
                enumerator.skipDescendants()
                continue
            }

            let values = try? url.resourceValues(forKeys: Set(keys))
            let isDirectory = values?.isDirectory ?? false
            let isRegularFile = values?.isRegularFile ?? false
            guard isDirectory || isRegularFile else { continue }

            let relative = String(url.path.dropFirst(bundleURL.path.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !relative.isEmpty else { continue }

            found.append(BundledAppFile(
                url: url,
                relativePath: relative,
                size: Int64(values?.fileSize ?? 0),
                isDirectory: isDirectory
            ))
        }

        bundledFiles = found.sorted {
            if $0.isDirectory != $1.isDirectory { return !$0.isDirectory }
            return $0.relativePath.localizedCaseInsensitiveCompare($1.relativePath) == .orderedAscending
        }
        let fileCount = found.filter { !$0.isDirectory }.count
        let total = found.filter { !$0.isDirectory }.reduce(Int64(0)) { $0 + $1.size }
        bundleScanMessage = "Đã quét gói PEDINHIOS: \(fileCount) tệp · \(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))."
    }

    /// Kiểm tra quyền đọc/ghi trong sandbox riêng của chính ứng dụng.
    /// Không suy diễn quyền truy cập container của ứng dụng khác.
    func refreshAccessStatus() {
        let probe = root.appendingPathComponent(".pedinhios-access-check-\(UUID().uuidString)")
        do {
            try Data("ok".utf8).write(to: probe, options: .atomic)
            let readable = (try Data(contentsOf: probe)) == Data("ok".utf8)
            try? FileManager.default.removeItem(at: probe)
            appStorageWritable = readable
        } catch {
            appStorageWritable = false
        }
    }

    func reload() {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: root.path) else {
            files = []
            return
        }
        var list: [VaultFile] = []
        for name in names {
            if name.hasPrefix(".") { continue }
            let url = root.appendingPathComponent(name)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { continue }
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            let modified = (attrs?[.modificationDate] as? Date) ?? Date(timeIntervalSince1970: 0)
            list.append(VaultFile(path: url.path, name: name, size: size, modified: modified))
        }
        files = list.sorted { $0.modified > $1.modified }
    }

    /// Sao chép tệp người dùng chọn vào thư mục app. Trả về số tệp đã nhận.
    @discardableResult
    func importFiles(from urls: [URL]) -> Int {
        let fm = FileManager.default
        var added = 0
        var rejected: [String] = []

        for url in urls {
            let ext = url.pathExtension.lowercased()
            guard Self.allowedExtensions.contains(ext) else {
                rejected.append(url.lastPathComponent)
                continue
            }

            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            var destination = root.appendingPathComponent(url.lastPathComponent)
            if fm.fileExists(atPath: destination.path) {
                let base = (url.lastPathComponent as NSString).deletingPathExtension
                let suffix = (url.lastPathComponent as NSString).pathExtension
                let stamp = Int(Date().timeIntervalSince1970)
                destination = root.appendingPathComponent(suffix.isEmpty ? "\(base)_\(stamp)" : "\(base)_\(stamp).\(suffix)")
            }

            do {
                if !fm.fileExists(atPath: destination.path) {
                    try fm.copyItem(at: url, to: destination)
                } else {
                    try fm.removeItem(at: destination)
                    try fm.copyItem(at: url, to: destination)
                }
                added += 1
                lastDocumentAccessGranted = true
                documentAccessMessage = "iOS cho phép đọc tệp đã chọn: \(url.lastPathComponent). Đã sao chép vào PEDINHIOS."
            } catch {
                // Thử đọc/ghi dữ liệu trực tiếp nếu copyItem bị chặn.
                if let data = try? Data(contentsOf: url),
                   (try? data.write(to: destination, options: .atomic)) != nil {
                    added += 1
                    lastDocumentAccessGranted = true
                    documentAccessMessage = "iOS cho phép đọc tệp đã chọn: \(url.lastPathComponent). Đã sao chép vào PEDINHIOS."
                } else {
                    rejected.append(url.lastPathComponent)
                    lastDocumentAccessGranted = false
                    documentAccessMessage = "Không đọc được tệp \(url.lastPathComponent). Quyền truy cập hoặc nhà cung cấp tài liệu có thể đã hết hạn/từ chối."
                }
            }
        }

        refreshAccessStatus()
        reload()

        if rejected.isEmpty {
            lastMessage = added == 0 ? "Không có tệp nào được chọn." : "Đã nhận \(added) tệp."
        } else {
            lastMessage = "Đã nhận \(added) tệp · bỏ qua \(rejected.count) tệp không đúng định dạng (\(Self.allowedExtensions.sorted().joined(separator: ", ")))."
        }
        return added
    }

    func delete(_ file: VaultFile) {
        try? FileManager.default.removeItem(at: file.url)
        reload()
        lastMessage = "Đã xoá \(file.name)."
    }

    func deleteAll() {
        for file in files { try? FileManager.default.removeItem(at: file.url) }
        reload()
        lastMessage = "Đã xoá toàn bộ tệp trong kho."
    }

    func totalSize() -> Int64 {
        files.reduce(0) { $0 + $1.size }
    }
}

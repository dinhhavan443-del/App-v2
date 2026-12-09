//
//  FileVault.swift
//  PEDINHIOS AIMLOCK
//
//  Người dùng chọn tệp bằng Files (UIDocumentPicker), app sao chép vào thư mục riêng
//  của mình để quản lý. Chỉ nhận những đuôi tệp khai báo trước, có kiểm tra thật.
//

import Foundation
import Combine

/// Một mục nằm trong Bundle.main của chính ứng dụng PEDINHIOS.
/// Đây chỉ là metadata để hiển thị; không đại diện cho tệp của ứng dụng khác.
struct BundledAppFile: Identifiable, Hashable {
    let relativePath: String
    let name: String
    let size: Int64
    let isDirectory: Bool

    var id: String { relativePath }
    var ext: String { (name as NSString).pathExtension.lowercased() }

    var kindText: String {
        if isDirectory { return "Thư mục" }
        return ext.isEmpty ? "Tệp" : ext.uppercased()
    }

    var sizeText: String {
        if isDirectory { return "—" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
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

    /// Nhận rộng hơn bản 2.2: có thêm ipa, dylib, db và tệp cấu hình thường gặp.
    static let allowedExtensions: Set<String> = [
        "3105", "json", "zip", "bin", "txt", "plist", "dat",
        "ipa", "dylib", "db", "sqlite", "xml", "csv", "log", "cfg", "ini", "so", "png", "jpg"
    ]

    @Published private(set) var files: [VaultFile] = []
    @Published private(set) var lastMessage: String = ""
    @Published private(set) var bundledFiles: [BundledAppFile] = []
    @Published private(set) var bundleScanMessage: String = "Chưa quét gói ứng dụng."

    let root: URL

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        root = docs.appendingPathComponent("PEDINHIOS", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        reload()
    }

    var patchFiles: [VaultFile] { files.filter { $0.isPatch } }

    /// Chỉ liệt kê tài nguyên nằm trong Bundle.main; không truy cập container ứng dụng khác.
    func scanAppBundle() {
        let rootURL = Bundle.main.bundleURL
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            bundledFiles = []
            bundleScanMessage = "Không thể liệt kê tài nguyên của gói ứng dụng."
            return
        }

        var found: [BundledAppFile] = []
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            let relative = url.path.replacingOccurrences(of: rootURL.path + "/", with: "")
            guard !relative.isEmpty else { continue }
            found.append(BundledAppFile(
                relativePath: relative,
                name: url.lastPathComponent,
                size: Int64(values?.fileSize ?? 0),
                isDirectory: values?.isDirectory ?? false
            ))
        }
        bundledFiles = found.sorted { $0.relativePath.localizedCaseInsensitiveCompare($1.relativePath) == .orderedAscending }
        bundleScanMessage = "Đã quét \(found.count) mục trong Bundle.main. Đây là tài nguyên của PEDINHIOS, không phải tệp của game/ứng dụng khác."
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
            } catch {
                // Thử đọc/ghi dữ liệu trực tiếp nếu copyItem bị chặn.
                if let data = try? Data(contentsOf: url) {
                    try? data.write(to: destination, options: .atomic)
                    added += 1
                } else {
                    rejected.append(url.lastPathComponent)
                }
            }
        }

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

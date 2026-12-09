//
//  Patch3105.swift
//  Pedinhios Aimlock
//
//  Bộ giải mã + áp dụng gói patch ".3105" (định dạng iTech 3105 PatchPackage v9).
//
//  Cấu trúc gói (.3105):
//      "3105PATCH\0"                             10 byte
//      binary plist {schemaVersion, packageID, isPasswordProtected,
//                    publicContentKey (32B), keyFingerprint (32B),
//                    encryptedPayload}
//      encryptedPayload = AES-256-GCM(combined) = nonce(12) | ciphertext | tag(16)
//      AAD = "3105PATCH/v<schemaVersion>/payload/<packageID>"
//      key = publicContentKey
//
//  Nội dung sau khi giải mã: plist {project: {...rules...}, replacementDigests}
//  Mỗi rule = thay 1 file trong container của game (vd. assetindexer của avatar).
//

import Foundation
import CryptoKit

// MARK: - Model

struct PatchRule {
    let id: String
    let bundleID: String
    let relativePath: String
    let filename: String
    let data: Data
    let digest: Data?

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
    }
}

struct PatchPackage: Identifiable {
    let id: String              // packageID
    let name: String
    let author: String
    let schemaVersion: Int
    let bundleIDs: [String]
    let createdAt: String
    let rules: [PatchRule]
    let sourceURL: URL?

    var shortBundle: String {
        bundleIDs.map { bid -> String in
            switch bid {
            case "com.dts.freefireth": return "FF"
            case "com.dts.freefiremax": return "FF MAX"
            case "com.dts.freefiresg": return "FF SG"
            default: return bid
            }
        }.joined(separator: " · ")
    }

    func rules(for bundleID: String) -> [PatchRule] {
        rules.filter { $0.bundleID == bundleID }
    }
}

enum Patch3105Error: LocalizedError {
    case badMagic
    case badPlist
    case badKey
    case passwordProtected
    case cryptoFailed
    case noRuleForTarget
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .badMagic:          return "Không phải gói .3105"
        case .badPlist:          return "Header plist hỏng"
        case .badKey:            return "Khoá gói không hợp lệ"
        case .passwordProtected: return "Gói có mật khẩu"
        case .cryptoFailed:      return "Giải mã thất bại (gói hỏng)"
        case .noRuleForTarget:   return "Gói này không dành cho game đang chọn"
        case .writeFailed(let s): return "Ghi file thất bại: \(s)"
        }
    }
}

// MARK: - Codec

enum Patch3105Codec {

    static let magic = Data("3105PATCH\u{0}".utf8)   // 10 byte

    /// Giải mã 1 gói .3105 từ Data.
    static func decode(_ raw: Data, source: URL? = nil) throws -> PatchPackage {
        guard raw.count > 64, raw.prefix(magic.count) == magic else {
            throw Patch3105Error.badMagic
        }

        let plistData = raw.subdata(in: magic.count..<raw.count)
        guard let obj = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil),
              let env = obj as? [String: Any] else {
            throw Patch3105Error.badPlist
        }

        let version   = (env["schemaVersion"] as? Int) ?? 0
        let packageID = (env["packageID"] as? String) ?? ""
        let protected = (env["isPasswordProtected"] as? Bool) ?? false
        guard !protected else { throw Patch3105Error.passwordProtected }

        guard let contentKey = env["publicContentKey"] as? Data,
              contentKey.count == 32 else { throw Patch3105Error.badKey }
        guard let payload = env["encryptedPayload"] as? Data,
              payload.count > 28 else { throw Patch3105Error.cryptoFailed }

        // AAD = "3105PATCH/v<version>/payload/<packageID>"
        let aadString = "3105PATCH/v\(version)/payload/\(packageID)"
        guard let aad = aadString.data(using: .utf8) else { throw Patch3105Error.cryptoFailed }

        let plain: Data
        do {
            let box = try AES.GCM.SealedBox(combined: payload)
            plain = try AES.GCM.open(box, using: SymmetricKey(data: contentKey), authenticating: aad)
        } catch {
            throw Patch3105Error.cryptoFailed
        }

        guard let parsed = try? PropertyListSerialization.propertyList(from: plain, options: [], format: nil),
              let dict = parsed as? [String: Any],
              let project = dict["project"] as? [String: Any] else {
            throw Patch3105Error.badPlist
        }

        let digests = (dict["replacementDigests"] as? [String: Data]) ?? [:]
        let bundleIDs = (project["bundleIdentifiers"] as? [String]) ?? []

        var rules: [PatchRule] = []
        for r in (project["rules"] as? [[String: Any]]) ?? [] {
            guard let id = r["id"] as? String,
                  let rel = r["relativePath"] as? String,
                  let data = r["replacementData"] as? Data else { continue }
            let bid = (r["bundleID"] as? String) ?? bundleIDs.first ?? ""
            let fname = (r["replacementFilename"] as? String) ?? (rel as NSString).lastPathComponent
            rules.append(PatchRule(id: id, bundleID: bid, relativePath: rel,
                                   filename: fname, data: data, digest: digests[id]))
        }

        return PatchPackage(
            id: packageID,
            name: (project["name"] as? String) ?? "Patch",
            author: (project["author"] as? String) ?? "—",
            schemaVersion: version,
            bundleIDs: bundleIDs,
            createdAt: (project["updatedAt"] as? String) ?? "",
            rules: rules,
            sourceURL: source
        )
    }

    static func decode(fileURL: URL) throws -> PatchPackage {
        let data = try Data(contentsOf: fileURL)
        return try decode(data, source: fileURL)
    }

    /// Các gói .3105 đóng sẵn trong app (Resources/Patches).
    static func bundled() -> [PatchPackage] {
        let urls = Bundle.main.urls(forResourcesWithExtension: "3105", subdirectory: nil) ?? []
        return urls.compactMap { try? decode(fileURL: $0) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Mã hoá lại thành gói .3105 (dùng cho tool desktop / xuất gói tự tạo).
    static func encode(name: String, author: String, bundleID: String,
                       relativePath: String, replacement: Data) throws -> Data {
        let pkgID = UUID().uuidString
        let keyBytes = Data((0..<32).map { _ in UInt8.random(in: 0...255) })
        let version = 9

        let ruleID = UUID().uuidString
        let project: [String: Any] = [
            "id": UUID().uuidString,
            "name": name,
            "author": author,
            "isPrivate": false,
            "createdAt": ISO8601DateFormatter().string(from: Date()),
            "updatedAt": ISO8601DateFormatter().string(from: Date()),
            "bundleIdentifiers": [bundleID],
            "appGroupIdentifiers": [],
            "systemAppGroupIdentifiers": [],
            "settings": [],
            "directories": [[
                "id": UUID().uuidString,
                "containerKind": "application",
                "bundleID": bundleID,
                "relativePath": (relativePath as NSString).deletingLastPathComponent
            ]],
            "rules": [[
                "id": ruleID,
                "operation": "replace",
                "containerKind": "application",
                "bundleID": bundleID,
                "relativePath": relativePath,
                "replacementFilename": (relativePath as NSString).lastPathComponent,
                "replacementData": replacement
            ]]
        ]
        let digests: [String: Data] = [ruleID: Data(SHA256.hash(data: replacement))]

        let inner: [String: Any] = ["project": project, "replacementDigests": digests]
        let plain = try PropertyListSerialization.data(fromPropertyList: inner, format: .binary, options: 0)

        let aad = Data("3105PATCH/v\(version)/payload/\(pkgID)".utf8)
        let box = try AES.GCM.seal(plain, using: SymmetricKey(data: keyBytes), authenticating: aad)
        guard let combined = box.combined else { throw Patch3105Error.cryptoFailed }

        let env: [String: Any] = [
            "schemaVersion": version,
            "packageID": pkgID,
            "isPasswordProtected": false,
            "publicContentKey": keyBytes,
            "keyFingerprint": Data(SHA256.hash(data: keyBytes)),
            "encryptedPayload": combined
        ]
        let header = try PropertyListSerialization.data(fromPropertyList: env, format: .binary, options: 0)
        return magic + header
    }
}

// MARK: - Áp dụng / khôi phục

struct PatchManifestEntry: Codable {
    var packageName: String
    var packageID: String
    var relativePath: String
    var appliedAt: Date
    var backupName: String
    var appliedSHA: String?
}

enum PatchApplier {

    static let backupDirName = ".pedinhios_patch"
    static let manifestName = "manifest.json"

    /// Thư mục gốc được phép ghi.
    /// - Luôn có: Documents của chính app.
    /// - Thêm: container thật của app đích, nhưng CHỈ khi iOS thực sự cho truy cập
    ///   (jailbreak / TrollStore + entitlement). Không có quyền thì danh sách chỉ còn Documents,
    ///   và mọi thao tác ghi vào game sẽ bị từ chối thay vì ghi nhầm chỗ.
    /// Thư mục người dùng tự cấp quyền trong màn Quản lý tệp.
    /// Chỉ được phép ghi khi người dùng đã chọn tay — không tự thêm đường dẫn nào khác.
    static var extraRoots: [URL] = []

    private static func allowedRoots() -> [URL] {
        var roots: [URL] = [
            FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].standardizedFileURL
        ]
        for path in ContainerAccess.accessibleContainerPaths() {
            roots.append(URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL)
        }
        for url in extraRoots {
            roots.append(url.standardizedFileURL)
        }
        return roots
    }

    private static func validatedContainer(_ container: String) -> URL? {
        let candidate = URL(fileURLWithPath: container, isDirectory: true).standardizedFileURL
        for root in allowedRoots() {
            let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
            if candidate.path == root.path || candidate.path.hasPrefix(rootPath) { return candidate }
        }
        return nil
    }

    private static func safeDestination(container: URL, relativePath: String) -> URL? {
        guard !relativePath.isEmpty,
              !relativePath.hasPrefix("/"),
              !relativePath.contains("\\") else { return nil }
        let parts = relativePath.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.allSatisfy({ $0 != "." && $0 != ".." && !$0.isEmpty }) else { return nil }
        let dest = parts.reduce(container) { $0.appendingPathComponent(String($1)) }.standardizedFileURL
        let base = container.path.hasSuffix("/") ? container.path : container.path + "/"
        guard dest.path.hasPrefix(base) else { return nil }
        return dest
    }

    private static func backupDir(_ container: URL) -> URL {
        container.appendingPathComponent(backupDirName, isDirectory: true)
    }

    private static func manifestURL(_ container: URL) -> URL {
        backupDir(container).appendingPathComponent(manifestName)
    }

    static func manifest(container: String) -> [PatchManifestEntry] {
        guard let safe = validatedContainer(container),
              let data = try? Data(contentsOf: manifestURL(safe)),
              let list = try? JSONDecoder().decode([PatchManifestEntry].self, from: data) else { return [] }
        return list
    }

    private static func save(_ list: [PatchManifestEntry], container: URL) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(list) {
            try? FileManager.default.createDirectory(at: backupDir(container), withIntermediateDirectories: true)
            try? data.write(to: manifestURL(container), options: .atomic)
        }
    }

    static func sha256Hex(_ data: Data) -> String {
        Data(SHA256.hash(data: data)).map { String(format: "%02x", $0) }.joined()
    }

    static func isApplied(_ pkg: PatchPackage, container: String) -> Bool {
        guard let safe = validatedContainer(container) else { return false }
        let rules = pkg.rules
        guard !rules.isEmpty else { return false }
        for rule in rules {
            guard let dest = safeDestination(container: safe, relativePath: rule.relativePath),
                  let current = try? Data(contentsOf: dest),
                  sha256Hex(current) == sha256Hex(rule.data) else { return false }
        }
        return true
    }

    @discardableResult
    static func apply(_ pkg: PatchPackage, bundleID: String, container: String,
                      userGranted: Bool = false) throws -> Int {
        // Chỉ cho phép: Documents của chính app, container thật của app đích
        // mà iOS đã thật sự cấp quyền, hoặc thư mục người dùng tự chọn tay.
        let ownBundleID = Bundle.main.bundleIdentifier ?? ""
        let isTargetApp = ContainerAccess.targets.contains { $0.id == bundleID }
        guard bundleID == ownBundleID || isTargetApp else {
            throw Patch3105Error.noRuleForTarget
        }
        guard let safe = validatedContainer(container) else {
            throw Patch3105Error.noRuleForTarget
        }
        if isTargetApp, !userGranted, let real = ContainerAccess.containerPath(for: bundleID), real != safe.path {
            throw Patch3105Error.noRuleForTarget
        }
        let rules = pkg.rules(for: bundleID)
        guard !rules.isEmpty else { throw Patch3105Error.noRuleForTarget }

        let fm = FileManager.default
        try fm.createDirectory(at: backupDir(safe), withIntermediateDirectories: true)
        var list = manifest(container: safe.path)
        let stamp = Int(Date().timeIntervalSince1970)

        for rule in rules {
            guard let dest = safeDestination(container: safe, relativePath: rule.relativePath) else {
                throw Patch3105Error.writeFailed("Đường dẫn không hợp lệ: \(rule.relativePath)")
            }
            let parent = dest.deletingLastPathComponent()
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)

            if let current = try? Data(contentsOf: dest),
               !list.contains(where: { $0.relativePath == rule.relativePath }) {
                let backupName = "\(stamp)_\(UUID().uuidString)_\(rule.filename).bak"
                let backupURL = backupDir(safe).appendingPathComponent(backupName)
                try current.write(to: backupURL, options: .atomic)
                list.append(PatchManifestEntry(packageName: pkg.name,
                                               packageID: pkg.id,
                                               relativePath: rule.relativePath,
                                               appliedAt: Date(),
                                               backupName: backupName,
                                               appliedSHA: sha256Hex(rule.data)))
            }

            do {
                try rule.data.write(to: dest, options: .atomic)
            } catch {
                throw Patch3105Error.writeFailed(rule.filename)
            }
        }

        save(list, container: safe)
        return rules.count
    }

    @discardableResult
    static func restoreAll(container: String) -> Int {
        guard let safe = validatedContainer(container) else { return 0 }
        let fm = FileManager.default
        let list = manifest(container: safe.path)
        var count = 0
        for entry in list {
            guard let dest = safeDestination(container: safe, relativePath: entry.relativePath) else { continue }
            let source = backupDir(safe).appendingPathComponent(entry.backupName).standardizedFileURL
            let backupBase = backupDir(safe).path + "/"
            guard source.path.hasPrefix(backupBase), let data = try? Data(contentsOf: source) else { continue }
            do {
                try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: dest, options: .atomic)
                count += 1
            } catch { continue }
        }
        save([], container: safe)
        return count
    }
}

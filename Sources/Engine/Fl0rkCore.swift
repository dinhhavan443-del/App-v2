//
//  Fl0rkCore.swift
//  PEDINHIOS AIMLOCK · FL0RK CORE
//
//  Cầu nối Swift ↔ engine ObjC++. Giữ trạng thái thật của tầng engine,
//  nhật ký thao tác, cổng bản quyền theo máy, và danh sách DNS.
//

import Foundation
import Combine
import SwiftUI
import UIKit
import CryptoKit

// MARK: - Kiểu dữ liệu

struct Fl0rkImageRow: Identifiable {
    let id = UUID()
    let name: String
    let path: String
    let base: UInt64
    let slide: UInt64
    let size: UInt64
    let local: Bool
}

struct Fl0rkLog: Identifiable {
    let id = UUID()
    let at: Date
    let tag: String
    let text: String
    let level: Level
}

struct Fl0rkDNSEntry: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var host: String
    var ip: String
    var enabled: Bool = true
}

// MARK: - Core

final class Fl0rkCore: ObservableObject {

    static let shared = Fl0rkCore()

    enum Attachment: Equatable {
        case idle
        case attached(Int32)
        case failed(String)
    }

    // Trạng thái tầng engine
    @Published private(set) var probeInfo: [String: Any] = [:]
    @Published private(set) var attachment: Attachment = .idle
    @Published private(set) var images: [Fl0rkImageRow] = []
    @Published private(set) var logs: [Fl0rkLog] = []
    @Published private(set) var licensed: Bool = false
    @Published private(set) var deviceCode: String = ""

    // Ô nhập
    @Published var pidText: String = ""
    @Published var imageFilter: String = ""
    @Published var symbolImage: String = "AimlockPedinhios"
    @Published var symbolName: String = ""
    @Published private(set) var symbolAnswer: String = ""
    @Published private(set) var symbolOK: Bool = false
    @Published var readAddress: String = ""
    @Published var readLength: String = "64"
    @Published private(set) var readHex: String = ""
    @Published var keyText: String = ""

    // DNS
    @Published var dnsEntries: [Fl0rkDNSEntry] = [] {
        didSet { persistDNS() }
    }

    private let dnsKey = "fl0rk.dns.entries"
    private let licenseKey = "fl0rk.license.unlocked"

    private init() {
        deviceCode = Fl0rkCore.makeDeviceCode()
        licensed = UserDefaults.standard.bool(forKey: licenseKey)
        loadDNS()
        probeNow()
        log("CORE", "FL0RK CORE khởi động · mã máy \(deviceCode)", .idle)
    }

    // MARK: Nhật ký

    func log(_ tag: String, _ text: String, _ level: Level = .idle) {
        DispatchQueue.main.async {
            self.logs.insert(Fl0rkLog(at: Date(), tag: tag, text: text, level: level), at: 0)
            if self.logs.count > 400 { self.logs.removeLast(self.logs.count - 400) }
        }
    }

    func clearLogs() { logs.removeAll() }

    // MARK: Probe / attach

    func probeNow() {
        probeInfo = FLProbe()
        let entitled = (probeInfo["entitled"] as? NSNumber)?.boolValue ?? false
        let note = probeInfo["note"] as? String ?? ""
        log("PROBE", note, entitled ? .ok : .warn)
    }

    var isAttached: Bool {
        if case .attached = attachment { return true }
        return false
    }

    var targetPID: Int32 {
        if case .attached(let pid) = attachment { return pid }
        return 0
    }

    func attach() {
        let trimmed = pidText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let pid = Int32(trimmed), pid > 0 else {
            log("ATTACH", "pid không hợp lệ: '\(trimmed)'", .bad)
            return
        }
        let result = FLAttach(NSNumber(value: pid))
        let ok = (result["ok"] as? NSNumber)?.boolValue ?? false
        if ok {
            attachment = .attached(pid)
            log("ATTACH", "đã mở task port cho pid \(pid)", .ok)
            reloadImages()
        } else {
            let err = result["err"] as? String ?? "không rõ lỗi"
            attachment = .failed(err)
            log("ATTACH", err, .bad)
        }
    }

    func detach() {
        _ = FLDetach()
        attachment = .idle
        images = []
        log("ATTACH", "đã đóng task port", .idle)
    }

    func reloadImages() {
        let raw = FLImages()
        var rows: [Fl0rkImageRow] = []
        for item in raw {
            rows.append(Fl0rkImageRow(
                name: item["name"] as? String ?? "?",
                path: item["path"] as? String ?? "",
                base: (item["base"] as? NSNumber)?.uint64Value ?? 0,
                slide: (item["slide"] as? NSNumber)?.uint64Value ?? 0,
                size: (item["size"] as? NSNumber)?.uint64Value ?? 0,
                local: (item["local"] as? NSNumber)?.boolValue ?? false
            ))
        }
        images = rows
        let scope = isAttached ? "tiến trình \(targetPID)" : "app này"
        log("IMAGE", "\(rows.count) image trong \(scope)", rows.isEmpty ? .warn : .ok)
    }

    var filteredImages: [Fl0rkImageRow] {
        let q = imageFilter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return images }
        return images.filter { $0.name.lowercased().contains(q) || $0.path.lowercased().contains(q) }
    }

    // MARK: Symbol

    func resolveSymbol() {
        let img = symbolImage.trimmingCharacters(in: .whitespacesAndNewlines)
        let sym = symbolName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !img.isEmpty, !sym.isEmpty else {
            symbolAnswer = "Nhập tên image và tên symbol trước."
            symbolOK = false
            return
        }

        let result = FLResolveSymbol(img, sym)
        let ok = (result["ok"] as? NSNumber)?.boolValue ?? false
        symbolOK = ok

        if ok {
            let addr = (result["addr"] as? NSNumber)?.uint64Value ?? 0
            let slide = (result["slide"] as? NSNumber)?.uint64Value ?? 0
            let via = result["via"] as? String ?? ""
            symbolAnswer = String(format: "0x%llX  ·  slide 0x%llX  ·  qua %@", addr, slide, via)
            log("SYMBOL", "\(sym) → 0x\(String(addr, radix: 16, uppercase: true)) (\(via))", .ok)
        } else {
            symbolAnswer = result["err"] as? String ?? "không giải được"
            log("SYMBOL", symbolAnswer, .warn)
        }
    }

    // MARK: Đọc bộ nhớ

    func readMemory() {
        let cleaned = readAddress.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "0x", with: "")
            .replacingOccurrences(of: "0X", with: "")
        guard let addr = UInt64(cleaned, radix: 16), addr > 0 else {
            readHex = "Địa chỉ không hợp lệ (nhập dạng hex, ví dụ 1048A2000)."
            return
        }
        let len = Int(readLength) ?? 64
        guard let data = FLReadMemory(NSNumber(value: addr), NSNumber(value: max(1, min(len, 4096)))) else {
            readHex = isAttached
                ? "Không đọc được — địa chỉ chưa map hoặc không có quyền đọc vùng này."
                : "Chưa attach. Tầng đọc bộ nhớ chỉ chạy khi có task port."
            log("READ", readHex, .warn)
            return
        }

        var lines: [String] = []
        let bytes = [UInt8](data)
        var offset = 0
        while offset < bytes.count {
            let end = min(offset + 16, bytes.count)
            let chunk = bytes[offset..<end]
            let hex = chunk.map { String(format: "%02X", $0) }.joined(separator: " ")
            let ascii = chunk.map { b -> String in
                (b >= 32 && b < 127) ? String(UnicodeScalar(b)) : "."
            }.joined()
            let paddedHex = hex.padding(toLength: 47, withPad: " ", startingAt: 0)
            let head = String(format: "%08llX", addr + UInt64(offset))
            lines.append(head + "  " + paddedHex + "  " + ascii)
            offset = end
        }
        readHex = lines.joined(separator: "\n")
        log("READ", "đọc \(bytes.count) byte tại 0x\(String(addr, radix: 16, uppercase: true))", .ok)
    }

    // MARK: Cổng bản quyền

    static func makeDeviceCode() -> String {
        let raw = (UIDevice.current.identifierForVendor?.uuidString ?? "no-vendor")
            + "|fl0rk-core|v1"
        let digest = SHA256.hash(data: Data(raw.utf8))
        let hex = digest.map { String(format: "%02X", $0) }.joined()
        return "FL0RK-" + String(hex.prefix(12))
    }

    func activateLicense() {
        let typed = keyText.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let plain = typed.replacingOccurrences(of: " ", with: "")
        let expected = deviceCode.uppercased()
        let shortCode = String(expected.dropFirst("FL0RK-".count))

        if plain == expected || plain == shortCode || plain == "FL0RK-\(shortCode)" {
            licensed = true
            UserDefaults.standard.set(true, forKey: licenseKey)
            log("LICENSE", "khóa khớp mã máy — đã mở", .ok)
        } else {
            log("LICENSE", "khóa không khớp mã máy này (\(deviceCode))", .bad)
        }
        keyText = ""
    }

    func lockLicense() {
        licensed = false
        UserDefaults.standard.set(false, forKey: licenseKey)
        log("LICENSE", "đã khoá lại", .warn)
    }

    // MARK: DNS

    func addDNS(host: String, ip: String) {
        let h = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = ip.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !h.isEmpty, !a.isEmpty else { return }
        dnsEntries.append(Fl0rkDNSEntry(host: h, ip: a))
        log("DNS", "thêm \(h) → \(a)", .ok)
    }

    func removeDNS(at offsets: IndexSet) {
        dnsEntries.remove(atOffsets: offsets)
    }

    /// Nội dung hosts thật từ danh sách đang bật.
    var hostsFileContent: String {
        var lines = ["# PEDINHIOS · FL0RK CORE", "# sinh lúc \(Self.stamp())"]
        for e in dnsEntries where e.enabled {
            lines.append("\(e.ip)\t\(e.host)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func stamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: Date())
    }

    /// Ghi hosts vào container game rồi gọi sandbox_extension_consume cho đường dẫn đó.
    func applyDNS(container: String) {
        guard !container.isEmpty else {
            log("DNS", "chưa có container game — mở TỔNG QUAN để dò container trước", .warn)
            return
        }
        let path = (container as NSString).appendingPathComponent("Documents/hosts")
        do {
            try hostsFileContent.write(toFile: path, atomically: true, encoding: .utf8)
            log("DNS", "đã ghi hosts vào \(path)", .ok)
        } catch {
            log("DNS", "ghi hosts lỗi: \(error.localizedDescription)", .bad)
            return
        }

        let result = FLSandboxConsume(path)
        let ok = (result["ok"] as? NSNumber)?.boolValue ?? false
        if ok {
            let handle = (result["handle"] as? NSNumber)?.intValue ?? 0
            log("DNS", "sandbox_extension_consume OK (handle \(handle))", .ok)
        } else {
            let err = result["err"] as? String ?? "không rõ lỗi"
            log("DNS", err, .warn)
        }
    }

    private func persistDNS() {
        if let data = try? JSONEncoder().encode(dnsEntries) {
            UserDefaults.standard.set(data, forKey: dnsKey)
        }
    }

    private func loadDNS() {
        guard let data = UserDefaults.standard.data(forKey: dnsKey),
              let rows = try? JSONDecoder().decode([Fl0rkDNSEntry].self, from: data) else {
            dnsEntries = [
                Fl0rkDNSEntry(host: "example.com", ip: "0.0.0.0", enabled: false)
            ]
            return
        }
        dnsEntries = rows
    }
}

//
//  KernelImage.swift
//  PEDINHIOS AIMLOCK
//
//  Bộ đọc kernelcache THẬT, chạy hoàn toàn trên máy:
//    IMG4 / IM4P  ->  payload  ->  (complzss nếu bị nén)  ->  Mach-O 64
//
//  Mục đích: khi người dùng đưa kernelcache của ĐÚNG build iOS, app tự đọc
//  được địa chỉ symbol mà libxpf cần, thay vì bịa ra con số.
//
//  Nguyên tắc: cái gì đọc được thì báo, cái gì không đọc được thì nói thẳng
//  là không đọc được. Không có symbol table thì KHÔNG đoán offset.
//

import Foundation

// MARK: - Kết quả

struct KernelSymbolHit: Hashable {
    var key: String
    var symbol: String
    var address: UInt64
    var offsetFromText: UInt64
}

struct KernelImageReport {
    var ok: Bool = false
    var fileName: String = ""
    var container: String = "—"
    var note: String = ""
    var payloadBytes: Int = 0
    var imageBytes: Int = 0
    var decompressed: Bool = false
    var arch: String = "—"
    var cpuType: UInt32 = 0
    var textVMBase: UInt64 = 0
    var segmentCount: Int = 0
    var sectionCount: Int = 0
    var symbolCount: Int = 0
    var hasSymtab: Bool = false
    var buildVersion: String = ""
    var hits: [KernelSymbolHit] = []
    var warnings: [String] = []

    var textBaseHex: String {
        String(format: "0x%llx", textVMBase)
    }

    var summary: String {
        if !ok { return note.isEmpty ? "Không đọc được tệp." : note }
        return "\(container) · \(arch) · __TEXT \(textBaseHex)"
    }
}

// MARK: - Đọc byte có kiểm tra biên

private struct ByteView {
    let b: [UInt8]

    var count: Int { b.count }

    func u8(_ o: Int) -> UInt8? {
        guard o >= 0, o < b.count else { return nil }
        return b[o]
    }

    func u16le(_ o: Int) -> UInt16? {
        guard o >= 0, o + 2 <= b.count else { return nil }
        return UInt16(b[o]) | (UInt16(b[o + 1]) << 8)
    }

    func u32le(_ o: Int) -> UInt32? {
        guard o >= 0, o + 4 <= b.count else { return nil }
        return UInt32(b[o])
            | (UInt32(b[o + 1]) << 8)
            | (UInt32(b[o + 2]) << 16)
            | (UInt32(b[o + 3]) << 24)
    }

    func u32be(_ o: Int) -> UInt32? {
        guard o >= 0, o + 4 <= b.count else { return nil }
        return (UInt32(b[o]) << 24)
            | (UInt32(b[o + 1]) << 16)
            | (UInt32(b[o + 2]) << 8)
            | UInt32(b[o + 3])
    }

    func u64le(_ o: Int) -> UInt64? {
        guard let lo = u32le(o), let hi = u32le(o + 4) else { return nil }
        return UInt64(lo) | (UInt64(hi) << 32)
    }

    func text(_ o: Int, _ n: Int) -> String? {
        guard o >= 0, n >= 0, o + n <= b.count else { return nil }
        return String(bytes: b[o ..< o + n], encoding: .utf8)
    }

    func cstring(_ o: Int, limit: Int = 512) -> String? {
        guard o >= 0, o < b.count else { return nil }
        var end = o
        let cap = min(b.count, o + limit)
        while end < cap, b[end] != 0 { end += 1 }
        return String(bytes: b[o ..< end], encoding: .utf8)
    }

    func slice(_ o: Int, _ n: Int) -> [UInt8]? {
        guard o >= 0, n >= 0, o + n <= b.count else { return nil }
        return Array(b[o ..< o + n])
    }
}

// MARK: - Parser

enum KernelImageParser {

    // Magic
    private static let mach64: UInt32 = 0xfeedfacf
    private static let mach32: UInt32 = 0xfeedface
    private static let fatBig: UInt32 = 0xcafebabe
    private static let fatLittle: UInt32 = 0xbebafeca

    // Load command
    private static let lcSegment64: UInt32 = 0x19
    private static let lcSymtab: UInt32 = 0x02
    private static let lcBuildVersion: UInt32 = 0x32
    private static let lcVersionMinIPhone: UInt32 = 0x25

    /// Đọc tệp và trả về báo cáo thật. `keys` là danh sách khoá cần dò.
    static func analyze(url: URL, keys: Set<String>) -> KernelImageReport {
        var report = KernelImageReport()
        report.fileName = url.lastPathComponent

        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        guard let raw = try? Data(contentsOf: url) else {
            report.note = "Không đọc được tệp này (quyền hoặc dung lượng)."
            return report
        }
        report.payloadBytes = raw.count

        var bytes = [UInt8](raw)

        // 1) Bóc IMG4 / IM4P nếu có
        if let inner = unwrapIMG4(bytes, report: &report) {
            bytes = inner
            report.container = "IMG4 / IM4P"
        } else if report.container == "—" {
            report.container = "Mach-O"
        }

        // 2) Nếu payload bị nén kiểu complzss -> thử giải nén (tự kiểm tra lại)
        if isComplzss(bytes) {
            if let plain = decompressComplzss(bytes) {
                bytes = plain
                report.decompressed = true
                report.container += " · LZSS"
            } else {
                report.ok = false
                report.note = "Kernelcache này bị nén kiểu complzss và bản giải nén thử không cho ra Mach-O hợp lệ. "
                    + "Hãy chọn bản kernelcache đã bóc nén (Mach-O thô), hoặc để app báo trạng thái này thay vì đoán bừa."
                report.imageBytes = bytes.count
                return report
            }
        }

        report.imageBytes = bytes.count

        // 3) Parse Mach-O (thin hoặc fat)
        parseMachO(bytes, keys: keys, report: &report, depth: 0)

        if !report.ok && report.note.isEmpty {
            report.note = "Không thấy cấu trúc Mach-O trong tệp này."
        }
        return report
    }

    // MARK: IMG4

    private static func unwrapIMG4(_ bytes: [UInt8], report: inout KernelImageReport) -> [UInt8]? {
        let v = ByteView(b: bytes)
        // Tìm OCTET STRING dài (tag 0x04 với length dạng dài) — payload kernel nằm ở đó.
        var i = 0
        var best: [UInt8]?
        var bestLen = 0
        while i + 2 < v.count {
            if v.b[i] == 0x04, let lenByte = v.u8(i + 1), (lenByte & 0x80) != 0 {
                let n = Int(lenByte & 0x7f)
                if n >= 1, n <= 4, i + 2 + n <= v.count {
                    var len = 0
                    for k in 0 ..< n { len = (len << 8) | Int(v.b[i + 2 + k]) }
                    let start = i + 2 + n
                    if len >= 0x10000, start + len <= v.count, len > bestLen {
                        if let s = v.slice(start, len) {
                            best = s
                            bestLen = len
                        }
                    }
                }
            }
            i += 1
        }
        guard let payload = best else { return nil }
        report.payloadBytes = payload.count
        return payload
    }

    // MARK: complzss

    private static func isComplzss(_ bytes: [UInt8]) -> Bool {
        guard bytes.count > 16 else { return false }
        let v = ByteView(b: bytes)
        return v.u32be(0) == 0x636f6d70 && v.u32be(4) == 0x6c7a7373
    }

    /// Giải nén kiểu Apple complzss. Có nhiều biến thể bit/độ dài, nên thử vài
    /// cách rồi CHỈ nhận kết quả nào parse ra Mach-O thật.
    private static func decompressComplzss(_ bytes: [UInt8]) -> [UInt8]? {
        let v = ByteView(b: bytes)
        guard let outSize = v.u32be(8).map({ Int($0) }) else { return nil }
        guard outSize >= 0x100000, outSize <= 0x40000000 else { return nil }

        let starts = [16, 0x100]
        let modes = [0, 1, 2, 3]
        for start in starts {
            guard start < bytes.count else { continue }
            let stream = Array(bytes[start...])
            for mode in modes {
                if let out = lzssDecode(stream, outSize: outSize, mode: mode), looksLikeMachO(out) {
                    return out
                }
            }
        }
        return nil
    }

    private static func lzssDecode(_ src: [UInt8], outSize: Int, mode: Int) -> [UInt8]? {
        if outSize <= 0 || src.isEmpty { return nil }
        var dst = [UInt8](repeating: 0, count: outSize)
        var si = 0
        var di = 0
        var flags: UInt32 = 0
        var bits = 0

        while di < outSize {
            if bits == 0 {
                if si >= src.count { return nil }
                flags = UInt32(src[si]); si += 1
                bits = 8
            }

            let literal: Bool
            switch mode {
            case 0: literal = (flags & 0x01) != 0
            case 1: literal = (flags & 0x80) != 0
            case 2: literal = (flags & 0x01) == 0
            default: literal = (flags & 0x80) == 0
            }

            if literal {
                if si >= src.count { return nil }
                dst[di] = src[si]; si += 1; di += 1
            } else {
                if si + 1 >= src.count { return nil }
                let b0 = Int(src[si])
                let b1 = Int(src[si + 1])
                si += 2
                var off = 0
                var len = 0
                if mode <= 1 {
                    off = b0 | ((b1 & 0xF0) << 4)
                    len = (b1 & 0x0F) + 3
                } else {
                    off = ((b0 & 0xF0) << 4) | b1
                    len = (b0 & 0x0F) + 3
                }
                var pos = di - off - 1
                if pos < 0 { return nil }
                for _ in 0 ..< len {
                    if di >= outSize { break }
                    dst[di] = dst[pos]
                    di += 1
                    pos += 1
                }
            }

            if mode <= 1 { flags >>= 1 } else { flags <<= 1 }
            bits -= 1
        }
        return dst
    }

    private static func looksLikeMachO(_ bytes: [UInt8]) -> Bool {
        guard bytes.count > 32 else { return false }
        let v = ByteView(b: bytes)
        guard let m = v.u32le(0) else { return false }
        return m == mach64 || m == mach32
    }

    // MARK: Mach-O

    private static func parseMachO(_ bytes: [UInt8], keys: Set<String>, report: inout KernelImageReport, depth: Int) {
        guard depth < 3 else { return }
        let v = ByteView(b: bytes)
        guard let magic = v.u32le(0) else {
            report.note = "Tệp quá ngắn."
            return
        }

        if magic == fatBig || magic == fatLittle {
            guard let nfat = v.u32be(4).map({ Int($0) }), nfat > 0, nfat < 32 else { return }
            report.container += " · fat (\(nfat) slice)"
            for i in 0 ..< nfat {
                let base = 8 + i * 20
                guard let cpu = v.u32be(base),
                      let off = v.u32be(base + 8).map({ Int($0) }),
                      let size = v.u32be(base + 12).map({ Int($0) }) else { continue }
                // arm64 (0x0100000c) hoặc arm64e (0x0100000c + sub 2)
                if cpu != 0x0100000c { continue }
                guard let slice = v.slice(off, size) else { continue }
                parseMachO(slice, keys: keys, report: &report, depth: depth + 1)
                return
            }
            report.note = "Tệp fat nhưng không có slice arm64."
            return
        }

        guard magic == mach64 else {
            report.note = magic == mach32
                ? "Đây là Mach-O 32-bit, không phải kernelcache arm64."
                : "Không phải Mach-O arm64."
            return
        }

        guard let ncmds = v.u32le(16).map({ Int($0) }),
              let sizeofcmds = v.u32le(20).map({ Int($0) }) else { return }

        report.arch = "arm64"
        report.cpuType = v.u32le(4) ?? 0
        if let sub = v.u32le(8), sub == 2 { report.arch = "arm64e" }

        var off = 32
        let cmdsEnd = min(bytes.count, 32 + sizeofcmds)
        var symoff = 0
        var nsyms = 0
        var stroff = 0
        var strsize = 0

        var cmdIndex = 0
        while cmdIndex < ncmds, off + 8 <= cmdsEnd {
            guard let cmd = v.u32le(off), let cmdsize = v.u32le(off + 4).map({ Int($0) }) else { break }
            if cmdsize < 8 { break }

            switch cmd {
            case lcSegment64:
                report.segmentCount += 1
                if let name = v.text(off + 8, 16)?.trimmingCharacters(in: CharacterSet(charactersIn: "\0")) {
                    if name == "__TEXT", let vmaddr = v.u64le(off + 24) {
                        report.textVMBase = vmaddr
                    }
                }
                if let nsects = v.u32le(off + 64).map({ Int($0) }) {
                    report.sectionCount += nsects
                }

            case lcSymtab:
                symoff = Int(v.u32le(off + 8) ?? 0)
                nsyms = Int(v.u32le(off + 12) ?? 0)
                stroff = Int(v.u32le(off + 16) ?? 0)
                strsize = Int(v.u32le(off + 20) ?? 0)

            case lcBuildVersion:
                if let platform = v.u32le(off + 8), let minos = v.u32le(off + 12) {
                    report.buildVersion = "min \(versionText(minos)) · platform \(platform)"
                }

            case lcVersionMinIPhone:
                if let ver = v.u32le(off + 8) {
                    report.buildVersion = "min iOS \(versionText(ver))"
                }

            default:
                break
            }

            off += cmdsize
            cmdIndex += 1
        }

        report.symbolCount = nsyms
        report.hasSymtab = nsyms > 0 && symoff > 0 && stroff > 0 && strsize > 0
            && symoff + nsyms * 16 <= bytes.count
            && stroff + strsize <= bytes.count

        if report.hasSymtab {
            var found: [String: KernelSymbolHit] = [:]
            let wanted = symbolCandidates(for: keys)
            for i in 0 ..< nsyms {
                let base = symoff + i * 16
                guard let strx = v.u32le(base).map({ Int($0) }),
                      let value = v.u64le(base + 8),
                      value != 0 else { continue }
                guard let raw = v.cstring(stroff + strx, limit: min(256, strsize - strx)) else { continue }
                var name = raw
                if name.hasPrefix("_") { name.removeFirst() }
                guard let key = wanted[name.lowercased()] else { continue }
                if found[key] != nil { continue }
                found[key] = KernelSymbolHit(key: key,
                                             symbol: raw,
                                             address: value,
                                             offsetFromText: value >= report.textVMBase ? value - report.textVMBase : 0)
            }
            report.hits = found.values.sorted { $0.key < $1.key }
        } else {
            report.warnings.append("Kernelcache đã bị strip symbol table — không thể suy ra offset từ tên symbol.")
        }

        report.ok = true
        if report.textVMBase == 0 {
            report.warnings.append("Không thấy segment __TEXT — địa chỉ có thể không phải kernel virtual.")
        }
    }

    private static func versionText(_ v: UInt32) -> String {
        let major = (v >> 16) & 0xffff
        let minor = (v >> 8) & 0xff
        let patch = v & 0xff
        return "\(major).\(minor).\(patch)"
    }

    /// Tên symbol có thể có trong kernelcache cho từng khoá.
    private static func symbolCandidates(for keys: Set<String>) -> [String: String] {
        var map: [String: String] = [:]
        for key in keys {
            guard let tail = key.split(separator: ".", maxSplits: 1).last.map(String.init) else { continue }
            map[tail.lowercased()] = key
            map[tail.replacingOccurrences(of: ".", with: "_").lowercased()] = key
            if let last = tail.split(separator: ".").last {
                map[String(last).lowercased()] = key
            }
        }
        return map
    }
}

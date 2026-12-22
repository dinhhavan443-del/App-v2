//
//  MachO.swift
//  PEDINHIOS AIMLOCK
//
//  Đọc và sửa header Mach-O ở mức byte, thật:
//  - Nhận diện thin / fat, kiến trúc, iOS có mã hoá binary hay không (cryptid).
//  - Liệt kê dylib mà app đang khai báo load.
//  - Chèn thêm một lệnh LC_LOAD_DYLIB nếu header còn chỗ trống (tính bằng số byte thật).
//    Không đủ chỗ thì báo đúng số byte còn thiếu — KHÔNG cắt bớt dữ liệu, KHÔNG đoán.
//
//  Ghi chú thật: sau khi sửa header, chữ ký codesign cũ không còn hợp lệ.
//  Gói xuất ra luôn là IPA chưa ký, phải ký lại bằng Sideloadly / ESign / TrollStore.
//

import Foundation

struct MachSlice {
    var cputype: UInt32
    var subtype: UInt32
    var offset: UInt64
    var size: UInt64
}

struct MachInfo {
    var is64Bit: Bool = true
    var isFat: Bool = false
    var slices: [MachSlice] = []
    var archNames: [String] = []
    var encrypted: Bool = false
    var sawEncryptionInfo: Bool = false
    var freeHeaderSpace: Int = 0
    var declaredDylibs: [String] = []

    var archText: String { archNames.isEmpty ? "?" : archNames.joined(separator: " · ") }
}

enum MachError: LocalizedError {
    case notMachO
    case truncated
    case noRoom(need: Int, have: Int)
    case badFat

    var errorDescription: String? {
        switch self {
        case .notMachO:      return "Không phải Mach-O (magic không khớp)."
        case .truncated:     return "Dữ liệu Mach-O bị cắt, không đọc hết header."
        case .noRoom(let n, let h):
            return "Header chỉ còn \(h) byte trống, cần \(n) byte. Không chèn được mà không dịch dữ liệu."
        case .badFat:        return "Fat header không hợp lệ."
        }
    }
}

enum MachO {

    // MARK: Magic

    static let mhMagic64: UInt32 = 0xFEED_FACF
    static let mhMagic32: UInt32 = 0xFEED_FACE
    static let fatMagic: UInt32  = 0xCAFE_BABE
    static let fatMagic64: UInt32 = 0xCAFE_BABF

    static let lcSegment64: UInt32 = 0x19
    static let lcSegment: UInt32   = 0x01
    static let lcEncInfo: UInt32   = 0x21
    static let lcEncInfo64: UInt32 = 0x2C
    static let lcLoadDylib: UInt32 = 0x0C
    static let lcLoadWeakDylib: UInt32 = 0x18
    static let lcLoadReexport: UInt32 = 0x1F
    static let lcLazyLoad: UInt32  = 0x20

    // MARK: Đọc

    /// Thông tin tổng quát của một binary (thin hoặc fat).
    static func inspect(_ data: Data) -> MachInfo? {
        guard data.count >= 4 else { return nil }
        let magic = u32(data, 0)

        if magic == fatMagic || magic == fatMagic64 {
            guard let slices = fatSlices(data) else { return nil }
            var info = MachInfo()
            info.isFat = true
            info.slices = slices
            info.archNames = slices.map { archName($0.cputype, $0.subtype) }

            if let first = slices.first(where: { isArm64($0.cputype) }) ?? slices.first {
                if let thin = thinInfo(data, base: Int(first.offset), limit: Int(first.size)) {
                    info.is64Bit = thin.is64Bit
                    info.encrypted = thin.encrypted
                    info.sawEncryptionInfo = thin.sawEncryptionInfo
                    info.freeHeaderSpace = thin.freeHeaderSpace
                    info.declaredDylibs = thin.declaredDylibs
                }
            }
            return info
        }

        if let thin = thinInfo(data, base: 0, limit: data.count) {
            var info = MachInfo()
            info.is64Bit = thin.is64Bit
            info.archNames = [archName(thin.cputype, thin.subtype)]
            info.encrypted = thin.encrypted
            info.sawEncryptionInfo = thin.sawEncryptionInfo
            info.freeHeaderSpace = thin.freeHeaderSpace
            info.declaredDylibs = thin.declaredDylibs
            info.slices = [MachSlice(cputype: thin.cputype, subtype: thin.subtype,
                                     offset: 0, size: UInt64(data.count))]
            return info
        }
        return nil
    }

    private struct ThinInfo {
        var is64Bit: Bool
        var cputype: UInt32
        var subtype: UInt32
        var freeHeaderSpace: Int
        var encrypted: Bool
        var sawEncryptionInfo: Bool
        var declaredDylibs: [String]
    }

    private static func fatSlices(_ data: Data) -> [MachSlice]? {
        let n = u32BE(data, 4)
        guard n > 0, n < 32 else { return nil }
        var out: [MachSlice] = []
        var off = 8
        for _ in 0..<Int(n) {
            guard off + 20 <= data.count else { return nil }
            let cputype = u32BE(data, off)
            let subtype = u32BE(data, off + 4)
            let offset = u64BE(data, off + 8)
            let size = u64BE(data, off + 16)
            out.append(MachSlice(cputype: cputype, subtype: subtype, offset: offset, size: size))
            off += 20
        }
        return out.isEmpty ? nil : out
    }

    private static func thinInfo(_ data: Data, base: Int, limit: Int) -> ThinInfo? {
        guard base >= 0, base + 28 <= data.count else { return nil }
        guard base + limit <= data.count else { return nil }
        let magic = u32(data, base)

        let is64: Bool
        let headerSize: Int
        switch magic {
        case mhMagic64: is64 = true;  headerSize = 32
        case mhMagic32: is64 = false; headerSize = 28
        default: return nil
        }

        let cputype = u32(data, base + 4)
        let subtype = u32(data, base + 8)
        let ncmds = u32(data, base + 16)
        let sizeofcmds = u32(data, base + 20)

        guard ncmds < 4096, sizeofcmds < 8 * 1024 * 1024 else { return nil }
        let lcStart = base + headerSize
        let lcEnd = lcStart + Int(sizeofcmds)
        guard lcEnd <= data.count, lcEnd <= base + limit else { return nil }

        var off = lcStart
        var minSectionOffset = Int.max
        var encrypted = false
        var sawEnc = false
        var dylibs: [String] = []

        for _ in 0..<Int(ncmds) {
            guard off + 8 <= lcEnd else { break }
            let cmd = u32(data, off)
            let cmdsize = Int(u32(data, off + 4))
            guard cmdsize >= 8, off + cmdsize <= lcEnd else { break }

            switch cmd {
            case lcSegment64:
                if off + 72 <= lcEnd {
                    let nsects = Int(u32(data, off + 64))
                    var s = off + 72
                    for _ in 0..<nsects {
                        guard s + 80 <= lcEnd else { break }
                        let fileOff = Int(u32(data, s + 40))
                        if fileOff > 0 && fileOff < minSectionOffset { minSectionOffset = fileOff }
                        s += 80
                    }
                }
            case lcSegment:
                if off + 56 <= lcEnd {
                    let nsects = Int(u32(data, off + 48))
                    var s = off + 56
                    for _ in 0..<nsects {
                        guard s + 68 <= lcEnd else { break }
                        let fileOff = Int(u32(data, s + 40))
                        if fileOff > 0 && fileOff < minSectionOffset { minSectionOffset = fileOff }
                        s += 68
                    }
                }
            case lcEncInfo, lcEncInfo64:
                sawEnc = true
                if off + 20 <= lcEnd, u32(data, off + 16) != 0 { encrypted = true }
            case lcLoadDylib, lcLoadWeakDylib, lcLoadReexport, lcLazyLoad:
                if off + 12 <= lcEnd {
                    let nameOff = Int(u32(data, off + 8))
                    if nameOff > 0 && nameOff < cmdsize {
                        if let s = cString(data, at: off + nameOff, limit: off + cmdsize) {
                            dylibs.append(s)
                        }
                    }
                }
            default:
                break
            }
            off += cmdsize
        }

        let contentStart = minSectionOffset == Int.max ? lcEnd : minSectionOffset
        let free = max(0, contentStart - lcEnd)

        return ThinInfo(is64Bit: is64,
                        cputype: cputype,
                        subtype: subtype,
                        freeHeaderSpace: free,
                        encrypted: encrypted,
                        sawEncryptionInfo: sawEnc,
                        declaredDylibs: dylibs)
    }

    // MARK: Chèn LC_LOAD_DYLIB

    struct InjectResult {
        var ok: Bool
        var detail: String
        var data: Data?
    }

    /// Chèn lệnh load dylib vào mọi slice arm64 (fat) hoặc slice duy nhất (thin).
    /// Chỉ chèn khi header còn đủ chỗ trống — không thay đổi kích thước file.
    static func injectDylib(_ binary: Data, dylibPath: String) -> InjectResult {
        guard !binary.isEmpty else {
            return InjectResult(ok: false, detail: "Binary rỗng.", data: nil)
        }

        let info = inspect(binary)
        guard let machInfo = info else {
            return InjectResult(ok: false, detail: "Không đọc được header Mach-O.", data: nil)
        }

        if machInfo.declaredDylibs.contains(dylibPath) {
            return InjectResult(ok: true,
                                detail: "Binary đã khai báo sẵn \(dylibPath) — không cần chèn thêm.",
                                data: binary)
        }

        var out = binary
        var messages: [String] = []

        if machInfo.isFat {
            var anyDone = false
            for slice in machInfo.slices where isArm64(slice.cputype) {
                if let thin = injectThin(&out, base: Int(slice.offset), dylibPath: dylibPath) {
                    messages.append("✓ \(archName(slice.cputype, slice.subtype)): \(thin)")
                    anyDone = true
                } else {
                    messages.append("• \(archName(slice.cputype, slice.subtype)): header không đủ chỗ")
                }
            }
            guard anyDone else {
                return InjectResult(ok: false,
                                    detail: messages.joined(separator: "\n") + "\nChưa chèn được vào slice nào.",
                                    data: nil)
            }
            return InjectResult(ok: true, detail: messages.joined(separator: "\n"), data: out)
        }

        guard isArm64(machInfo.slices.first?.cputype ?? 0) || machInfo.archNames.first?.hasPrefix("arm") == true else {
            return InjectResult(ok: false, detail: "Chỉ hỗ trợ arm64. Kiến trúc này: \(machInfo.archText)", data: nil)
        }

        guard let msg = injectThin(&out, base: 0, dylibPath: dylibPath) else {
            let need = loadCommandSize(dylibPath)
            return InjectResult(ok: false,
                                detail: "Header chỉ còn \(machInfo.freeHeaderSpace) byte trống, cần \(need) byte.",
                                data: nil)
        }
        return InjectResult(ok: true, detail: "✓ \(machInfo.archText): \(msg)", data: out)
    }

    private static func injectThin(_ data: inout Data, base: Int, dylibPath: String) -> String? {
        guard base >= 0, base + 32 <= data.count else { return nil }
        let magic = u32(data, base)
        guard magic == mhMagic64 || magic == mhMagic32 else { return nil }
        let is64 = (magic == mhMagic64)
        let headerSize = is64 ? 32 : 28

        var ncmds = u32(data, base + 16)
        let sizeofcmds = Int(u32(data, base + 20))
        let lcStart = base + headerSize
        let lcEnd = lcStart + sizeofcmds
        guard lcEnd <= data.count else { return nil }

        // Tìm chỗ trống thật: hết load command ↔ section đầu tiên.
        var off = lcStart
        var minSectionOffset = Int.max
        for _ in 0..<Int(ncmds) {
            guard off + 8 <= lcEnd else { break }
            let cmd = u32(data, off)
            let cmdsize = Int(u32(data, off + 4))
            guard cmdsize >= 8, off + cmdsize <= lcEnd else { break }

            if cmd == lcSegment64 && off + 72 <= lcEnd {
                let nsects = Int(u32(data, off + 64))
                var s = off + 72
                for _ in 0..<nsects {
                    guard s + 80 <= lcEnd else { break }
                    let fo = Int(u32(data, s + 40))
                    if fo > 0 && fo < minSectionOffset { minSectionOffset = fo }
                    s += 80
                }
            } else if cmd == lcSegment && off + 56 <= lcEnd {
                let nsects = Int(u32(data, off + 48))
                var s = off + 56
                for _ in 0..<nsects {
                    guard s + 68 <= lcEnd else { break }
                    let fo = Int(u32(data, s + 40))
                    if fo > 0 && fo < minSectionOffset { minSectionOffset = fo }
                    s += 68
                }
            }
            off += cmdsize
        }

        let contentStart = minSectionOffset == Int.max ? lcEnd : minSectionOffset
        let free = max(0, contentStart - lcEnd)

        let cmdData = loadCommandData(dylibPath)
        guard free >= cmdData.count else { return nil }

        data.replaceSubrange(lcEnd..<(lcEnd + cmdData.count), with: cmdData)
        ncmds += 1
        var n = ncmds.littleEndian
        withUnsafeBytes(of: &n) { raw in
            data.replaceSubrange((base + 16)..<(base + 20), with: raw)
        }
        var s = UInt32(sizeofcmds + cmdData.count).littleEndian
        withUnsafeBytes(of: &s) { raw in
            data.replaceSubrange((base + 20)..<(base + 24), with: raw)
        }

        return "chèn \(cmdData.count) byte lệnh load, còn trống \(free - cmdData.count) byte."
    }

    private static func loadCommandSize(_ path: String) -> Int {
        loadCommandData(path).count
    }

    /// LC_LOAD_DYLIB: cmd, cmdsize, name offset (24), timestamp, current, compat, chuỗi path + NUL, pad 8.
    private static func loadCommandData(_ path: String) -> Data {
        let nameBytes = Array(path.utf8) + [0]
        var size = 24 + nameBytes.count
        while size % 8 != 0 { size += 1 }

        var d = Data(capacity: size)
        d.appendLE32(lcLoadDylib)
        d.appendLE32(UInt32(size))
        d.appendLE32(24)      // offset của tên trong lệnh
        d.appendLE32(2)       // timestamp
        d.appendLE32(0)       // current_version
        d.appendLE32(0)       // compatibility_version
        d.append(contentsOf: nameBytes)
        while d.count < size { d.append(0) }
        return d
    }

    // MARK: Tên kiến trúc

    static func isArm64(_ cputype: UInt32) -> Bool {
        cputype == 0x0100_000C
    }

    static func archName(_ cputype: UInt32, _ subtype: UInt32) -> String {
        switch cputype {
        case 0x0100_000C:
            return (subtype & 0xFF) == 2 ? "arm64e" : "arm64"
        case 12:
            return "armv7"
        case 0x0100_0007:
            return "x86_64"
        case 7:
            return "i386"
        default:
            return String(format: "cpu 0x%X", cputype)
        }
    }

    // MARK: Đọc số

    private static func u32(_ d: Data, _ o: Int) -> UInt32 {
        guard o >= 0, o + 4 <= d.count else { return 0 }
        return UInt32(d[o]) | (UInt32(d[o + 1]) << 8) | (UInt32(d[o + 2]) << 16) | (UInt32(d[o + 3]) << 24)
    }

    private static func u64BE(_ d: Data, _ o: Int) -> UInt64 {
        guard o >= 0, o + 8 <= d.count else { return 0 }
        var v: UInt64 = 0
        for i in 0..<8 { v = (v << 8) | UInt64(d[o + i]) }
        return v
    }

    private static func u32BE(_ d: Data, _ o: Int) -> UInt32 {
        guard o >= 0, o + 4 <= d.count else { return 0 }
        return (UInt32(d[o]) << 24) | (UInt32(d[o + 1]) << 16) | (UInt32(d[o + 2]) << 8) | UInt32(d[o + 3])
    }

    private static func cString(_ d: Data, at start: Int, limit: Int) -> String? {
        guard start >= 0, start < d.count else { return nil }
        var end = start
        let stop = min(limit, d.count)
        while end < stop && d[end] != 0 { end += 1 }
        guard end > start else { return nil }
        return String(data: d.subdata(in: start..<end), encoding: .utf8)
    }
}

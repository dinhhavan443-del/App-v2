//
//  KernelArbRead.swift
//  PEDINHIOS AIMLOCK
//
//  Tầng "đọc bộ nhớ kernel" — CHỈ có hai thứ được coi là đọc được:
//
//    1) Có task port của kernel_task  -> đọc bộ nhớ ĐANG CHẠY (live).
//       Không có port thì iOS chặn ở tầng Mach, không có cách nào vòng qua
//       bằng code thường. Đây là sự thật của nền tảng, không phải "app thiếu".
//
//    2) Có kernelcache của ĐÚNG build -> đọc ẢNH TĨNH.
//       Nội dung là byte thật của kernel (đọc từ tệp), nhưng KHÔNG phải RAM
//       đang chạy, và KHÔNG có biến đổi theo thời gian.
//
//  Không có cả hai -> KHÔNG đọc được. App không bịa byte, không in
//  "ĐÃ XÁC NHẬN" khi chưa đọc được gì.
//
//  Phần kiểm tra KASLR + kiểm tra log exploit là toán thật:
//  nó chỉ ra chỗ mâu thuẫn trong những con số được gửi tới.
//

import Foundation
import UIKit
import Darwin
import MachO

// MARK: - Loại backend

enum KABackendKind: String {
    case kernelTask = "kernel_task"
    case staticImage = "static"
    case none = "none"

    var text: String {
        switch self {
        case .kernelTask:  return "LIVE · RAM kernel"
        case .staticImage: return "STATIC · ảnh kernelcache"
        case .none:        return "KHÔNG ĐỌC ĐƯỢC"
        }
    }
}

// MARK: - Hợp đồng chung

protocol KAReadBackend: AnyObject {
    var kind: KABackendKind { get }
    var label: String { get }
    var isLive: Bool { get }
    var isAvailable: Bool { get }
    var limitation: String { get }
    var diagnostics: [String] { get }
    var textBase: UInt64? { get }
    var byteCount: Int { get }
    func read(_ address: UInt64, size: Int) -> Data?
}

// MARK: - Backend 1: kernel_task (RAM thật)

/// Lấy task port của kernel_task (pid 0) rồi đọc bằng mach_vm_read_overwrite.
/// Trên máy không có môi trường đặc biệt, task_for_pid trả về lỗi — và đó là
/// kết quả THẬT, được ghi lại nguyên văn.
final class KATaskBackend: KAReadBackend {

    let kind: KABackendKind = .kernelTask
    let label = "kernel_task · mach_vm_read_overwrite"
    let isLive = true

    private(set) var isAvailable = false
    private(set) var limitation = ""
    private(set) var diagnostics: [String] = []
    private(set) var textBase: UInt64?
    var byteCount: Int { isAvailable ? 1 : 0 }

    private var port: mach_port_t = 0

    private typealias TaskForPidFn = @convention(c) (mach_port_t, Int32, UnsafeMutablePointer<mach_port_t>) -> Int32

    private static let taskForPidSymbol: TaskForPidFn? = {
        guard let handle = dlopen(nil, RTLD_NOW) else { return nil }
        guard let sym = dlsym(handle, "task_for_pid") else { return nil }
        return unsafeBitCast(sym, to: TaskForPidFn.self)
    }()

    init() {
        probe()
    }

    func probe() {
        diagnostics.removeAll()
        textBase = nil

        guard let fn = KATaskBackend.taskForPidSymbol else {
            isAvailable = false
            limitation = "Không gọi được task_for_pid trên nền tảng này (symbol không lộ ra)."
            diagnostics.append("dlsym(task_for_pid) = nil")
            return
        }

        var p: mach_port_t = 0
        let kr = fn(mach_task_self_, 0, &p)
        diagnostics.append("task_for_pid(mach_task_self, pid 0) → kern_return_t = \(kr)")

        guard kr == KERN_SUCCESS, p != 0 else {
            isAvailable = false
            port = 0
            limitation = "iOS chặn lấy task port của kernel_task (kern_return_t \(kr)). "
                + "Không có port thì không có đường đọc RAM kernel bằng code người dùng thường."
            return
        }

        port = p
        isAvailable = true
        textBase = locateKernelText()
        if let base = textBase {
            diagnostics.append(String(format: "region __TEXT đầu tiên có EXEC: 0x%llx", base))
            limitation = "Có task port — đọc được RAM kernel. Kiểm tra KASLR bên dưới để biết địa chỉ có đúng base không."
        } else {
            diagnostics.append("Có port nhưng không tìm thấy region EXEC nào trong dải kernel.")
            limitation = "Có task port nhưng không xác định được __TEXT — có thể đang ở không gian địa chỉ khác."
        }
    }

    /// Đi qua bảng region của kernel_task, lấy region EXEC đầu tiên nằm trong dải kernel.
    private func locateKernelText() -> UInt64? {
        var addr: mach_vm_address_t = 0
        for _ in 0 ..< 8192 {
            var size: mach_vm_size_t = 0
            var info = vm_region_basic_info_data_64_t()
            var count = mach_msg_type_number_t(MemoryLayout<vm_region_basic_info_data_64_t>.size / MemoryLayout<integer_t>.size)
            var objectName: mach_port_t = 0

            let kr: kern_return_t = withUnsafeMutablePointer(to: &info) { ptr -> kern_return_t in
                ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                    mach_vm_region(port,
                                   &addr,
                                   &size,
                                   VM_REGION_BASIC_INFO_64,
                                   intPtr,
                                   &count,
                                   &objectName)
                }
            }

            if kr != KERN_SUCCESS { return nil }
            if size == 0 { return nil }

            if (info.protection & VM_PROT_EXECUTE) != 0, addr >= 0xffff000000000000 {
                return UInt64(addr)
            }

            let next = addr &+ mach_vm_address_t(size)
            if next <= addr { return nil }
            addr = next
        }
        return nil
    }

    func read(_ address: UInt64, size: Int) -> Data? {
        guard isAvailable, port != 0, size > 0, size <= 8 * 1024 * 1024 else { return nil }

        var buffer = [UInt8](repeating: 0, count: size)
        var outSize: mach_vm_size_t = 0

        let kr: kern_return_t = buffer.withUnsafeMutableBytes { raw -> kern_return_t in
            guard let base = raw.baseAddress else { return kern_return_t(KERN_FAILURE) }
            let dst = mach_vm_address_t(UInt64(UInt(bitPattern: UnsafeRawPointer(base))))
            return mach_vm_read_overwrite(port,
                                          mach_vm_address_t(address),
                                          mach_vm_size_t(size),
                                          dst,
                                          &outSize)
        }

        guard kr == KERN_SUCCESS, outSize == mach_vm_size_t(size) else { return nil }
        return Data(buffer)
    }
}

// MARK: - Một đoạn trong ảnh kernel

struct KASegment {
    var name: String
    var vmaddr: UInt64
    var vmsize: UInt64
    var fileoff: UInt64
    var filesize: UInt64
}

// MARK: - Backend 2: kernelcache (ảnh tĩnh, byte thật)

/// Đọc thẳng từ tệp kernelcache người dùng chọn. Mọi byte trả về là byte
/// thật trong tệp — nhưng đây KHÔNG phải RAM đang chạy.
final class KAStaticBackend: KAReadBackend {

    let kind: KABackendKind = .staticImage
    let isLive = false

    private(set) var label: String
    private(set) var isAvailable = false
    private(set) var limitation = ""
    private(set) var diagnostics: [String] = []
    private(set) var textBase: UInt64?
    private(set) var segments: [KASegment] = []
    var byteCount: Int { image?.count ?? 0 }

    private var image: Data?

    init?(url: URL) {
        label = "kernelcache · \(url.lastPathComponent)"

        guard let raw = try? Data(contentsOf: url, options: .alwaysMapped), raw.count > 64 else {
            limitation = "Không đọc được tệp (hoặc tệp quá nhỏ)."
            return nil
        }

        let bytes = [UInt8](raw)
        guard let off = KAStaticBackend.locateMachO(bytes) else {
            limitation = "Không tìm thấy Mach-O 64 bên trong tệp. "
                + "Bản nén kiểu mới (LZFSE/complzss chưa bóc) thì app báo thẳng là không bóc được, không đoán."
            diagnostics.append("scan \(bytes.count) byte · không thấy magic CF FA ED FE hợp lệ")
            return nil
        }

        diagnostics.append("Mach-O 64 tại offset 0x" + String(off, radix: 16))

        let slice = Array(bytes[off...])
        guard let segs = KAStaticBackend.parseSegments(slice) else {
            limitation = "Mach-O hợp lệ nhưng không đọc được bảng segment."
            return nil
        }

        segments = segs
        image = Data(slice)
        isAvailable = !segs.isEmpty

        if let text = segs.first(where: { $0.name == "__TEXT" }) ?? segs.first {
            textBase = text.vmaddr
        }

        diagnostics.append("\(segs.count) segment · \(segs.filter { $0.filesize > 0 }.count) có dữ liệu trong tệp")
        limitation = "Ảnh tĩnh: byte thật của kernelcache, không phải RAM. "
            + "Đọc được cấu trúc và hằng số, KHÔNG thấy giá trị biến đổi lúc chạy."
    }

    // MARK: Tìm Mach-O trong tệp (bỏ qua vỏ IMG4 / IM4P)

    private static func locateMachO(_ bytes: [UInt8]) -> Int? {
        guard bytes.count > 4096 else { return nil }
        var off = 0
        let limit = bytes.count - 32

        while off <= limit {
            if bytes[off] == 0xCF, bytes[off + 1] == 0xFA,
               bytes[off + 2] == 0xED, bytes[off + 3] == 0xFE {

                let ncmds = u32(bytes, off + 16)
                let sizeofcmds = u32(bytes, off + 20)

                if ncmds > 0, ncmds < 4096,
                   sizeofcmds > 0, sizeofcmds < 8_000_000,
                   off + 32 + Int(sizeofcmds) <= bytes.count {
                    return off
                }
            }
            off += 4
        }
        return nil
    }

    private static func u32(_ b: [UInt8], _ o: Int) -> UInt32 {
        guard o >= 0, o + 4 <= b.count else { return 0 }
        return UInt32(b[o])
            | (UInt32(b[o + 1]) << 8)
            | (UInt32(b[o + 2]) << 16)
            | (UInt32(b[o + 3]) << 24)
    }

    private static func u64(_ b: [UInt8], _ o: Int) -> UInt64 {
        guard o >= 0, o + 8 <= b.count else { return 0 }
        var v: UInt64 = 0
        for i in 0 ..< 8 { v |= UInt64(b[o + i]) << (8 * UInt64(i)) }
        return v
    }

    private static func cstr16(_ b: [UInt8], _ o: Int) -> String {
        guard o >= 0, o + 16 <= b.count else { return "" }
        var out: [UInt8] = []
        for i in 0 ..< 16 {
            let c = b[o + i]
            if c == 0 { break }
            out.append(c)
        }
        return String(bytes: out, encoding: .utf8) ?? ""
    }

    private static func parseSegments(_ b: [UInt8]) -> [KASegment]? {
        guard b.count > 32 else { return nil }
        let ncmds = Int(u32(b, 16))
        guard ncmds > 0, ncmds < 4096 else { return nil }

        var out: [KASegment] = []
        var cursor = 32

        for _ in 0 ..< ncmds {
            guard cursor + 8 <= b.count else { break }
            let cmd = u32(b, cursor)
            let size = Int(u32(b, cursor + 4))
            guard size >= 8, cursor + size <= b.count else { break }

            // LC_SEGMENT_64 = 0x19
            if cmd == 0x19, size >= 72 {
                let name = cstr16(b, cursor + 8)
                let vmaddr = u64(b, cursor + 24)
                let vmsize = u64(b, cursor + 32)
                let fileoff = u64(b, cursor + 40)
                let filesize = u64(b, cursor + 48)
                out.append(KASegment(name: name,
                                     vmaddr: vmaddr,
                                     vmsize: vmsize,
                                     fileoff: fileoff,
                                     filesize: filesize))
            }
            cursor += size
        }
        return out.isEmpty ? nil : out
    }

    // MARK: Đọc theo địa chỉ ảo

    func read(_ address: UInt64, size: Int) -> Data? {
        guard isAvailable, let img = image, size > 0 else { return nil }

        guard let seg = segments.first(where: { address >= $0.vmaddr && address < $0.vmaddr &+ $0.vmsize }) else {
            return nil
        }

        let delta = address - seg.vmaddr
        guard delta &+ UInt64(size) <= seg.filesize else { return nil }

        let start = Int(seg.fileoff &+ delta)
        guard start >= 0, start + size <= img.count else { return nil }

        return img.subdata(in: start ..< (start + size))
    }
}

// MARK: - KASLR: kiểm tra toán

struct KASlideReport {
    var base: UInt64
    var slide: UInt64
    var slideAligned: Bool
    var baseAligned: Bool
    var baseInKernelRange: Bool
    var matchesKnownBase: Bool
    var matchedAnchor: UInt64?
    var level: Level
    var notes: [String]

    var isValid: Bool {
        slideAligned && baseAligned && baseInKernelRange && matchesKnownBase
    }

    var baseHex: String { String(format: "0x%llx", base) }
    var slideHex: String { String(format: "0x%llx", slide) }
}

/// KASLR trên arm64 iOS: slide là bội số của 2 MB (0x200000), base phải
/// rơi vào dải kernel và base − slide phải trùng một text base chuẩn.
enum KASlideMath {

    /// Các __TEXT base chuẩn của kernel arm64 (trước khi cộng slide).
    static let anchors: [UInt64] = [
        0xfffffe0007004000,   // arm64e, T1SZ = 17 (iOS 14+ phần lớn thiết bị)
        0xfffffff007004000    // arm64 / cấu hình cũ
    ]

    static let slideGranule: UInt64 = 0x200000
    static let pageSize: UInt64 = 0x4000

    /// Dải địa chỉ hợp lệ cho kernel trên arm64.
    static let lo: UInt64 = 0xfffffe0000000000
    static let hi: UInt64 = 0xffffff8000000000

    static func verify(base: UInt64, slide: UInt64) -> KASlideReport {
        var notes: [String] = []

        let slideAligned = (slide % slideGranule) == 0
        if slideAligned {
            notes.append("slide chia hết cho 0x200000 — đúng hạt KASLR arm64.")
        } else {
            let rem = slide % slideGranule
            notes.append(String(format: "slide KHÔNG chia hết cho 0x200000 (dư 0x%llx). "
                                + "KASLR arm64 đi theo bước 2 MB, nên con số này không thể là slide thật.", rem))
        }

        let baseAligned = (base % pageSize) == 0
        if !baseAligned {
            notes.append("base không phải bội số 0x4000 — không thể là địa chỉ trang.")
        }

        let inRange = base >= lo && base < hi
        if !inRange {
            notes.append("base nằm ngoài dải kernel (0xfffffe0000000000 … 0xffffff8000000000).")
        }

        var matched: UInt64? = nil
        if base >= slide {
            let pre = base - slide
            matched = anchors.first(where: { $0 == pre })
            if let m = matched {
                notes.append(String(format: "base − slide = 0x%llx — trùng text base chuẩn. Hai số khớp nhau.", m))
            } else {
                notes.append(String(format: "base − slide = 0x%llx — không trùng text base chuẩn nào đã biết.", pre))
            }
        } else {
            notes.append("base nhỏ hơn slide — phép trừ vô nghĩa, hai số không cùng một lần boot.")
        }

        let level: Level
        if slideAligned && baseAligned && inRange && matched != nil {
            level = .ok
        } else if inRange && baseAligned {
            level = .warn
        } else {
            level = .bad
        }

        return KASlideReport(base: base,
                             slide: slide,
                             slideAligned: slideAligned,
                             baseAligned: baseAligned,
                             baseInKernelRange: inRange,
                             matchesKnownBase: matched != nil,
                             matchedAnchor: matched,
                             level: level,
                             notes: notes)
    }

    /// Suy slide từ base quan sát được (khi chỉ có một trong hai con số).
    static func slide(fromBase base: UInt64) -> UInt64? {
        guard base >= anchors[0] else { return nil }
        return base - anchors[0]
    }
}

// MARK: - Kiểm tra log exploit được gửi tới

struct KAClaim {
    var raw: String = ""
    var cve: String?
    var device: String?
    var ios: String?
    var build: String?
    var base: UInt64?
    var slide: UInt64?
    var claimsArbitraryRead: Bool = false
}

enum KAClaimVerdict: String {
    case consistent
    case suspicious
    case contradictory
    case unverifiable

    var title: String {
        switch self {
        case .consistent:     return "KHỚP VỀ MẶT TOÁN"
        case .suspicious:     return "CÓ DẤU HIỆU BỊA"
        case .contradictory:  return "MÂU THUẪN — KHÔNG THỂ ĐÚNG"
        case .unverifiable:   return "KHÔNG ĐỦ DỮ LIỆU ĐỂ KIỂM"
        }
    }

    var level: Level {
        switch self {
        case .consistent:     return .ok
        case .suspicious:     return .warn
        case .contradictory:  return .bad
        case .unverifiable:   return .idle
        }
    }
}

struct KAClaimReport {
    var verdict: KAClaimVerdict
    var headline: String
    var findings: [String]
    var slideReport: KASlideReport?
    var machineMatches: String?

    static func empty(_ msg: String) -> KAClaimReport {
        KAClaimReport(verdict: .unverifiable, headline: msg, findings: [], slideReport: nil, machineMatches: nil)
    }
}

enum KAClaimVerifier {

    static func parse(_ text: String) -> KAClaim {
        var c = KAClaim()
        c.raw = text.trimmingCharacters(in: .whitespacesAndNewlines)

        c.cve = firstMatch(in: text, pattern: #"CVE-\d{4}-\d{4,7}"#)

        if let m = firstMatch(in: text, pattern: #"(?i)slide\s*=\s*(0x[0-9a-f]{4,16})"#) {
            c.slide = UInt64(m.dropFirst(2), radix: 16)
        }

        if let m = firstMatch(in: text, pattern: #"(?i)(?:base|địa chỉ cơ sở|kernel\s*base|text\s*base)\s*[=:→]?\s*(0x[0-9a-f]{8,16})"#) {
            c.base = UInt64(m.dropFirst(2), radix: 16)
        }

        if c.base == nil {
            // Dòng kiểu "Địa chỉ cơ sở kernel: 0xfffffe..."
            if let m = firstMatch(in: text, pattern: #"(?i)cơ sở[^\n]{0,24}(0x[0-9a-f]{8,16})"#) {
                c.base = UInt64(m.dropFirst(2), radix: 16)
            }
        }

        c.device = firstMatch(in: text, pattern: #"\(((?:iPhone|iPad|iPod)\d+,\d+)\)"#)
            ?? firstMatch(in: text, pattern: #"\b((?:iPhone|iPad|iPod)\d+,\d+)\b"#)

        c.ios = firstMatch(in: text, pattern: #"(?i)iOS\s*([0-9]{1,2}(?:\.[0-9]{1,2}){0,2})"#)

        c.build = firstMatch(in: text, pattern: #"\(([0-9]{2}[A-Z][0-9]{2,4}[a-z]?)\)"#)

        let lower = text.lowercased()
        c.claimsArbitraryRead = lower.contains("đọc dữ liệu tùy ý")
            || lower.contains("arbitrary read")
            || lower.contains("đã xác nhận")
            || lower.contains("confirmed")

        return c
    }

    /// Kiểm tra một cách trung thực: chỉ những gì toán học cho phép kết luận.
    static func verify(_ c: KAClaim) -> KAClaimReport {
        var findings: [String] = []

        guard c.base != nil || c.slide != nil else {
            return .empty("Không tìm thấy địa chỉ base hay slide nào trong nội dung dán vào.")
        }

        var slideReport: KASlideReport?
        var hardConflict = false
        var softConflict = false

        // 1) Nếu có cả hai -> kiểm tra chéo.
        if let base = c.base, let slide = c.slide {
            let r = KASlideMath.verify(base: base, slide: slide)
            slideReport = r
            findings.append(contentsOf: r.notes)
            if !r.slideAligned || !r.baseAligned || !r.baseInKernelRange { hardConflict = true }
            if !r.matchesKnownBase { softConflict = true }
        } else if let base = c.base {
            let inRange = base >= KASlideMath.lo && base < KASlideMath.hi
            let aligned = (base % KASlideMath.pageSize) == 0
            findings.append(String(format: "chỉ có base 0x%llx — %@ dải kernel, %@ bội số 0x4000.",
                                   base,
                                   inRange ? "nằm trong" : "NẰM NGOÀI",
                                   aligned ? "là" : "KHÔNG là"))
            if !inRange || !aligned { hardConflict = true }
        } else if let slide = c.slide {
            let aligned = (slide % KASlideMath.slideGranule) == 0
            findings.append(String(format: "chỉ có slide 0x%llx — %@ bội số 0x200000.",
                                   slide, aligned ? "là" : "KHÔNG là"))
            if !aligned { hardConflict = true }
        }

        // 2) CVE: chỉ kiểm tra hình thức, không khẳng định nội dung.
        if let cve = c.cve {
            let year = Int(cve.dropFirst(4).prefix(4)) ?? 0
            if year >= 1999 && year <= 2100 {
                findings.append("Mã CVE \(cve) đúng hình thức. App không có cơ sở dữ liệu CVE nên KHÔNG xác nhận được nội dung — muốn chắc thì tra trên cve.org / NVD.")
            } else {
                findings.append("Mã CVE \(cve) có năm vô lý.")
                hardConflict = true
            }
        } else {
            findings.append("Không có mã CVE trong nội dung — không đối chiếu được nguồn nào.")
        }

        // 3) Thiết bị / iOS khai báo so với máy đang chạy.
        var machineMatches: String?
        if let dev = c.device {
            let mine = DeviceProfile.machine
            if dev == mine {
                machineMatches = "Thiết bị khai báo (\(dev)) trùng máy đang chạy."
            } else {
                machineMatches = "Thiết bị khai báo (\(dev)) KHÁC máy đang chạy (\(mine)). Log của máy khác thì không dùng để kết luận cho máy này."
            }
            findings.append(machineMatches!)
        }

        if let os = c.ios {
            let mine = UIDevice.current.systemVersion
            if os == mine {
                findings.append("iOS khai báo (\(os)) trùng máy đang chạy.")
            } else {
                findings.append("iOS khai báo (\(os)) khác máy đang chạy.")
            }
        }

        // 4) Kết luận
        let verdict: KAClaimVerdict
        if hardConflict {
            verdict = .contradictory
        } else if softConflict {
            verdict = .suspicious
        } else if c.claimsArbitraryRead && (c.base != nil && c.slide != nil) {
            verdict = .consistent
        } else {
            verdict = .unverifiable
        }

        let headline: String
        switch verdict {
        case .contradictory:
            headline = "Các con số trong log tự đánh nhau — không thể là kết quả đọc kernel thật."
        case .suspicious:
            headline = "Không mâu thuẫn rõ ràng, nhưng có chỗ không khớp chuẩn KASLR."
        case .consistent:
            headline = "Toán học khớp: base và slide nhất quán với KASLR arm64. "
                + "Lưu ý: khớp toán KHÔNG có nghĩa là đã đọc được gì — vẫn cần primitive thật."
        case .unverifiable:
            headline = "Không đủ dữ liệu để kết luận — không suy diễn thêm."
        }

        return KAClaimReport(verdict: verdict,
                             headline: headline,
                             findings: findings,
                             slideReport: slideReport,
                             machineMatches: machineMatches)
    }

    // MARK: Regex nhỏ, không thư viện ngoài

    private static func firstMatch(in text: String, pattern: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        if m.numberOfRanges > 1 {
            let r = m.range(at: 1)
            if r.location != NSNotFound { return ns.substring(with: r) }
        }
        let r = m.range(at: 0)
        if r.location == NSNotFound { return nil }
        return ns.substring(with: r)
    }
}

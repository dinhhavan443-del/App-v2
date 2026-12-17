//
//  KernelAutoEngine.swift
//  PEDINHIOS AIMLOCK
//
//  AUTO KERNEL — dò kernel tự động trên máy KHÔNG cần jailbreak.
//
//  Ý tưởng: người dùng bấm một nút, app tự đi qua 9 bước và tự chọn đường
//  nào dùng được thật trên đúng máy này:
//
//    1. Nhận diện máy            (machine id, iOS, build, arch, SoC)
//    2. Đo môi trường            (sandbox, task_for_pid, kernel R/W, TrollStore, dấu JB)
//    3. Thử đọc RAM kernel       (kernel_task → đọc thử 64 byte + kiểm magic Mach-O)
//    4. Tự quét kernelcache      (Documents, thư mục chia sẻ, đường JB, cả .ipsw/.zip)
//    5. Bóc Mach-O + symbol      (parser thật, đọc từ tệp)
//    6. Tính KASLR               (base → slide, kiểm bằng toán arm64)
//    7. Dò bản IPSW đúng máy     (chỉ để chỉ đúng tệp cần tải, không tự tải 7 GB)
//    8. Kết luận                 (LIVE / STATIC / KHÔNG — kèm bằng chứng từng bước)
//
//  Nguyên tắc: mỗi bước ghi lại kết quả ĐO ĐƯỢC. Không có bước nào tự suy ra
//  "thành công". Không có chữ "đã kết nối" nào trong file này.
//

import Foundation
import UIKit
import Darwin

// MARK: - Trạng thái một bước

enum AutoStepState: String {
    case waiting
    case running
    case ok
    case warn
    case fail
    case skip

    var text: String {
        switch self {
        case .waiting: return "CHỜ"
        case .running: return "ĐANG CHẠY"
        case .ok:      return "XONG"
        case .warn:    return "MỘT PHẦN"
        case .fail:    return "KHÔNG ĐƯỢC"
        case .skip:    return "BỎ QUA"
        }
    }

    var level: Level {
        switch self {
        case .waiting, .skip: return .idle
        case .running:        return .warn
        case .ok:             return .ok
        case .warn:           return .warn
        case .fail:           return .bad
        }
    }

    var glyph: String {
        switch self {
        case .waiting: return "○"
        case .running: return "◐"
        case .ok:      return "✓"
        case .warn:    return "!"
        case .fail:    return "×"
        case .skip:    return "–"
        }
    }
}

// MARK: - Kiểu đọc được

enum AutoMode: String {
    case live
    case staticImage
    case none

    var title: String {
        switch self {
        case .live:        return "LIVE · RAM KERNEL"
        case .staticImage: return "STATIC · ẢNH KERNELCACHE"
        case .none:        return "CHƯA ĐỌC ĐƯỢC"
        }
    }

    var level: Level {
        switch self {
        case .live:        return .ok
        case .staticImage: return .warn
        case .none:        return .idle
        }
    }

    var explain: String {
        switch self {
        case .live:
            return "Có task port của kernel_task và đã đọc được byte thật trong RAM. "
                + "Đây là mức cao nhất — đọc được giá trị biến đổi lúc chạy."
        case .staticImage:
            return "Đọc được byte thật của kernel từ tệp kernelcache của đúng build. "
                + "Dùng để lấy offset, hằng số, cấu trúc. KHÔNG thấy giá trị biến đổi lúc chạy — "
                + "muốn mức LIVE thì máy phải có môi trường đặc biệt (TrollStore/JB + exploit)."
        case .none:
            return "Chưa có đường nào đọc được trên máy này: không có task port, và chưa có tệp kernelcache "
                + "nào trên máy. Không phải app hỏng — thiếu một trong hai thứ đó thì không có gì để đọc."
        }
    }
}

// MARK: - Bước

struct AutoStep: Identifiable {
    let id: String
    let title: String
    var state: AutoStepState
    var detail: String
    var evidence: [String]
}

// MARK: - Tệp tìm thấy trên máy

struct KernelCandidate: Identifiable {
    let url: URL
    let bytes: Int
    let source: String
    let isArchive: Bool

    var id: String { url.path }
    var name: String { url.lastPathComponent }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

// MARK: - Gợi ý bản IPSW

struct FirmwareHint: Identifiable {
    let version: String
    let build: String
    let url: String
    let size: Int64

    var id: String { build + version }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}

// MARK: - Engine

@MainActor
final class KernelAutoEngine: ObservableObject {

    static let shared = KernelAutoEngine()

    @Published private(set) var steps: [AutoStep] = []
    @Published private(set) var mode: AutoMode = .none
    @Published private(set) var verdict: String = "Chưa dò. Bấm DÒ TỰ ĐỘNG."
    @Published private(set) var verdictLevel: Level = .idle
    @Published private(set) var liveProof: String = ""
    @Published private(set) var candidates: [KernelCandidate] = []
    @Published private(set) var imageReport: KernelImageReport?
    @Published private(set) var slides: [KASlideReport] = []
    @Published private(set) var firmware: FirmwareHint?
    @Published private(set) var fetchProgress: Double = 0
    @Published private(set) var fetchText: String = ""
    @Published private(set) var fetching = false
    @Published private(set) var running = false
    @Published private(set) var activeFile: String = "—"
    @Published private(set) var exported: URL?
    @Published private(set) var log: [String] = []
    @Published private(set) var lastRun: Date?
    @Published private(set) var pickSource: String = "tự quét"

    let build = KernelBuildInfo.current()

    private let fm = FileManager.default
    private var selected: URL?

    private init() {
        _ = kernelDir
        steps = KernelAutoEngine.template()
    }

    // MARK: Thư mục

    var kernelDir: URL {
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let d = docs.appendingPathComponent("PEDINHIOS/Kernel", isDirectory: true)
        if !fm.fileExists(atPath: d.path) {
            try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        }
        return d
    }

    var deviceLine: String {
        let rec = KernelSupportMatrix.device(build.machine)
        return "\(rec?.name ?? "Máy lạ") · iOS \(build.ios) · \(rec?.soc ?? DeviceProfile.chipFamily) · \(build.arch)"
    }

    var grade: PathGrade {
        KernelSupportMatrix.grade(device: KernelSupportMatrix.device(build.machine),
                                  ios: build.ios,
                                  build: build.build)
    }

    var lastRunText: String {
        guard let lastRun else { return "chưa chạy lần nào" }
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: lastRun)
    }

    // MARK: - Mẫu bước

    static func template() -> [AutoStep] {
        [
            AutoStep(id: "device",   title: "1 · Nhận diện máy",              state: .waiting, detail: "Chưa chạy.", evidence: []),
            AutoStep(id: "env",      title: "2 · Đo môi trường",              state: .waiting, detail: "Chưa chạy.", evidence: []),
            AutoStep(id: "live",     title: "3 · Thử đọc RAM kernel",         state: .waiting, detail: "Chưa chạy.", evidence: []),
            AutoStep(id: "scan",     title: "4 · Tự quét kernelcache",        state: .waiting, detail: "Chưa chạy.", evidence: []),
            AutoStep(id: "fetch",    title: "5 · Tự lấy kernelcache của máy",  state: .waiting, detail: "Chưa chạy.", evidence: []),
            AutoStep(id: "parse",    title: "6 · Bóc Mach-O + symbol",        state: .waiting, detail: "Chưa chạy.", evidence: []),
            AutoStep(id: "offsets",  title: "7 · Tự tạo bảng offset",         state: .waiting, detail: "Chưa chạy.", evidence: []),
            AutoStep(id: "slide",    title: "8 · Tính KASLR",                 state: .waiting, detail: "Chưa chạy.", evidence: []),
            AutoStep(id: "verdict",  title: "9 · Kết luận",                   state: .waiting, detail: "Chưa chạy.", evidence: [])
        ]
    }

    private func mark(_ id: String,
                      _ state: AutoStepState,
                      _ detail: String,
                      _ evidence: [String] = []) {
        guard let i = steps.firstIndex(where: { $0.id == id }) else { return }
        steps[i].state = state
        steps[i].detail = detail
        if !evidence.isEmpty { steps[i].evidence = evidence }
        log.append("[\(id)] \(detail)")
    }

    // MARK: - Chạy

    func run() {
        guard !running else { return }

        running = true
        exported = nil
        imageReport = nil
        slides = []
        liveProof = ""
        firmware = nil
        fetching = false
        fetchProgress = 0
        fetchText = ""
        mode = .none
        steps = KernelAutoEngine.template()
        verdict = "Đang dò…"
        verdictLevel = .warn
        log = []
        lastRun = Date()

        Task { await execute() }
    }

    private func execute() async {

        // ── 1. Máy ────────────────────────────────────────────────────────────

        mark("device", .running, "Đang đọc thông tin máy…")
        let rec = KernelSupportMatrix.device(build.machine)
        mark("device", .ok,
             "\(rec?.name ?? "Máy không có trong bảng") · iOS \(build.ios) · build \(build.build)",
             ["machine id: \(build.machine)",
              "SoC: \(rec?.soc ?? DeviceProfile.chipFamily) · \(build.arch)",
              "kern.osversion: \(build.build)",
              "kern.version: \(build.kernelVersion)",
              "màn hình: \(DeviceProfile.screenPoints) @ \(DeviceProfile.screenScale)",
              "tầng đường đi: \(grade.title) — \(grade.meaning)"])
        await Task.yield()

        // ── 2. Môi trường ─────────────────────────────────────────────────────

        mark("env", .running, "Đang đo quyền thật của môi trường…")
        let priv = KernelPrivileges.probe()
        var envEv: [String] = [
            "sandbox thoát được: \(priv.sandboxEscaped ? "CÓ" : "KHÔNG")",
            "task_for_pid: \(priv.taskForPid ? "CÓ" : "KHÔNG")",
            "kernel R/W: \(priv.kernelRW ? "CÓ" : "KHÔNG")",
            "TrollStore: \(priv.trollStore ? "CÓ" : "KHÔNG")",
            "dấu hiệu jailbreak: \(priv.jailbreakMarkers.isEmpty ? "không thấy" : priv.jailbreakMarkers.joined(separator: ", "))"
        ]
        if priv.kernelRW || priv.taskForPid {
            mark("env", .ok, "Môi trường có quyền đặc biệt — thử đường LIVE bên dưới.", envEv)
        } else {
            envEv.append("Không có primitive kernel. Đường LIVE sẽ bị iOS chặn ở bước sau — đó là kết quả thật, ghi lại nguyên văn.")
            mark("env", .warn, "Môi trường thường (không JB) — đường LIVE dự kiến bị chặn.", envEv)
        }
        await Task.yield()

        // ── 3. LIVE ───────────────────────────────────────────────────────────

        mark("live", .running, "Kiểm tra khả năng đọc RAM kernel theo quyền ứng dụng…")
        let live = KATaskBackend()
        var liveEv = live.diagnostics
        var liveBase: UInt64 = 0

        if live.isAvailable, let base = live.textBase {
            liveBase = base
            liveEv.append(String(format: "region __TEXT khả dụng: 0x%llx", base))

            if let head = live.read(base, size: 64) {
                let magic = KernelAutoEngine.le32(head, 0)
                liveEv.append("đọc 64 byte tại base → " + KernelAutoEngine.hexdump(head, limit: 24))
                if magic == 0xfeedfacf {
                    liveProof = String(format: "Đọc thật 64 byte tại 0x%llx — magic FE ED FA CF = Mach-O 64. ", base)
                        + "Byte đầu: " + KernelAutoEngine.hexdump(head, limit: 24)
                    mark("live", .ok, "ĐỌC ĐƯỢC RAM KERNEL — magic Mach-O xác nhận.", liveEv)
                } else {
                    liveEv.append(String(format: "magic đọc được = 0x%08x — không phải Mach-O 64.", magic))
                    mark("live", .warn, "Có port nhưng byte tại base không phải Mach-O — chưa chứng minh được.", liveEv)
                }
            } else {
                liveEv.append("mach_vm_read_overwrite trả về lỗi — không đọc được byte nào.")
                mark("live", .warn, "Có port nhưng đọc không ra byte — chưa tính là đọc được.", liveEv)
            }
        } else {
            liveEv.append(live.limitation)
            liveEv.append("Ứng dụng iOS thông thường không được cấp quyền đọc RAM kernel. Không có thao tác vượt sandbox hoặc truy cập bộ nhớ kernel được thực hiện.")
            mark("live", .fail, "iOS chặn — không có task port của kernel_task.", liveEv)
        }
        await Task.yield()

        // ── 4. Quét tệp ───────────────────────────────────────────────────────

        mark("scan", .running, "Đang quét máy tìm kernelcache / IPSW…")
        let found = scanCandidates()
        candidates = found

        if found.isEmpty {
            mark("scan", .warn,
                 "Không thấy kernelcache / .ipsw nào trên máy.",
                 ["đã quét: Documents (sâu 5), PEDINHIOS/Kernel, Inbox, đường JB nếu có",
                  "→ Cần đưa tệp vào: bấm CHỌN TỆP, chọn kernelcache hoặc .ipsw"])
        } else {
            let kernels = found.filter { !$0.isArchive }
            mark("scan", .ok,
                 "Thấy \(found.count) tệp ứng viên (\(kernels.count) kernelcache, \(found.count - kernels.count) gói nén).",
                 found.prefix(8).map { "\($0.name) · \($0.sizeText) · \($0.source)" })
        }
        await Task.yield()

        // ── 5. Tự lấy kernelcache của đúng máy (không cần jailbreak) ─────────

        var pick = preferredCandidate(from: found)

        if pick == nil {
            mark("fetch", .running, "Máy chưa có kernelcache — đang tự lấy bản đúng build \(build.build) từ kho firmware của Apple…")
            fetching = true
            fetchProgress = 0
            fetchText = "đang hỏi danh sách firmware của \(build.machine)…"
            await Task.yield()

            if let hint = await fetchFirmware() {
                firmware = hint
                if hint.build.caseInsensitiveCompare(build.build) == .orderedSame {
                    let fetcher = KernelFetcher(kernelDir: kernelDir)
                    let box = FetchProgressBox()
                    let poller = Task { @MainActor in
                        while !Task.isCancelled {
                            self.fetchProgress = box.value
                            let t = box.text
                            if !t.isEmpty { self.fetchText = t }
                            try? await Task.sleep(nanoseconds: 200_000_000)
                        }
                    }
                    let res = await fetcher.fetch(firmware: hint) { p, t in box.set(p, t) }
                    poller.cancel()
                    switch res {
                    case .success(let url):
                        let bytes = ((try? fm.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
                        pick = KernelCandidate(url: url, bytes: bytes, source: "tải từ Apple · build \(hint.build)", isArchive: false)
                        mark("fetch", .ok,
                             "Đã tự lấy kernelcache đúng build \(hint.build) · \(hint.version).",
                             ["nguồn: IPSW chính thức của Apple (\(URL(string: hint.url)?.lastPathComponent ?? "—"))",
                              "chỉ tải đúng mục kernelcache bằng Range — không tải cả gói \(hint.sizeText)",
                              "lưu tại Documents/PEDINHIOS/Kernel/\(url.lastPathComponent) · \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))",
                              "không cần jailbreak cho bước này: đây là tệp công khai của Apple"])
                    case .failure(let err):
                        mark("fetch", .fail,
                             "Không tự lấy được kernelcache: \(err.errorDescription ?? "lỗi không rõ")",
                             ["vẫn dùng được đường khác: bấm CHỌN TỆP và đưa kernelcache/.ipsw vào",
                              "hoặc dùng 4 đường ngoại tuyến ở menu IPA LAB (sửa IPA · nhúng dylib · tự ký)"])
                    }
                } else {
                    mark("fetch", .warn,
                         "Apple chỉ còn bản \(hint.version) (build \(hint.build)) — khác build máy (\(build.build)).",
                         ["tải bản khác build sẽ ra offset sai, nên app không tải.",
                          "muốn có đúng build: đưa kernelcache đúng build vào bằng CHỌN TỆP"])
                }
            } else {
                mark("fetch", .warn,
                     "Không hỏi được danh sách firmware (mạng hoặc mã máy không có trong API).",
                     ["không chặn đường đọc tệp — bấm CHỌN TỆP để đưa kernelcache vào"])
            }

            fetching = false
            fetchText = ""
        } else {
            mark("fetch", .skip,
                 "Máy đã có kernelcache sẵn — không cần tải.",
                 [pick.map { "\($0.name) · \($0.sizeText) · \($0.source)" } ?? ""])
        }
        await Task.yield()

        // ── 6. Bóc Mach-O ─────────────────────────────────────────────────────

        var staticBase: UInt64 = 0

        if let pick = pick {
            mark("parse", .running, "Đang mở \(pick.name)…")

            var target = pick.url
            if pick.isArchive {
                if let extracted = extractFromArchive(pick.url) {
                    target = extracted
                    mark("parse", .running, "Đã bóc kernelcache ra khỏi gói nén: \(extracted.lastPathComponent)")
                } else {
                    mark("parse", .fail,
                         "Gói \(pick.name) không chứa kernelcache đọc được.",
                         ["đã liệt kê mục trong ZIP và tìm tên chứa \"kernelcache\" — không có hoặc không giải nén được"])
                }
            }

            if !pick.isArchive || target.path != pick.url.path {
                activeFile = target.lastPathComponent

                let keys = OffsetCore.shared.manifest?.symbolKeys ?? KernelAutoEngine.fallbackKeys
                let url = target
                let rep: KernelImageReport? = await Task.detached(priority: .userInitiated) {
                    KernelImageParser.analyze(url: url, keys: keys)
                }.value

                if let rep {
                    imageReport = rep
                    if rep.ok {
                        staticBase = rep.textVMBase
                        var ev: [String] = [
                            "tệp: \(rep.fileName) · \(ByteCountFormatter.string(fromByteCount: Int64(rep.payloadBytes), countStyle: .file))",
                            "vỏ: \(rep.container)\(rep.decompressed ? " · đã giải nén" : "")",
                            "kiến trúc: \(rep.arch) · \(rep.segmentCount) segment · \(rep.sectionCount) section",
                            "symbol: \(rep.symbolCount)\(rep.hasSymtab ? " (có symtab)" : " (không có symtab)")",
                            "text base: \(rep.textBaseHex)"
                        ]
                        if !rep.hits.isEmpty {
                            ev.append("khớp \(rep.hits.count) khoá offset cần dùng")
                        }
                        ev.append(contentsOf: rep.warnings)
                        mark("parse", .ok, "Bóc được Mach-O thật: \(rep.segmentCount) segment, \(rep.symbolCount) symbol.", ev)
                    } else {
                        mark("parse", .fail,
                             "Không bóc được: \(rep.note.isEmpty ? "tệp không phải Mach-O kernelcache đọc được" : rep.note)",
                             ["tệp: \(rep.fileName) · \(ByteCountFormatter.string(fromByteCount: Int64(rep.payloadBytes), countStyle: .file))"])
                    }
                } else {
                    mark("parse", .fail, "Không mở được tệp.", [target.path])
                }
            }
        } else {
            mark("parse", .skip, "Không có tệp nào để bóc — bỏ qua.", [])
        }
        await Task.yield()

        // ── 6. Bảng offset ────────────────────────────────────────────────────
        //
        // Đọc được Mach-O + symbol table thì ghi thẳng số thật vào bảng offset của
        // đúng build này — nút AIMLOCK và màn KERNEL / OFFSET dùng ngay, không phải
        // nhập tay. Không có symbol thì KHÔNG ghi gì (không bịa số).

        if let rep = imageReport, rep.ok, !rep.hits.isEmpty {
            mark("offsets", .running, "Đang ghi \(rep.hits.count) offset đọc được vào bảng của build \(build.build)…")
            let res = OffsetCore.shared.adopt(report: rep)
            if res.0 {
                mark("offsets", .ok, res.1,
                     ["bảng này dùng ngay ở KERNEL / OFFSET và cho nút AIMLOCK của đúng build \(build.build)",
                      "mỗi giá trị là offset so với __TEXT — không phải địa chỉ tuyệt đối"])
            } else {
                mark("offsets", .warn, res.1, [])
            }
        } else if let rep = imageReport, rep.ok {
            mark("offsets", .warn,
                 "Bóc được Mach-O nhưng kernelcache này không có symbol table — không có số nào để ghi.",
                 ["kernelcache đã strip symbol: cần bảng offset lấy từ nguồn đúng build, app không điền số đoán",
                  "libxpf giải mã lúc chạy từ kernelcache; nếu bạn có bảng JSON thì nhập ở KERNEL / OFFSET"])
        } else {
            mark("offsets", .skip, "Chưa có ảnh kernel hợp lệ — chưa có gì để ghi.", [])
        }
        await Task.yield()

        // ── 7. KASLR ──────────────────────────────────────────────────────────

        let baseForSlide = liveBase > 0 ? liveBase : staticBase

        if baseForSlide == 0 {
            mark("slide", .skip, "Chưa có text base (không LIVE, không có ảnh kernel) — không tính được slide.", [])
        } else {
            mark("slide", .running, "Đang suy slide từ text base…")
            var out: [KASlideReport] = []
            for a in KASlideMath.anchors where baseForSlide >= a {
                let r = KASlideMath.verify(base: baseForSlide, slide: baseForSlide - a)
                out.append(r)
            }
            slides = out

            if let ok = out.first(where: { $0.isValid }) {
                mark("slide", .ok,
                     "Slide khớp toán: \(ok.slideHex) trên base \(ok.baseHex).",
                     ok.notes)
            } else if let any = out.first {
                mark("slide", .warn,
                     "Có base nhưng slide không khớp anchor chuẩn — ghi nhận, không kết luận.",
                     any.notes)
            } else {
                mark("slide", .warn,
                     "Base \(String(format: "0x%llx", baseForSlide)) nhỏ hơn mọi anchor — không phải dải kernel chuẩn.",
                     ["anchor: " + KASlideMath.anchors.map { String(format: "0x%llx", $0) }.joined(separator: ", ")])
            }
        }
        await Task.yield()

        // ── 8. (đã gộp vào bước 5) ────────────────────────────────────────────
        await Task.yield()

        // ── 9. Kết luận ───────────────────────────────────────────────────────

        let liveOK = steps.first(where: { $0.id == "live" })?.state == .ok
        let staticOK = steps.first(where: { $0.id == "parse" })?.state == .ok

        if liveOK {
            mode = .live
            verdict = "ĐỌC ĐƯỢC RAM KERNEL — có bằng chứng byte."
            verdictLevel = .ok
            mark("verdict", .ok,
                 "Mức LIVE: đọc được RAM kernel thật.",
                 [liveProof])
        } else if staticOK {
            mode = .staticImage
            verdict = "ĐỌC ĐƯỢC ẢNH KERNEL TĨNH — byte thật từ tệp, không phải RAM."
            verdictLevel = .warn
            var ev = ["tệp: \(activeFile)"]
            if let r = imageReport {
                ev.append("container: \(r.container) · arch \(r.arch)")
                ev.append("\(r.segmentCount) segment · \(r.symbolCount) symbol · \(r.hits.count) khoá khớp")
            }
            if let s = slides.first(where: { $0.isValid }) {
                ev.append("slide hợp lệ: \(s.slideHex)")
            }
            if let t = OffsetCore.shared.activeTable {
                let cov = OffsetCore.shared.coverage(of: t)
                ev.append("bảng offset: \(t.name) · \(cov.text)")
            }
            ev.append("Không LIVE vì: \(steps.first(where: { $0.id == "live" })?.detail ?? "—")")
            mark("verdict", .warn, "Mức STATIC: offset lấy được thật, nhưng không phải RAM đang chạy.", ev)
        } else {
            mode = .none
            verdict = "CHƯA ĐỌC ĐƯỢC — thiếu 1 trong 2 thứ cần thiết."
            verdictLevel = .idle
            mark("verdict", .fail,
                 "Không có task port, và không có kernelcache đọc được.",
                 ["cần: kernelcache đúng build (bấm CHỌN TỆP) — hoặc môi trường có kernel R/W",
                  "đường ngoại tuyến vẫn dùng được: sửa IPA · nhúng dylib · tự ký (menu IPA LAB)"])
        }

        running = false
        _ = exportReport()
    }

    // MARK: - Chọn tệp thủ công

    func attach(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        do {
            let attrs = try fm.attributesOfItem(atPath: url.path)
            let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
            guard size > 20000 else {
                pickSource = "tệp quá nhỏ (\(size) byte) — không phải kernelcache"
                return
            }
            selected = url
            pickSource = "bạn chọn · \(url.lastPathComponent) · \(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))"
            activeFile = url.lastPathComponent
            run()
        } catch {
            pickSource = "không mở được tệp: \(error.localizedDescription)"
        }
    }

    func clearSelection() {
        selected = nil
        pickSource = "tự quét"
    }

    // MARK: - Quét

    private func scanCandidates() -> [KernelCandidate] {
        var out: [KernelCandidate] = []
        var seen = Set<String>()

        var roots: [(URL, Int, String)] = []
        if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            roots.append((docs, 5, "Documents"))
            roots.append((docs.appendingPathComponent("PEDINHIOS", isDirectory: true), 5, "PEDINHIOS"))
            roots.append((docs.appendingPathComponent("Inbox", isDirectory: true), 2, "Inbox"))
        }
        // Máy không JB: chỉ đọc được trong hộp của app + tệp bạn tự đưa vào Files.
        roots.append((URL(fileURLWithPath: "/var/mobile/Media/Downloads"), 3, "Media/Downloads"))
        roots.append((URL(fileURLWithPath: "/var/mobile/Library/Mobile Documents/com~apple~CloudDocs"), 2, "iCloud Drive"))
        roots.append((URL(fileURLWithPath: "/var/jb/System/Library/Caches/com.apple.kernelcaches"), 1, "đường JB"))
        roots.append((URL(fileURLWithPath: "/System/Library/Caches/com.apple.kernelcaches"), 2, "hệ thống"))

        for (root, depth, tag) in roots {
            walk(root, depth: depth, tag: tag, out: &out, seen: &seen)
        }

        out.sort { $0.bytes > $1.bytes }
        return out
    }

    private func walk(_ dir: URL,
                      depth: Int,
                      tag: String,
                      out: inout [KernelCandidate],
                      seen: inout Set<String>) {
        guard depth >= 0 else { return }

        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else { return }
        guard let items = try? fm.contentsOfDirectory(at: dir,
                                                      includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .isSymbolicLinkKey],
                                                      options: [.skipsHiddenFiles]) else { return }

        for item in items {
            let vals = try? item.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .isSymbolicLinkKey])
            if vals?.isSymbolicLink == true { continue }

            if vals?.isDirectory == true {
                walk(item, depth: depth - 1, tag: tag, out: &out, seen: &seen)
                continue
            }

            let lower = item.lastPathComponent.lowercased()
            let isKernel = lower.contains("kernelcache") || lower.hasSuffix(".im4p") || lower.hasSuffix(".kc")
            let isArchive = lower.hasSuffix(".ipsw") || lower.hasSuffix(".zip")
            guard isKernel || isArchive else { continue }

            let size = vals?.fileSize ?? 0
            guard size > 20000 else { continue }
            guard !seen.contains(item.path) else { continue }
            seen.insert(item.path)

            out.append(KernelCandidate(url: item, bytes: size, source: tag, isArchive: isArchive))
        }
    }

    private func preferredCandidate(from list: [KernelCandidate]) -> KernelCandidate? {
        if let selected, let hit = list.first(where: { $0.url.path == selected.path }) {
            return hit
        }
        if let selected {
            // tệp chọn tay có thể nằm ngoài thư mục quét — vẫn nhận.
            let size = (try? fm.attributesOfItem(atPath: selected.path))?[.size] as? Int ?? 0
            let lower = selected.lastPathComponent.lowercased()
            let isArchive = lower.hasSuffix(".ipsw") || lower.hasSuffix(".zip")
            return KernelCandidate(url: selected, bytes: size, source: "bạn chọn", isArchive: isArchive)
        }

        let kernels = list.filter { !$0.isArchive }
        let stamp = build.build
        if let exact = kernels.first(where: { $0.name.lowercased().contains(stamp.lowercased()) }) {
            return exact
        }
        return kernels.first ?? list.first
    }

    // MARK: - Bóc từ gói nén

    private func extractFromArchive(_ url: URL) -> URL? {
        guard let zip = ZipArchive(url: url) else { return nil }

        var best: ZipEntry?
        for e in zip.entries where !e.isDirectory {
            let n = e.name.lowercased()
            guard n.contains("kernelcache") else { continue }
            guard !n.hasSuffix(".plist") else { continue }
            if let b = best {
                if e.uncompressedSize > b.uncompressedSize { best = e }
            } else {
                best = e
            }
        }

        guard let entry = best, entry.uncompressedSize > 20000 else { return nil }
        guard let data = try? zip.content(entry) else { return nil }

        let name = (entry.name as NSString).lastPathComponent
        let dest = kernelDir.appendingPathComponent("auto-" + name)
        guard (try? data.write(to: dest, options: .atomic)) != nil else { return nil }
        return dest
    }

    // MARK: - Firmware

    private func fetchFirmware() async -> FirmwareHint? {
        guard let url = URL(string: "https://api.ipsw.me/v4/device/\(build.machine)?type=ipsw") else { return nil }

        var req = URLRequest(url: url)
        req.timeoutInterval = 12

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let list = obj["firmwares"] as? [[String: Any]],
                  !list.isEmpty else { return nil }

            let match = list.first { ($0["buildid"] as? String) == build.build } ?? list.first
            guard let m = match,
                  let ver = m["version"] as? String,
                  let bid = m["buildid"] as? String,
                  let link = m["url"] as? String else { return nil }

            let size = (m["size"] as? NSNumber)?.int64Value ?? 0
            return FirmwareHint(version: ver, build: bid, url: link, size: size)
        } catch {
            return nil
        }
    }

    // MARK: - Xuất báo cáo

    @discardableResult
    func exportReport() -> URL? {
        var root: [String: Any] = [:]
        root["schema"] = 1
        root["app"] = "PEDINHIOS AIMLOCK"
        root["generated"] = ISO8601DateFormatter().string(from: Date())
        root["mode"] = mode.rawValue
        root["mode_text"] = mode.title
        root["verdict"] = verdict

        root["device"] = [
            "machine": build.machine,
            "name": KernelSupportMatrix.device(build.machine)?.name ?? "unknown",
            "soc": KernelSupportMatrix.device(build.machine)?.soc ?? "unknown",
            "arch": build.arch,
            "ios": build.ios,
            "build": build.build,
            "kernel_version": build.kernelVersion,
            "path_grade": grade.rawValue
        ] as [String: Any]

        root["steps"] = steps.map { s -> [String: Any] in
            [
                "id": s.id,
                "title": s.title,
                "state": s.state.rawValue,
                "detail": s.detail,
                "evidence": s.evidence
            ]
        }

        if !liveProof.isEmpty { root["live_proof"] = liveProof }

        if let r = imageReport {
            root["image"] = [
                "file": r.fileName,
                "container": r.container,
                "arch": r.arch,
                "segments": r.segmentCount,
                "sections": r.sectionCount,
                "symbols": r.symbolCount,
                "has_symtab": r.hasSymtab,
                "text_base": r.textBaseHex,
                "payload_bytes": r.payloadBytes,
                "image_bytes": r.imageBytes,
                "decompressed": r.decompressed,
                "hits": r.hits.prefix(64).map { h -> [String: Any] in
                    [
                        "key": h.key,
                        "symbol": h.symbol,
                        "address": String(format: "0x%llx", h.address),
                        "offset_from_text": String(format: "0x%llx", h.offsetFromText)
                    ]
                },
                "warnings": r.warnings
            ] as [String: Any]
        }

        root["kaslr"] = slides.map { s -> [String: Any] in
            [
                "base": s.baseHex,
                "slide": s.slideHex,
                "valid": s.isValid,
                "slide_aligned": s.slideAligned,
                "base_aligned": s.baseAligned,
                "in_kernel_range": s.baseInKernelRange,
                "matches_anchor": s.matchesKnownBase,
                "notes": s.notes
            ]
        }

        root["candidates"] = candidates.prefix(30).map { c -> [String: Any] in
            ["name": c.name, "bytes": c.bytes, "source": c.source, "archive": c.isArchive]
        }

        if let f = firmware {
            root["firmware"] = ["version": f.version, "build": f.build, "size": f.size, "file": URL(string: f.url)?.lastPathComponent ?? f.url]
        }

        root["limits"] = [
            "không có exploit nhúng sẵn",
            "không đọc RAM kernel nếu iOS không cấp task port",
            "ảnh kernelcache là byte thật nhưng không phải RAM đang chạy"
        ]

        guard JSONSerialization.isValidJSONObject(root),
              let data = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]) else {
            return nil
        }

        let name = "auto-kernel-\(build.build)-\(Int(Date().timeIntervalSince1970)).json"
        let url = kernelDir.appendingPathComponent(name)
        guard (try? data.write(to: url, options: .atomic)) != nil else { return nil }

        exported = url
        return url
    }

    // MARK: - Tiện ích

    private static let fallbackKeys: Set<String> = [
        "_gVirtBase", "_vm_kernel_slide", "_allproc", "_kernproc", "_task_list",
        "kernelSymbol._gVirtBase", "kernelSymbol._allproc"
    ]

    static func le32(_ d: Data, _ o: Int) -> UInt32 {
        let b = [UInt8](d.prefix(o + 4))
        guard b.count >= o + 4 else { return 0 }
        return UInt32(b[o])
            | (UInt32(b[o + 1]) << 8)
            | (UInt32(b[o + 2]) << 16)
            | (UInt32(b[o + 3]) << 24)
    }

    static func hexdump(_ d: Data, limit: Int = 32) -> String {
        [UInt8](d.prefix(limit)).map { String(format: "%02x", $0) }.joined(separator: " ")
    }
}

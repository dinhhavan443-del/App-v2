//
//  KernelFetcher.swift
//  PEDINHIOS AIMLOCK
//
//  Lấy kernelcache ĐÚNG máy / ĐÚNG build mà KHÔNG cần jailbreak.
//
//  Cách làm (đường thật, không phải giả lập):
//    1. Hỏi danh sách firmware của mã máy (api.ipsw.me v4) → tìm bản khớp buildid.
//    2. Mở gói .ipsw trên máy chủ Apple bằng HTTP Range: KHÔNG tải cả gói 5–8 GB.
//       - đọc 128 KB cuối → End Of Central Directory (kể cả ZIP64)
//       - đọc central directory → liệt kê mục, tìm "kernelcache.release.*"
//       - chỉ tải đúng phần dữ liệu của mục đó
//    3. Giải nén ZIP (stored hoặc deflate) → ghi ra Documents/PEDINHIOS/Kernel.
//    4. Tệp đó được KernelImageParser bóc IMG4/IM4P + LZFSE → Mach-O → symbol.
//
//  Toàn bộ đều là đọc tệp công khai của Apple; không quyền kernel, không JB.
//  Không có bước nào bịa số: tải lỗi hay gói không có kernelcache thì báo thật.
//

import Foundation

// MARK: - Lỗi

enum KernelFetchError: LocalizedError {
    case network(String)
    case noKernelEntry(String)
    case tooLarge(String)
    case unpackFailed(String)
    case discard

    var errorDescription: String? {
        switch self {
        case .network(let m):       return "Lỗi mạng: \(m)"
        case .noKernelEntry(let m): return "Trong gói IPSW không thấy mục kernelcache (\(m))."
        case .tooLarge(let m):      return "Phần cần tải quá lớn cho một lần chạy: \(m)"
        case .unpackFailed(let m):  return "Không giải nén được kernelcache: \(m)"
        case .discard:              return "Đã bỏ."
        }
    }
}

// MARK: - Một mục trong ZIP từ xa

struct RemoteZipEntry {
    let name: String
    let method: UInt16
    let compressedSize: Int64
    let uncompressedSize: Int64
    let localHeaderOffset: Int64
}

// MARK: - Đọc ZIP trên máy chủ bằng Range

final class RemoteZip {

    let url: URL
    private(set) var size: Int64 = 0

    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 900
        cfg.waitsForConnectivity = true
        cfg.httpMaximumConnectionsPerHost = 1
        return URLSession(configuration: cfg)
    }()

    init(url: URL) { self.url = url }

    // MARK: Mở / đo kích thước

    func open() async throws -> Int64 {
        var req = URLRequest(url: url)
        req.httpMethod = "HEAD"
        req.timeoutInterval = 30
        req.setValue("PEDINHIOS-AIMLOCK", forHTTPHeaderField: "User-Agent")

        if let res = try? await session.data(for: req) {
            let resp = res.1
            if let http = resp as? HTTPURLResponse,
               http.statusCode == 200,
               let len = http.value(forHTTPHeaderField: "Content-Length"),
               let n = Int64(len), n > 0 {
                size = n
                return n
            }
        }

        // HEAD bị chặn → thử Range 0-0 rồi đọc tổng từ Content-Range.
        var r = URLRequest(url: url)
        r.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        r.timeoutInterval = 30

        let (_, resp2) = try await session.data(for: r)
        guard let http2 = resp2 as? HTTPURLResponse else {
            throw KernelFetchError.network("không có phản hồi từ máy chủ Apple")
        }
        if let cr = http2.value(forHTTPHeaderField: "Content-Range"),
           let total = cr.split(separator: "/").last,
           let n = Int64(String(total).trimmingCharacters(in: .whitespaces)), n > 0 {
            size = n
            return n
        }
        if http2.statusCode == 200,
           let len = http2.value(forHTTPHeaderField: "Content-Length"),
           let n = Int64(len), n > 0 {
            size = n
            return n
        }
        throw KernelFetchError.network("máy chủ không trả về kích thước tệp (HTTP \(http2.statusCode))")
    }

    // MARK: Đọc một khoảng byte

    func read(offset: Int64, length: Int64) async throws -> Data {
        guard length > 0 else { return Data() }
        guard offset >= 0, size == 0 || offset + length <= size else {
            throw KernelFetchError.network("khoảng đọc nằm ngoài tệp")
        }

        var req = URLRequest(url: url)
        req.setValue("bytes=\(offset)-\(offset + length - 1)", forHTTPHeaderField: "Range")
        req.timeoutInterval = 60
        req.setValue("PEDINHIOS-AIMLOCK", forHTTPHeaderField: "User-Agent")

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw KernelFetchError.network("không có phản hồi")
        }
        switch http.statusCode {
        case 206:
            return data
        case 200:
            // Máy chủ bỏ qua Range và trả cả tệp — cắt đúng khoảng nếu đủ dữ liệu.
            if Int64(data.count) >= offset + length {
                let begin = data.index(data.startIndex, offsetBy: Int(offset))
                let end = data.index(begin, offsetBy: Int(length))
                return Data(data[begin..<end])
            }
            throw KernelFetchError.network("máy chủ trả toàn bộ tệp thay vì một khoảng (HTTP 200)")
        default:
            throw KernelFetchError.network("HTTP \(http.statusCode) khi đọc khoảng \(offset)")
        }
    }

    // MARK: Liệt kê mục

    func entries() async throws -> [RemoteZipEntry] {
        if size == 0 { _ = try await open() }
        guard size > 22 else { throw KernelFetchError.network("tệp quá nhỏ để là ZIP") }

        let tailLen = min(size, 131_072)
        let tailStart = size - tailLen
        let tail = try await read(offset: tailStart, length: tailLen)

        guard let eocdRel = RemoteZip.findEOCD(tail) else {
            throw KernelFetchError.network("không thấy End Of Central Directory (gói IPSW lạ)")
        }

        var totalEntries = Int64(RemoteZip.u16(tail, eocdRel + 10))
        var cdSize = Int64(RemoteZip.u32(tail, eocdRel + 12))
        var cdOffset = Int64(RemoteZip.u32(tail, eocdRel + 16))

        let needZip64 = totalEntries == 0xFFFF || cdSize == 0xFFFF_FFFF || cdOffset == 0xFFFF_FFFF

        if needZip64 {
            let eocdAbs = tailStart + Int64(eocdRel)
            let locAbs = eocdAbs - 20
            guard locAbs >= 0 else { throw KernelFetchError.network("ZIP64 locator hỏng") }
            let loc = try await read(offset: locAbs, length: 20)
            guard RemoteZip.u32(loc, 0) == 0x0706_4b50 else {
                throw KernelFetchError.network("không thấy ZIP64 End Of Central Directory locator")
            }
            let z64Off = Int64(bitPattern: RemoteZip.u64(loc, 8))
            let z64 = try await read(offset: z64Off, length: 56)
            guard RemoteZip.u32(z64, 0) == 0x0606_4b50 else {
                throw KernelFetchError.network("ZIP64 EOCD sai chữ ký")
            }
            totalEntries = Int64(bitPattern: RemoteZip.u64(z64, 32))
            cdSize = Int64(bitPattern: RemoteZip.u64(z64, 40))
            cdOffset = Int64(bitPattern: RemoteZip.u64(z64, 48))
        }

        guard cdSize > 0, cdSize < 32 << 20, cdOffset > 0, cdOffset + cdSize <= size else {
            throw KernelFetchError.network("central directory không hợp lệ")
        }

        let cd = try await read(offset: cdOffset, length: cdSize)
        return RemoteZip.parseCentralDirectory(cd, hint: Int(totalEntries))
    }

    // MARK: Tải dữ liệu một mục

    func payload(_ entry: RemoteZipEntry,
                 progress: @escaping (Double) -> Void) async throws -> Data {

        let head = try await read(offset: entry.localHeaderOffset, length: 30)
        guard RemoteZip.u32(head, 0) == 0x0403_4b50 else {
            throw KernelFetchError.network("local header sai chữ ký")
        }
        let nameLen = Int64(RemoteZip.u16(head, 26))
        let extraLen = Int64(RemoteZip.u16(head, 28))
        let dataStart = entry.localHeaderOffset + 30 + nameLen + extraLen

        let total = entry.compressedSize
        guard total > 0 else { return Data() }
        guard total < 512 << 20 else {
            throw KernelFetchError.tooLarge(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))
        }

        let chunk: Int64 = 4 << 20
        var out = Data()
        out.reserveCapacity(Int(total))
        var done: Int64 = 0

        while done < total {
            let n = min(chunk, total - done)
            let part = try await read(offset: dataStart + done, length: n)
            if part.isEmpty { throw KernelFetchError.network("máy chủ cắt kết nối giữa lúc tải") }
            out.append(part)
            done += Int64(part.count)
            progress(Double(done) / Double(total))
        }
        return out
    }

    // MARK: ZIP helpers

    static func findEOCD(_ d: Data) -> Int? {
        guard d.count >= 22 else { return nil }
        var i = d.count - 22
        let bytes = [UInt8](d)
        while i >= 0 {
            if bytes[i] == 0x50, bytes[i + 1] == 0x4b, bytes[i + 2] == 0x05, bytes[i + 3] == 0x06 {
                return i
            }
            i -= 1
        }
        return nil
    }

    static func u16(_ d: Data, _ o: Int) -> UInt16 {
        guard o >= 0, o + 2 <= d.count else { return 0 }
        let b = [UInt8](d[o..<o + 2])
        return UInt16(b[0]) | (UInt16(b[1]) << 8)
    }

    static func u32(_ d: Data, _ o: Int) -> UInt32 {
        guard o >= 0, o + 4 <= d.count else { return 0 }
        let b = [UInt8](d[o..<o + 4])
        return UInt32(b[0]) | (UInt32(b[1]) << 8) | (UInt32(b[2]) << 16) | (UInt32(b[3]) << 24)
    }

    static func u64(_ d: Data, _ o: Int) -> UInt64 {
        guard o >= 0, o + 8 <= d.count else { return 0 }
        var v: UInt64 = 0
        let b = [UInt8](d[o..<o + 8])
        for i in (0..<8).reversed() { v = (v << 8) | UInt64(b[i]) }
        return v
    }

    static func parseCentralDirectory(_ cd: Data, hint: Int) -> [RemoteZipEntry] {
        var out: [RemoteZipEntry] = []
        let bytes = [UInt8](cd)
        var o = 0
        var guardCount = 0

        while o + 46 <= bytes.count, guardCount < max(hint, 1) * 2 + 64 {
            guardCount += 1
            guard bytes[o] == 0x50, bytes[o + 1] == 0x4b, bytes[o + 2] == 0x01, bytes[o + 3] == 0x02 else { break }

            let method = UInt16(bytes[o + 10]) | (UInt16(bytes[o + 11]) << 8)
            var comp = Int64(UInt32(bytes[o + 20]) | (UInt32(bytes[o + 21]) << 8)
                             | (UInt32(bytes[o + 22]) << 16) | (UInt32(bytes[o + 23]) << 24))
            var uncomp = Int64(UInt32(bytes[o + 24]) | (UInt32(bytes[o + 25]) << 8)
                               | (UInt32(bytes[o + 26]) << 16) | (UInt32(bytes[o + 27]) << 24))
            let nameLen = Int(bytes[o + 28]) | (Int(bytes[o + 29]) << 8)
            let extraLen = Int(bytes[o + 30]) | (Int(bytes[o + 31]) << 8)
            let commentLen = Int(bytes[o + 32]) | (Int(bytes[o + 33]) << 8)
            var localOff = Int64(UInt32(bytes[o + 42]) | (UInt32(bytes[o + 43]) << 8)
                                 | (UInt32(bytes[o + 44]) << 16) | (UInt32(bytes[o + 45]) << 24))

            let nameStart = o + 46
            let extraStart = nameStart + nameLen
            let next = extraStart + extraLen + commentLen
            guard nameStart + nameLen <= bytes.count, next <= bytes.count else { break }

            let nameData = Data(bytes[nameStart..<(nameStart + nameLen)])
            let name = String(data: nameData, encoding: .utf8)
                ?? String(decoding: nameData, as: UTF8.self)

            // ZIP64 extra: 0x0001 — bù các trường đang là 0xFFFFFFFF (thứ tự: uncomp, comp, offset)
            if extraLen >= 4 {
                var e = extraStart
                let extraEnd = extraStart + extraLen
                while e + 4 <= extraEnd {
                    let tag = UInt16(bytes[e]) | (UInt16(bytes[e + 1]) << 8)
                    let len = Int(bytes[e + 2]) | (Int(bytes[e + 3]) << 8)
                    var p = e + 4
                    let end = p + len
                    guard end <= extraEnd else { break }
                    if tag == 0x0001 {
                        if uncomp == 0xFFFF_FFFF, p + 8 <= end {
                            uncomp = Int64(bitPattern: RemoteZip.u64(cd, p)); p += 8
                        }
                        if comp == 0xFFFF_FFFF, p + 8 <= end {
                            comp = Int64(bitPattern: RemoteZip.u64(cd, p)); p += 8
                        }
                        if localOff == 0xFFFF_FFFF, p + 8 <= end {
                            localOff = Int64(bitPattern: RemoteZip.u64(cd, p)); p += 8
                        }
                    }
                    e = end
                }
            }

            out.append(RemoteZipEntry(name: name,
                                      method: method,
                                      compressedSize: comp,
                                      uncompressedSize: uncomp,
                                      localHeaderOffset: localOff))
            o = next
        }
        return out
    }
}


// MARK: - Hộp tiến trình (để UI đọc mà không cần actor)

final class FetchProgressBox {
    private let lock = NSLock()
    private var _value: Double = 0
    private var _text: String = ""

    var value: Double { lock.lock(); defer { lock.unlock() }; return _value }
    var text: String { lock.lock(); defer { lock.unlock() }; return _text }

    func set(_ p: Double, _ t: String) {
        lock.lock(); defer { lock.unlock() }
        _value = p
        if !t.isEmpty { _text = t }
    }
}

// MARK: - Bộ lấy kernelcache

final class KernelFetcher {

    private let kernelDir: URL
    private let fm = FileManager.default

    init(kernelDir: URL) { self.kernelDir = kernelDir }

    /// Tải kernelcache của đúng build trong `firmware` về máy. Trả về URL tệp đã lưu.
    func fetch(firmware: FirmwareHint,
               progress: @escaping (Double, String) -> Void) async -> Result<URL, KernelFetchError> {

        let stamp = KernelFetcher.safe(firmware.build)
        let cache = kernelDir.appendingPathComponent("kernelcache-\(stamp).kc")

        if let attrs = try? fm.attributesOfItem(atPath: cache.path),
           let n = attrs[.size] as? NSNumber, n.intValue > 20_000 {
            progress(1.0, "dùng bản đã tải trước đó (\(KernelFetcher.human(n.int64Value)))")
            return .success(cache)
        }

        guard let url = URL(string: firmware.url) else {
            return .failure(.network("URL firmware không hợp lệ"))
        }

        progress(0.01, "mở gói IPSW của Apple…")
        let zip = RemoteZip(url: url)

        do {
            let total = try await zip.open()
            progress(0.04, "gói \(KernelFetcher.human(total)) · đọc mục lục ZIP…")

            let list = try await zip.entries()
            let candidates = list.filter {
                let n = $0.name.lowercased()
                return n.contains("kernelcache") && !n.hasSuffix(".plist") && $0.compressedSize > 1_000_000
            }
            guard !candidates.isEmpty else {
                return .failure(.noKernelEntry("đã liệt kê \(list.count) mục"))
            }

            // Ưu tiên kernelcache.release.* (bản chạy thật), rồi bản lớn nhất.
            let release = candidates.filter { $0.name.lowercased().contains("kernelcache.release") }
            let pool = release.isEmpty ? candidates : release
            guard let pick = pool.max(by: { $0.uncompressedSize < $1.uncompressedSize }) else {
                return .failure(.noKernelEntry("danh sách rỗng"))
            }

            progress(0.08, "thấy \(pick.name) · \(KernelFetcher.human(pick.compressedSize)) — tải đúng phần này…")

            let raw = try await zip.payload(pick) { p in
                progress(0.08 + 0.80 * p, "đang tải \(Int(p * 100))% · \(KernelFetcher.human(Int64(Double(pick.compressedSize) * p)))/\(KernelFetcher.human(pick.compressedSize))")
            }

            progress(0.92, "giải nén khỏi ZIP…")
            var data = raw
            if pick.method == 8 {
                guard let inflated = PDZlib.inflate(raw, expected: Int(pick.uncompressedSize)) else {
                    return .failure(.unpackFailed("deflate lỗi"))
                }
                data = inflated
            } else if pick.method != 0 {
                return .failure(.unpackFailed("kiểu nén \(pick.method) chưa hỗ trợ"))
            }

            guard data.count > 20_000 else {
                return .failure(.unpackFailed("dữ liệu bóc ra quá nhỏ (\(data.count) byte)"))
            }

            progress(0.97, "ghi \(KernelFetcher.human(Int64(data.count))) vào máy…")
            try data.write(to: cache, options: .atomic)
            progress(1.0, "đã lưu kernelcache-\(stamp).kc · \(KernelFetcher.human(Int64(data.count)))")
            return .success(cache)

        } catch let e as KernelFetchError {
            return .failure(e)
        } catch {
            return .failure(.network(error.localizedDescription))
        }
    }

    // MARK: helpers

    static func safe(_ s: String) -> String {
        let ok = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        return String(s.unicodeScalars.map { ok.contains($0) ? Character($0) : "_" })
    }

    static func human(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }
}

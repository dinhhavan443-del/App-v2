//
//  ZipKit.swift
//  PEDINHIOS AIMLOCK
//
//  Đọc / ghi tệp .zip (và .ipa vốn là zip) ngay trên máy, không cần thư viện ngoài.
//  - Đọc: quét End Of Central Directory, đọc central directory, giải nén từng mục
//    bằng zlib (raw deflate, windowBits = -15).
//  - Ghi: mục không đổi thì chép nguyên khối nén (giữ method gốc),
//    mục mới/đã sửa thì ghi kiểu stored (method 0) để khỏi phải nén lại.
//  Mọi thao tác đều kiểm tra biên trước khi đọc, sai thì trả lỗi chứ không đoán.
//

import Foundation

// MARK: - Lỗi

enum PDZipError: LocalizedError {
    case notZip
    case entryMissing(String)
    case entryTooLarge(String)
    case unsupportedMethod(UInt16)
    case inflateFailed(String)
    case writeFailed(String)
    case zip64

    var errorDescription: String? {
        switch self {
        case .notZip:                 return "Tệp không phải ZIP hợp lệ (không thấy End Of Central Directory)."
        case .entryMissing(let n):    return "Không có mục “\(n)” trong gói."
        case .entryTooLarge(let n):   return "Mục “\(n)” quá lớn để xử lý trên máy."
        case .unsupportedMethod(let m): return "Kiểu nén \(m) chưa hỗ trợ."
        case .inflateFailed(let n):   return "Giải nén thất bại: \(n)."
        case .writeFailed(let n):     return "Ghi gói thất bại: \(n)."
        case .zip64:                  return "Gói dùng ZIP64 — bản này chưa hỗ trợ."
        }
    }
}

// MARK: - CRC32

enum PDCRC {

    private static let table: [UInt32] = {
        var t = [UInt32](repeating: 0, count: 256)
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1)
            }
            t[i] = c
        }
        return t
    }()

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            var i = 0
            while i < bytes.count {
                crc = table[Int((crc ^ UInt32(bytes[i])) & 0xFF)] ^ (crc >> 8)
                i += 1
            }
        }
        return crc ^ 0xFFFF_FFFF
    }
}

// MARK: - zlib

enum PDZlib {

    /// Giải nén raw deflate (không header zlib/gzip).
    static func inflateRawDeflate(_ input: Data, expected: Int) -> Data? {
        if input.isEmpty { return expected == 0 ? Data() : nil }

        var out = Data()
        if expected > 0 { out.reserveCapacity(expected) }

        var stream = z_stream()
        var started = false

        let ok: Bool = input.withUnsafeBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: base.assumingMemoryBound(to: Bytef.self))
            stream.avail_in = uInt(input.count)

            guard inflateInit2_(&stream, -15, "1", Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
                return false
            }
            started = true

            let chunk = 262_144
            var buffer = [UInt8](repeating: 0, count: chunk)

            while true {
                let status: Int32 = buffer.withUnsafeMutableBufferPointer { bp -> Int32 in
                    stream.next_out = bp.baseAddress
                    stream.avail_out = uInt(chunk)
                    return inflate(&stream, Z_NO_FLUSH)
                }

                if status != Z_OK && status != Z_STREAM_END { return false }

                let written = chunk - Int(stream.avail_out)
                if written > 0 {
                    out.append(contentsOf: buffer[0..<written])
                }
                if status == Z_STREAM_END { break }
                if written == 0 && stream.avail_in == 0 { break }
                if expected > 0 && out.count > expected + chunk { break }
            }
            return true
        }

        if started { inflateEnd(&stream) }
        return ok ? out : nil
    }
}

// MARK: - Mục trong gói

struct ZipEntry: Hashable {
    var name: String
    var method: UInt16
    var crc: UInt32
    var compressedSize: UInt64
    var uncompressedSize: UInt64
    var localOffset: UInt64
    var dataStart: UInt64

    var isDirectory: Bool { name.hasSuffix("/") }
    var isStored: Bool { method == 0 }
}

// MARK: - Đọc

final class ZipArchive {

    let url: URL
    let fileSize: UInt64

    private let handle: FileHandle
    private(set) var entries: [ZipEntry] = []
    private(set) var byName: [String: ZipEntry] = [:]

    init?(url: URL) {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        handle = h
        self.url = url
        let size = (try? h.seekToEnd()) ?? 0
        fileSize = size
        guard size > 22, buildIndex() else {
            try? h.close()
            return nil
        }
    }

    deinit {
        try? handle.close()
    }

    // MARK: Truy cập thô

    private func readAt(_ offset: UInt64, _ length: Int) -> Data? {
        guard length > 0 else { return Data() }
        guard offset <= fileSize else { return nil }
        let available = Int(min(UInt64(length), fileSize - offset))
        guard available > 0 else { return nil }
        do {
            try handle.seek(toOffset: offset)
            return try handle.read(upToCount: available)
        } catch {
            return nil
        }
    }

    // MARK: Dựng chỉ mục

    private func buildIndex() -> Bool {
        let tailLength = Int(min(fileSize, 66_000))
        guard let tail = readAt(fileSize - UInt64(tailLength), tailLength), tail.count == tailLength else {
            return false
        }

        let eocdSig: UInt32 = 0x0605_4B50
        var eocdPos: Int = -1
        var i = tail.count - 22
        while i >= 0 {
            if le32(tail, i) == eocdSig {
                eocdPos = i
                break
            }
            i -= 1
        }
        guard eocdPos >= 0 else { return false }

        let total = UInt64(le16(tail, eocdPos + 10))
        let cdSize = UInt64(le32(tail, eocdPos + 12))
        let cdOffset = UInt64(le32(tail, eocdPos + 16))

        guard cdOffset + cdSize <= fileSize else { return false }
        guard cdSize <= 64 * 1024 * 1024 else { return false }
        guard let cd = readAt(cdOffset, Int(cdSize)), Int(cd.count) == Int(cdSize) else { return false }

        var pos = 0
        var parsed: [ZipEntry] = []
        var map: [String: ZipEntry] = [:]
        var count: UInt64 = 0

        while pos + 46 <= cd.count && count < total {
            guard le32(cd, pos) == 0x0201_4B50 else { break }

            let method = le16(cd, pos + 10)
            let crc = le32(cd, pos + 16)
            let csize = UInt64(le32(cd, pos + 20))
            let usize = UInt64(le32(cd, pos + 24))
            let nameLen = Int(le16(cd, pos + 28))
            let extraLen = Int(le16(cd, pos + 30))
            let commentLen = Int(le16(cd, pos + 32))
            let localOff = UInt64(le32(cd, pos + 42))

            guard pos + 46 + nameLen <= cd.count else { break }
            let nameData = cd.subdata(in: (pos + 46)..<(pos + 46 + nameLen))
            let name = String(data: nameData, encoding: .utf8)
                ?? String(data: nameData, encoding: .isoLatin1)
                ?? "?"

            // Đọc local header để biết dữ liệu bắt đầu ở đâu.
            var dataStart = localOff
            if let lh = readAt(localOff, 30), lh.count == 30, le32(lh, 0) == 0x0403_4B50 {
                let lNameLen = UInt64(le16(lh, 26))
                let lExtraLen = UInt64(le16(lh, 28))
                dataStart = localOff + 30 + lNameLen + lExtraLen
            }

            let entry = ZipEntry(name: name,
                                 method: method,
                                 crc: crc,
                                 compressedSize: csize,
                                 uncompressedSize: usize,
                                 localOffset: localOff,
                                 dataStart: dataStart)
            parsed.append(entry)
            map[name] = entry
            count += 1
            pos += 46 + nameLen + extraLen + commentLen
        }

        guard !parsed.isEmpty else { return false }
        entries = parsed
        byName = map
        return true
    }

    // MARK: Đọc dữ liệu

    /// Đọc nguyên khối nén (dùng khi chép sang gói mới).
    func rawChunk(_ entry: ZipEntry, offset: UInt64, length: Int) -> Data? {
        guard offset < entry.compressedSize else { return nil }
        let remain = entry.compressedSize - offset
        let want = Int(min(UInt64(length), remain))
        return readAt(entry.dataStart + offset, want)
    }

    /// Đọc trực tiếp khi mục được lưu kiểu stored (không nén) — không cần giải nén cả tệp.
    func readStoredRange(_ entry: ZipEntry, offset: UInt64, length: Int) -> Data? {
        guard entry.isStored else { return nil }
        guard offset < entry.uncompressedSize else { return nil }
        let want = Int(min(UInt64(length), entry.uncompressedSize - offset))
        return readAt(entry.dataStart + offset, want)
    }

    /// Toàn bộ nội dung (đã giải nén) của một mục.
    func content(_ entry: ZipEntry, limit: UInt64 = 384 * 1024 * 1024) throws -> Data {
        guard entry.uncompressedSize <= limit else {
            throw PDZipError.entryTooLarge(entry.name)
        }
        guard entry.compressedSize <= limit * 2 else {
            throw PDZipError.entryTooLarge(entry.name)
        }

        guard let raw = readAt(entry.dataStart, Int(entry.compressedSize)),
              UInt64(raw.count) == entry.compressedSize else {
            throw PDZipError.writeFailed("đọc “\(entry.name)”")
        }

        if entry.method == 0 { return raw }
        guard entry.method == 8 else { throw PDZipError.unsupportedMethod(entry.method) }

        guard let out = PDZlib.inflateRawDeflate(raw, expected: Int(entry.uncompressedSize)) else {
            throw PDZipError.inflateFailed(entry.name)
        }
        return out
    }

    func content(_ name: String, limit: UInt64 = 384 * 1024 * 1024) throws -> Data {
        guard let e = byName[name] else { throw PDZipError.entryMissing(name) }
        return try content(e, limit: limit)
    }

    func entry(_ name: String) -> ZipEntry? { byName[name] }

    /// Các tên bắt đầu bằng tiền tố.
    func names(withPrefix prefix: String) -> [String] {
        entries.filter { $0.name.hasPrefix(prefix) }.map { $0.name }
    }
}

// MARK: - Ghi

final class ZipWriter {

    private let handle: FileHandle
    private var records: [(name: String, method: UInt16, crc: UInt32,
                           csize: UInt32, usize: UInt32, offset: UInt32)] = []
    private var offset: UInt32 = 0

    init?(url: URL) {
        let fm = FileManager.default
        try? fm.removeItem(at: url)
        guard fm.createFile(atPath: url.path, contents: nil) else { return nil }
        guard let h = try? FileHandle(forWritingTo: url) else { return nil }
        handle = h
    }

    deinit {
        try? handle.close()
    }

    private func put(_ data: Data) throws {
        do {
            try handle.write(contentsOf: data)
        } catch {
            throw PDZipError.writeFailed(error.localizedDescription)
        }
        offset &+= UInt32(truncatingIfNeeded: data.count)
    }

    private func localHeader(name: String, method: UInt16, crc: UInt32,
                             csize: UInt32, usize: UInt32) -> Data {
        let nameData = Data(name.utf8)
        var d = Data(capacity: 30 + nameData.count)
        d.appendLE32(0x0403_4B50)
        d.appendLE16(20)                 // version needed
        d.appendLE16(0)                  // flags
        d.appendLE16(method)
        d.appendLE16(0)                  // time
        d.appendLE16(0x0021)             // date (1980-01-01)
        d.appendLE32(crc)
        d.appendLE32(csize)
        d.appendLE32(usize)
        d.appendLE16(UInt16(nameData.count))
        d.appendLE16(0)                  // extra
        d.append(nameData)
        return d
    }

    /// Ghi mục mới (hoặc mục đã sửa) ở dạng stored.
    func addStored(name: String, data: Data) throws {
        guard data.count <= Int(UInt32.max) else { throw PDZipError.zip64 }
        let crc = PDCRC.crc32(data)
        let size = UInt32(data.count)
        let start = offset
        try put(localHeader(name: name, method: 0, crc: crc, csize: size, usize: size))
        try put(data)
        records.append((name, 0, crc, size, size, start))
    }

    /// Chép nguyên khối nén từ gói cũ (giữ nguyên method/crc/kích thước).
    func addCopy(name: String, from archive: ZipArchive, entry: ZipEntry) throws {
        guard entry.compressedSize <= UInt64(UInt32.max), entry.uncompressedSize <= UInt64(UInt32.max) else {
            throw PDZipError.zip64
        }
        let start = offset
        try put(localHeader(name: name,
                            method: entry.method,
                            crc: entry.crc,
                            csize: UInt32(entry.compressedSize),
                            usize: UInt32(entry.uncompressedSize)))

        var written: UInt64 = 0
        let chunk = 4 * 1024 * 1024
        while written < entry.compressedSize {
            let want = Int(min(UInt64(chunk), entry.compressedSize - written))
            guard let piece = archive.rawChunk(entry, offset: written, length: want), !piece.isEmpty else {
                throw PDZipError.writeFailed("chép “\(name)”")
            }
            try put(piece)
            written += UInt64(piece.count)
        }
        records.append((name, entry.method, entry.crc,
                        UInt32(entry.compressedSize), UInt32(entry.uncompressedSize), start))
    }

    func finish() throws {
        let cdStart = offset
        for r in records {
            let nameData = Data(r.name.utf8)
            var d = Data(capacity: 46 + nameData.count)
            d.appendLE32(0x0201_4B50)
            d.appendLE16(20)             // version made by
            d.appendLE16(20)             // version needed
            d.appendLE16(0)              // flags
            d.appendLE16(r.method)
            d.appendLE16(0)              // time
            d.appendLE16(0x0021)         // date
            d.appendLE32(r.crc)
            d.appendLE32(r.csize)
            d.appendLE32(r.usize)
            d.appendLE16(UInt16(nameData.count))
            d.appendLE16(0)              // extra
            d.appendLE16(0)              // comment
            d.appendLE16(0)              // disk
            d.appendLE16(0)              // internal attrs
            d.appendLE32(UInt32(0o100644) << 16) // external attrs
            d.appendLE32(r.offset)
            d.append(nameData)
            try put(d)
        }
        let cdSize = offset &- cdStart

        var eocd = Data()
        eocd.appendLE32(0x0605_4B50)
        eocd.appendLE16(0)
        eocd.appendLE16(0)
        eocd.appendLE16(UInt16(min(records.count, 65535)))
        eocd.appendLE16(UInt16(min(records.count, 65535)))
        eocd.appendLE32(cdSize)
        eocd.appendLE32(cdStart)
        eocd.appendLE16(0)
        try put(eocd)

        do {
            try handle.synchronize()
            try handle.close()
        } catch {
            throw PDZipError.writeFailed(error.localizedDescription)
        }
    }

    var count: Int { records.count }
}

// MARK: - Tiện ích đọc số

private func le16(_ d: Data, _ o: Int) -> UInt16 {
    guard o >= 0, o + 2 <= d.count else { return 0 }
    return UInt16(d[o]) | (UInt16(d[o + 1]) << 8)
}

private func le32(_ d: Data, _ o: Int) -> UInt32 {
    guard o >= 0, o + 4 <= d.count else { return 0 }
    return UInt32(d[o])
        | (UInt32(d[o + 1]) << 8)
        | (UInt32(d[o + 2]) << 16)
        | (UInt32(d[o + 3]) << 24)
}

extension Data {
    mutating func appendLE16(_ v: UInt16) {
        append(UInt8(v & 0xFF))
        append(UInt8((v >> 8) & 0xFF))
    }

    mutating func appendLE32(_ v: UInt32) {
        append(UInt8(v & 0xFF))
        append(UInt8((v >> 8) & 0xFF))
        append(UInt8((v >> 16) & 0xFF))
        append(UInt8((v >> 24) & 0xFF))
    }
}

//
//  ScoutView.swift
//  PEDINHIOS AIMLOCK
//
//  Màn DATA SCOUT — dò container thật, xem cây tệp thật, xem hex, sửa byte có sao lưu.
//  Không dòng nào là "đã kết nối thành công" giả: mọi thứ lấy từ lần đo thật.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Model

@MainActor
final class ScoutModel: ObservableObject {

    @Published var bundleID: String = ContainerAccess.targets[0].id
    @Published private(set) var verdict: ScoutVerdict?
    @Published private(set) var scanning = false

    @Published var manualPath = ""
    @Published private(set) var manualProbe: ScoutProbe?

    @Published private(set) var root: String?
    @Published private(set) var currentDir: String?
    @Published private(set) var entries: [ScoutEntry] = []
    @Published private(set) var stats = (files: 0, dirs: 0, bytes: Int64(0))

    @Published private(set) var selected: ScoutEntry?
    @Published private(set) var fileMagic = ""
    @Published private(set) var fileSHA = ""
    @Published private(set) var hexRows: [HexRow] = []

    @Published var offsetText = "0"
    @Published var bytesText = ""

    @Published private(set) var status = "Chưa dò container."
    @Published var shareURL: URL?
    @Published var showImporter = false
    @Published private(set) var importEntries: [ScoutEntry] = []

    let importRoot: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        importRoot = docs
            .appendingPathComponent("PEDINHIOS", isDirectory: true)
            .appendingPathComponent("ScoutImport", isDirectory: true)
        try? FileManager.default.createDirectory(at: importRoot, withIntermediateDirectories: true)
        reloadImports()
    }

    var gameShort: String { ContainerAccess.target(bundleID).short }

    // MARK: Dò

    func scan() {
        scanning = true
        status = "Đang dò \(ContainerAccess.target(bundleID).name)…"

        let bid = bundleID
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                DataScout.resolve(bundleID: bid)
            }.value

            verdict = result
            scanning = false

            if let path = result.path {
                root = path
                open(dir: path, silent: true)
                status = "Mở được container thật của \(result.gameName)."
            } else {
                root = nil
                currentDir = nil
                entries = []
                selected = nil
                hexRows = []
                status = "Không mở được container — \(result.okCount)/\(result.probes.count) cách chạy được."
            }
        }
    }

    func useManualPath() {
        let probe = DataScout.verifyManual(path: manualPath)
        manualProbe = probe
        if probe.ok, let path = probe.path {
            root = path
            open(dir: path, silent: true)
            status = "Đường dẫn tự nhập đọc được thật."
        } else {
            status = probe.detail
        }
    }

    // MARK: Duyệt tệp

    func open(dir: String, silent: Bool = false) {
        currentDir = dir
        entries = DataScout.entries(in: dir)
        if !silent {
            stats = DataScout.quickStats(root: dir)
        }
    }

    func goUp() {
        guard let currentDir, let root else { return }
        guard currentDir != root else { return }
        let parent = (currentDir as NSString).deletingLastPathComponent
        open(dir: parent.hasPrefix(root) ? parent : root)
    }

    var breadcrumb: String {
        guard let currentDir, let root else { return "" }
        let rel = currentDir.replacingOccurrences(of: root, with: "")
        return rel.isEmpty ? "/ (gốc container)" : rel
    }

    func select(_ entry: ScoutEntry) {
        if entry.isDir {
            open(dir: entry.path)
            return
        }
        selected = entry
        bytesText = ""
        offsetText = "0"
        status = "Đang đọc \(entry.name)…"

        let path = entry.path
        Task {
            let info = await Task.detached(priority: .userInitiated) { () -> (String, String, [HexRow]) in
                let magic = DataScout.magic(path: path)
                let sha = DataScout.sha256(path: path) ?? "—"
                let rows = FileSurgeon.hexRows(path: path, offset: 0, count: 512)
                return (magic, sha, rows)
            }.value

            fileMagic = info.0
            fileSHA = info.1
            hexRows = info.2
            status = "Đã đọc \(entry.name)."
        }
    }

    // MARK: Sửa

    func applyPatch() {
        guard let selected else { return }

        guard let offset = parseInt(offsetText) else {
            status = "Offset không hợp lệ. Nhập số thập phân hoặc 0x…"
            return
        }
        guard let bytes = FileSurgeon.parseHex(bytesText), !bytes.isEmpty else {
            status = "Chuỗi byte không hợp lệ. Ví dụ: 90 90 90 hoặc 0xE1 0x04."
            return
        }

        do {
            let outcome = try FileSurgeon.write(path: selected.path, offset: offset, bytes: bytes)
            fileSHA = outcome.shaAfter
            hexRows = FileSurgeon.hexRows(path: selected.path, offset: 0, count: 512)
            status = "Đã ghi \(outcome.changedBytes) byte tại 0x\(String(format: "%X", offset)). Sao lưu: \(outcome.backupPath)."
        } catch {
            status = error.localizedDescription
        }
    }

    func restore() {
        guard let selected else { return }
        do {
            let size = try FileSurgeon.restore(path: selected.path)
            fileSHA = DataScout.sha256(path: selected.path) ?? "—"
            hexRows = FileSurgeon.hexRows(path: selected.path, offset: 0, count: 512)
            status = "Đã hoàn tác từ .pedbak (\(size) byte)."
        } catch {
            status = error.localizedDescription
        }
    }

    func hasBackup() -> Bool {
        guard let selected else { return false }
        return FileSurgeon.hasBackup(selected.path)
    }

    // MARK: Nhập / xuất

    func importPicked(_ urls: [URL]) {
        let fm = FileManager.default
        var added = 0

        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            var destination = importRoot.appendingPathComponent(url.lastPathComponent)
            if fm.fileExists(atPath: destination.path) {
                let stamp = Int(Date().timeIntervalSince1970)
                let base = (url.lastPathComponent as NSString).deletingPathExtension
                let ext = (url.lastPathComponent as NSString).pathExtension
                destination = importRoot.appendingPathComponent(
                    ext.isEmpty ? "\(base)_\(stamp)" : "\(base)_\(stamp).\(ext)"
                )
            }

            if (try? fm.copyItem(at: url, to: destination)) != nil {
                added += 1
            } else if let data = try? Data(contentsOf: url) {
                try? data.write(to: destination, options: .atomic)
                added += 1
            }
        }

        reloadImports()
        status = added > 0
            ? "Đã nhận \(added) tệp vào thư mục làm việc của app."
            : "Không nhận được tệp nào."
    }

    func reloadImports() {
        importEntries = DataScout.entries(in: importRoot.path)
    }

    func exportReport() {
        guard let verdict else {
            status = "Chưa có kết quả dò để xuất."
            return
        }
        let data = DataScout.report(verdict: verdict, root: root)
        let stamp = Int(Date().timeIntervalSince1970)
        let url = importRoot.appendingPathComponent("scout-report-\(stamp).json")
        do {
            try data.write(to: url, options: .atomic)
            shareURL = url
            status = "Đã xuất báo cáo JSON."
        } catch {
            status = "Không ghi được báo cáo: \(error.localizedDescription)"
        }
    }

    func share(_ entry: ScoutEntry) {
        shareURL = URL(fileURLWithPath: entry.path)
    }

    private func parseInt(_ text: String) -> Int? {
        let t = text.trimmingCharacters(in: .whitespaces).lowercased()
        if t.hasPrefix("0x") { return Int(t.dropFirst(2), radix: 16) }
        if let dec = Int(t) { return dec }
        return Int(t, radix: 16)
    }
}

// MARK: - View

struct ScoutView: View {

    var onMenu: () -> Void
    @StateObject private var model = ScoutModel()

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(subtitle: "DATA SCOUT · CONTAINER & TỆP", onMenu: onMenu)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    scanCard
                    if let verdict = model.verdict {
                        strategyCard(verdict)
                    }
                    if model.root != nil {
                        treeCard
                    }
                    if model.selected != nil {
                        fileCard
                    }
                    manualCard
                    importCard
                    whyCard
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 30)
            }
        }
        .sheet(item: Binding(
            get: { model.shareURL.map(ShareItem.init) },
            set: { if $0 == nil { model.shareURL = nil } }
        )) { item in
            ShareSheet(items: [item.url])
        }
        .fileImporter(
            isPresented: $model.showImporter,
            allowedContentTypes: [.item, .data, .archive],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                model.importPicked(urls)
            }
        }
    }

    // MARK: Dò container

    private var scanCard: some View {
        NeonCard(title: "DÒ CONTAINER", subtitle: "5 cách thật, không đoán đường dẫn", icon: "scope") {
            VStack(alignment: .leading, spacing: 10) {

                Menu {
                    ForEach(ContainerAccess.targets) { target in
                        Button("\(target.name) · \(target.id)") {
                            model.bundleID = target.id
                        }
                    }
                } label: {
                    HStack {
                        Text(ContainerAccess.target(model.bundleID).name)
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundColor(Neon.text)
                        Spacer()
                        Text(model.bundleID)
                            .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                            .foregroundColor(Neon.textDim)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(Neon.cyan)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Neon.cyan.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Neon.cyan.opacity(0.28), lineWidth: 1))
                }

                HStack(spacing: 8) {
                    StatusPill(text: model.verdict == nil ? "CHƯA DÒ"
                               : (model.verdict?.path != nil ? "ĐÃ MỞ" : "BỊ CHẶN"),
                               level: model.verdict == nil ? .idle
                               : (model.verdict?.path != nil ? .ok : .bad),
                               pulsing: model.scanning)
                    Spacer()
                    if let verdict = model.verdict {
                        Text("\(verdict.okCount)/\(verdict.probes.count) cách")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundColor(Neon.textDim)
                    }
                }

                NeonButton(title: model.scanning ? "ĐANG DÒ…" : "DÒ CONTAINER NGAY",
                           icon: "arrow.clockwise", filled: true) {
                    model.scan()
                }

                if let verdict = model.verdict {
                    InlineNote(text: verdict.explanation,
                               icon: verdict.path != nil ? "checkmark.shield" : "exclamationmark.triangle",
                               tint: verdict.path != nil ? Neon.ok : Neon.warn)
                }

                InlineNote(text: model.status)
            }
        }
    }

    private func strategyCard(_ verdict: ScoutVerdict) -> some View {
        NeonCard(title: "KẾT QUẢ TỪNG CÁCH", subtitle: "Không cách nào tự nhận thành công", icon: "list.bullet.rectangle") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(verdict.probes) { probe in
                    CapRow(title: probe.name,
                           value: probe.ok ? "OK" : "BỊ CHẶN",
                           level: probe.ok ? .ok : .warn,
                           note: probe.detail)
                }
            }
        }
    }

    // MARK: Cây tệp

    private var treeCard: some View {
        NeonCard(title: "CÂY TỆP THẬT", subtitle: model.breadcrumb, icon: "folder") {
            VStack(alignment: .leading, spacing: 8) {

                HStack(spacing: 8) {
                    NeonButton(title: "LÊN", icon: "arrow.up.left") { model.goUp() }
                    NeonButton(title: "TẢI LẠI", icon: "arrow.clockwise") {
                        if let dir = model.currentDir { model.open(dir: dir) }
                    }
                    NeonButton(title: "BÁO CÁO", icon: "square.and.arrow.up") { model.exportReport() }
                }

                HStack(spacing: 8) {
                    StatusPill(text: "\(model.entries.count) mục", level: .idle)
                    StatusPill(text: "\(model.stats.files) tệp", level: .idle)
                    StatusPill(text: ByteCountFormatter.string(fromByteCount: model.stats.bytes, countStyle: .file),
                               level: .idle)
                }

                if model.entries.isEmpty {
                    InlineNote(text: "Thư mục này trống hoặc không liệt kê được.")
                } else {
                    VStack(spacing: 0) {
                        ForEach(model.entries.prefix(120)) { entry in
                            Button {
                                model.select(entry)
                            } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: entry.icon)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(entry.isDir ? Neon.cyan : Neon.textDim)
                                        .frame(width: 16)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(entry.name)
                                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                            .foregroundColor(Neon.text)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Text("\(entry.sizeText) · \(entry.dateText)")
                                            .font(.system(size: 9, weight: .regular, design: .monospaced))
                                            .foregroundColor(Neon.textDim)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: entry.isDir ? "chevron.right" : "doc.text.magnifyingglass")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundColor(Neon.textDim)
                                }
                                .padding(.vertical, 7)
                            }
                            .buttonStyle(.plain)

                            if entry.id != model.entries.prefix(120).last?.id {
                                Divider().background(Color.white.opacity(0.05))
                            }
                        }
                    }
                }

                if model.entries.count > 120 {
                    InlineNote(text: "Hiện 120 mục đầu. Vào từng thư mục con hoặc xuất báo cáo để xem hết.")
                }
            }
        }
    }

    // MARK: Tệp đang chọn

    private var fileCard: some View {
        NeonCard(title: "TỆP ĐANG CHỌN", subtitle: model.selected?.name ?? "", icon: "doc.text", accent: Neon.purple) {
            VStack(alignment: .leading, spacing: 9) {
                KeyValueRow(key: "Kích thước", value: model.selected?.sizeText ?? "—")
                KeyValueRow(key: "Định dạng thật", value: model.fileMagic)
                KeyValueRow(key: "SHA256", value: String(model.fileSHA.prefix(24)) + (model.fileSHA.count > 24 ? "…" : ""))
                KeyValueRow(key: "Có .pedbak", value: model.hasBackup() ? "CÓ" : "CHƯA")

                Divider().background(Color.white.opacity(0.06))

                if model.hexRows.isEmpty {
                    InlineNote(text: "Chưa đọc được nội dung tệp.")
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(model.hexRows) { row in
                                HStack(spacing: 8) {
                                    Text(row.offsetText)
                                        .foregroundColor(Neon.cyanDim)
                                    Text(row.hexText)
                                        .foregroundColor(Neon.text)
                                    Text(row.asciiText)
                                        .foregroundColor(Neon.textDim)
                                }
                                .font(.system(size: 9, weight: .regular, design: .monospaced))
                            }
                        }
                        .padding(10)
                        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }

                Divider().background(Color.white.opacity(0.06))

                NeonField(title: "OFFSET (0x… hoặc số thập phân)", text: $model.offsetText, placeholder: "0")
                NeonField(title: "BYTE MỚI (hex)", text: $model.bytesText, placeholder: "90 90 90")

                HStack(spacing: 8) {
                    NeonButton(title: "GHI BYTE", icon: "pencil.and.outline", filled: true) { model.applyPatch() }
                    NeonButton(title: "HOÀN TÁC", icon: "arrow.uturn.backward", tint: Neon.warn) { model.restore() }
                    NeonButton(title: "CHIA SẺ", icon: "square.and.arrow.up") {
                        if let entry = model.selected { model.share(entry) }
                    }
                }

                InlineNote(text: "Ghi byte luôn tạo .pedbak trước khi sửa. Hoàn tác chỉ đọc lại đúng bản sao lưu đó.")
            }
        }
    }

    // MARK: Tự nhập

    private var manualCard: some View {
        NeonCard(title: "TỰ NHẬP ĐƯỜNG DẪN", subtitle: "Dán path lấy từ Filza / iMazing", icon: "text.cursor") {
            VStack(alignment: .leading, spacing: 9) {
                NeonField(title: "ĐƯỜNG DẪN CONTAINER", text: $model.manualPath,
                          placeholder: "/var/mobile/Containers/Data/Application/<UUID>")
                NeonButton(title: "KIỂM TRA ĐƯỜNG DẪN", icon: "checkmark.seal") { model.useManualPath() }
                if let probe = model.manualProbe {
                    CapRow(title: probe.name, value: probe.ok ? "ĐỌC ĐƯỢC" : "KHÔNG ĐỌC ĐƯỢC",
                           level: probe.ok ? .ok : .bad, note: probe.detail)
                }
            }
        }
    }

    // MARK: Nhập tệp

    private var importCard: some View {
        NeonCard(title: "LÀM VIỆC VỚI TỆP TỪ FILES", subtitle: "Đường đi không cần container", icon: "square.and.arrow.down", accent: Neon.ok) {
            VStack(alignment: .leading, spacing: 9) {
                InlineNote(text: "Nếu iOS chặn container: dùng iMazing / Finder sao lưu app Free Fire → lấy thư mục Documents ra → nhập vào đây, sửa byte thoải mái, rồi chép ngược lại bản sao lưu.")
                NeonButton(title: "CHỌN TỆP TỪ FILES", icon: "folder.badge.plus", filled: true) {
                    model.showImporter = true
                }

                if !model.importEntries.isEmpty {
                    ForEach(model.importEntries.prefix(20)) { entry in
                        Button {
                            model.select(entry)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: entry.icon)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(Neon.ok)
                                Text(entry.name)
                                    .font(.system(size: 11, weight: .medium, design: .rounded))
                                    .foregroundColor(Neon.text)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Text(entry.sizeText)
                                    .font(.system(size: 9, weight: .regular, design: .monospaced))
                                    .foregroundColor(Neon.textDim)
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(Neon.cyan)
                            }
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    InlineNote(text: "Chưa có tệp nào được nhập.")
                }
            }
        }
    }

    // MARK: Giải thích

    private var whyCard: some View {
        NeonCard(title: "VÌ SAO KHÔNG CÓ NÚT “KẾT NỐI THÀNH CÔNG”", subtitle: "Sự thật kỹ thuật", icon: "lock.shield", accent: Neon.warn) {
            VStack(alignment: .leading, spacing: 8) {
                InlineNote(text: "iOS 15+ cấp cho mỗi app một container riêng. Đọc container của game khác cần entitlement đặc biệt — chỉ có khi app được cài bằng môi trường có quyền (TrollStore bản hỗ trợ đúng iOS của bạn, hoặc jailbreak).")
                InlineNote(text: "Trên máy thường, không có API công khai nào mở được thư mục đó. App làm đúng: dò thật, báo thật, không bịa path.")
                InlineNote(text: "Sửa tệp chỉ có tác dụng với những gì game đọc lại từ tệp. Dữ liệu nằm trong bộ nhớ tiến trình khi game đang chạy thì phải can thiệp tiến trình — việc đó cần kernel R/W, không phải sửa tệp.")
            }
        }
    }
}

// MARK: - Ô nhập kiểu neon

struct NeonField: View {
    var title: String
    @Binding var text: String
    var placeholder: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundColor(Neon.textDim)
            TextField(placeholder, text: $text)
                .font(.system(size: 11, weight: .regular, design: .monospaced))
                .foregroundColor(Neon.text)
                .disableAutocorrection(true)
                .autocapitalization(.none)
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Neon.cyan.opacity(0.22), lineWidth: 1))
        }
    }
}

// MARK: - Chia sẻ

struct ShareItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

// ShareSheet dùng bản chung trong FilesView.swift

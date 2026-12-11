//
//  BrowserView.swift
//  PEDINHIOS AIMLOCK
//
//  Màn "QUẢN LÝ TỆP" — trình duyệt tệp kiểu Filza.
//  Đọc/ghi thật, xem HEX thật, sửa byte thật, đặt thư mục làm đích patch thật.
//  Chỗ nào iOS chặn thì hiện đúng lỗi (errno), không giả vờ.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Chọn thư mục

struct FolderPicker: UIViewControllerRepresentable {

    var onPick: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.folder], asCopy: false)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onPick: (URL) -> Void
        init(onPick: @escaping (URL) -> Void) { self.onPick = onPick }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { onPick(url) }
        }
    }
}

// MARK: - Màn hình chính

struct BrowserView: View {

    var onMenu: () -> Void

    @ObservedObject private var browser = FileBrowser.shared
    @EnvironmentObject private var engine: AimEngine

    @State private var entries: [FSItem] = []
    @State private var listError: String?
    @State private var showFolderPicker = false
    @State private var detail: FSItem?
    @State private var showNewFolder = false
    @State private var newFolderName = ""

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(subtitle: "QUẢN LÝ TỆP · \(browser.access.short)", onMenu: onMenu)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    accessCard

                    if browser.path.isEmpty {
                        rootsCard
                        gameCard
                        bookmarkCard
                    } else {
                        pathCard
                        entriesCard
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 28)
            }
        }
        .sheet(isPresented: $showFolderPicker) {
            FolderPicker { url in
                browser.addBookmark(url: url)
                refresh()
            }
        }
        .sheet(item: $detail) { item in
            FileDetailView(item: item)
                .environmentObject(engine)
        }
        .onAppear { refresh() }
        .onChange(of: browser.path) { _ in refresh() }
    }

    // MARK: - Card quyền

    private var accessCard: some View {
        NeonCard(title: "QUYỀN TRUY CẬP",
                 subtitle: "Đo bằng lệnh thật, không suy đoán",
                 icon: "externaldrive.badge.checkmark",
                 accent: browser.access == .full ? Neon.ok : Neon.warn) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    StatusPill(text: browser.access.title,
                               level: browser.access == .full ? .ok : .warn)
                    Spacer(minLength: 0)
                }
                Text(browser.accessNote)
                    .font(.system(size: 10.5, weight: .regular, design: .rounded))
                    .foregroundColor(Neon.textDim)
                    .fixedSize(horizontal: false, vertical: true)

                NeonButton(title: "ĐO LẠI QUYỀN", icon: "arrow.clockwise", tint: Neon.cyan) {
                    browser.refreshAccess()
                    refresh()
                }
                NeonButton(title: "CẤP QUYỀN THƯ MỤC TỪ FILES", icon: "folder.badge.plus",
                           tint: Neon.purple, filled: true) {
                    showFolderPicker = true
                }
                InlineNote(text: "Cách này dùng được trên máy thường: iOS cho bạn tự chọn thư mục qua Files, app giữ quyền bằng bookmark. Thư mục của Free Fire chỉ hiện ở đây nếu game có bật chia sẻ tệp.",
                           icon: "info.circle", tint: Neon.purple)
            }
        }
    }

    // MARK: - Trang gốc

    private var rootsCard: some View {
        NeonCard(title: "GỐC HỆ THỐNG", subtitle: "\(browser.roots.count) điểm bắt đầu", icon: "internaldrive") {
            VStack(spacing: 2) {
                if browser.roots.isEmpty {
                    InlineNote(text: "Không có đường dẫn nào mở được. Bấm ĐO LẠI QUYỀN ở trên.", icon: "exclamationmark.triangle", tint: Neon.warn)
                }
                ForEach(browser.roots) { item in
                    row(item)
                }
            }
        }
    }

    private var gameCard: some View {
        NeonCard(title: "CONTAINER GAME", subtitle: "Đọc metadata thật của iOS",
                 icon: "gamecontroller", accent: Neon.magenta) {
            VStack(alignment: .leading, spacing: 10) {
                NeonButton(title: "QUÉT CONTAINER FREE FIRE", icon: "magnifyingglass", tint: Neon.magenta) {
                    browser.scanGames()
                }
                Text(browser.gameScanNote)
                    .font(.system(size: 10.5, weight: .regular, design: .rounded))
                    .foregroundColor(Neon.textDim)
                    .fixedSize(horizontal: false, vertical: true)

                ForEach(browser.games) { game in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Image(systemName: "folder.fill").font(.system(size: 10))
                                .foregroundColor(Neon.ok)
                            Text(game.name)
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .foregroundColor(Neon.text)
                        }
                        Text(game.dataPath)
                            .font(.system(size: 9, weight: .regular, design: .monospaced))
                            .foregroundColor(Neon.textDim)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .onTapGesture { browser.open(game.dataPath) }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private var bookmarkCard: some View {
        NeonCard(title: "THƯ MỤC ĐÃ CẤP QUYỀN", subtitle: "\(browser.bookmarks.count) mục",
                 icon: "bookmark.fill", accent: Neon.purple) {
            VStack(alignment: .leading, spacing: 8) {
                if browser.bookmarks.isEmpty {
                    InlineNote(text: "Chưa cấp quyền thư mục nào. Bấm nút tím ở trên để chọn từ Files.",
                               icon: "folder", tint: Neon.purple)
                } else {
                    ForEach(browser.bookmarks) { bm in
                        HStack(spacing: 8) {
                            Image(systemName: "folder.fill")
                                .font(.system(size: 11))
                                .foregroundColor(Neon.purple)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(bm.name)
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .foregroundColor(Neon.text)
                                Text(bm.lastPath)
                                    .font(.system(size: 9, weight: .regular, design: .monospaced))
                                    .foregroundColor(Neon.textDim)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer(minLength: 0)
                            Button {
                                _ = browser.removeBookmark(bm)
                                refresh()
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundColor(Neon.bad.opacity(0.8))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 3)
                    }
                }
                if !browser.lastMessage.isEmpty {
                    Text(browser.lastMessage)
                        .font(.system(size: 10, weight: .regular, design: .rounded))
                        .foregroundColor(Neon.cyanDim)
                }
            }
        }
    }

    // MARK: - Đang mở thư mục

    private var pathCard: some View {
        NeonCard(title: "ĐƯỜNG DẪN", subtitle: "\(entries.count) mục", icon: "point.topleft.down.curvedto.point.bottomright.up") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Button {
                        browser.goUp()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                            Text("LÊN")
                        }
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundColor(Neon.cyan)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Neon.cyan.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)

                    Text(browser.path)
                        .font(.system(size: 9, weight: .regular, design: .monospaced))
                        .foregroundColor(Neon.textDim)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                }

                HStack(spacing: 8) {
                    NeonButton(title: "THƯ MỤC MỚI", icon: "folder.badge.plus", tint: Neon.cyan) {
                        showNewFolder.toggle()
                    }
                    NeonButton(title: "ĐẶT LÀM ĐÍCH PATCH", icon: "target", tint: Neon.ok) {
                        engine.patchTargetPath = browser.path
                        browser.lastMessage =("Đã đặt đích patch: \(browser.path)")
                    }
                }

                if showNewFolder {
                    HStack(spacing: 6) {
                        TextField("Tên thư mục", text: $newFolderName)
                            .font(.system(size: 11, weight: .regular, design: .monospaced))
                            .foregroundColor(Neon.text)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            .padding(8)
                            .background(Neon.blackSoft, in: RoundedRectangle(cornerRadius: 9))
                        Button {
                            let name = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !name.isEmpty else { return }
                            if browser.makeFolder(in: browser.path, name: name) {
                                newFolderName = ""
                                showNewFolder = false
                                refresh()
                            }
                        } label: {
                            Text("TẠO")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundColor(Neon.black)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(Neon.cyan, in: RoundedRectangle(cornerRadius: 9))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var entriesCard: some View {
        NeonCard(title: "DANH SÁCH", subtitle: listError == nil ? "bấm để mở" : "bị chặn", icon: "list.bullet") {
            VStack(spacing: 2) {
                if let listError {
                    InlineNote(text: listError, icon: "lock.shield", tint: Neon.warn)
                } else if entries.isEmpty {
                    InlineNote(text: "Thư mục rỗng.", icon: "tray")
                } else {
                    ForEach(entries) { item in
                        row(item)
                    }
                }
            }
        }
    }

    private func row(_ item: FSItem) -> some View {
        Button {
            if item.isDirectory {
                browser.open(item.path)
            } else {
                detail = item
            }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: item.icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(item.isDirectory ? Neon.cyan : Neon.purple)
                    .frame(width: 20)

                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundColor(Neon.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 6) {
                        Text(item.modeText)
                        Text(item.sizeText)
                        if item.isSymlink { Text("→ link") }
                    }
                    .font(.system(size: 8.5, weight: .regular, design: .monospaced))
                    .foregroundColor(Neon.textDim)
                }

                Spacer(minLength: 0)

                if item.isDirectory {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(Neon.textDim)
                }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Nạp dữ liệu

    private func refresh() {
        guard !browser.path.isEmpty else {
            entries = []
            listError = nil
            return
        }
        do {
            entries = try browser.list(browser.path)
            listError = nil
        } catch {
            entries = []
            listError = error.localizedDescription
        }
    }
}

// MARK: - Chi tiết tệp

struct FileDetailView: View {

    let item: FSItem

    @EnvironmentObject private var engine: AimEngine
    @Environment(\.dismiss) private var dismiss

    @State private var mode: ViewMode = .hex
    @State private var text: String = ""
    @State private var hex: String = ""
    @State private var loading = true
    @State private var note: String = ""
    @State private var shareItems: [Any]?
    @State private var findHex = ""
    @State private var replaceHex = ""
    @State private var replaceAll = false
    @State private var confirmDelete = false
    @State private var editable = false
    @State private var extracting = false

    enum ViewMode: String, CaseIterable {
        case hex = "HEX"
        case text = "VĂN BẢN"
    }

    var body: some View {
        NavigationView {
            ZStack {
                NeonBackground()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        infoCard
                        if item.isDirectory {
                            dirCard
                        } else {
                            contentCard
                            if isArchive { archiveCard }
                            byteCard
                            saveCard
                        }
                        if !note.isEmpty {
                            InlineNote(text: note, icon: "info.circle", tint: Neon.cyanDim)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 30)
                }
            }
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Đóng") { dismiss() }
                        .foregroundColor(Neon.cyan)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        shareItems = [URL(fileURLWithPath: item.path)]
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .foregroundColor(Neon.cyan)
                }
            }
        }
        .navigationViewStyle(.stack)
        .sheet(item: Binding(
            get: { shareItems.map(SharePayload.init) },
            set: { if $0 == nil { shareItems = nil } }
        )) { payload in
            ShareSheet(items: payload.items)
        }
        .onAppear(perform: load)
    }

    // MARK: Card

    private var isArchive: Bool {
        ["zip", "ipa"].contains(item.ext)
    }

    private var archiveCard: some View {
        NeonCard(title: "GIẢI NÉN", subtitle: "bóc gói ngay trên máy", icon: "archivebox.fill", accent: Neon.purple) {
            VStack(alignment: .leading, spacing: 9) {
                NeonButton(title: extracting ? "ĐANG GIẢI NÉN…" : "BÓC RA THƯ MỤC CẠNH BÊN",
                           icon: "arrow.down.doc.fill", tint: Neon.purple, filled: true) {
                    guard !extracting else { return }
                    extractArchive()
                }
                InlineNote(text: "Gói được bóc vào thư mục cùng tên + _extracted. Tệp nào lỗi sẽ bị bỏ qua và ghi rõ số lượng, không báo thành công khống.",
                           icon: "info.circle", tint: Neon.purple)
            }
        }
    }

    private func extractArchive() {
        extracting = true
        note = ""
        let src = URL(fileURLWithPath: item.path)
        guard let archive = ZipArchive(url: src) else {
            note = "Không mở được gói: không phải ZIP hợp lệ hoặc iOS chặn đọc."
            extracting = false
            return
        }

        let fm = FileManager.default
        let base = (item.path as NSString).deletingPathExtension + "_extracted"
        try? fm.createDirectory(atPath: base, withIntermediateDirectories: true)

        var ok = 0
        var skipped = 0
        var total: Int64 = 0
        let limit: Int64 = 900 * 1024 * 1024

        for entry in archive.entries {
            if entry.name.contains("..") { skipped += 1; continue }
            let dest = (base as NSString).appendingPathComponent(entry.name)
            if entry.isDirectory {
                try? fm.createDirectory(atPath: dest, withIntermediateDirectories: true)
                continue
            }
            guard total < limit, let data = try? archive.content(entry) else {
                skipped += 1
                continue
            }
            total += Int64(data.count)
            try? fm.createDirectory(atPath: (dest as NSString).deletingLastPathComponent,
                                    withIntermediateDirectories: true)
            do {
                try data.write(to: URL(fileURLWithPath: dest), options: .atomic)
                ok += 1
            } catch {
                skipped += 1
            }
        }

        note = "Đã bóc \(ok) tệp (\(FileBrowser.sizeString(total))) → \(base)"
        if skipped > 0 { note += " · bỏ qua \(skipped) mục lỗi/quá giới hạn" }
        extracting = false
    }

    private var infoCard: some View {
        NeonCard(title: "THÔNG TIN", subtitle: "đọc từ hệ thống tệp", icon: "info.circle") {
            VStack(spacing: 6) {
                KeyValueRow(key: "Đường dẫn", value: item.path)
                KeyValueRow(key: "Kích thước", value: item.sizeText)
                KeyValueRow(key: "Quyền", value: item.modeText)
                KeyValueRow(key: "Chủ sở hữu", value: item.owner)
                KeyValueRow(key: "Sửa lần cuối", value: item.dateText)
                KeyValueRow(key: "Đọc được", value: item.readable ? "CÓ" : "KHÔNG",
                            accent: item.readable ? Neon.ok : Neon.bad)
                KeyValueRow(key: "Ghi được", value: item.writable ? "CÓ" : "KHÔNG",
                            accent: item.writable ? Neon.ok : Neon.warn)
                if let t = item.linkTarget {
                    KeyValueRow(key: "Symlink →", value: t)
                }
            }
        }
    }

    private var dirCard: some View {
        NeonCard(title: "THƯ MỤC", subtitle: "dùng làm đích patch", icon: "folder.fill", accent: Neon.ok) {
            VStack(alignment: .leading, spacing: 10) {
                NeonButton(title: "ĐẶT LÀM ĐÍCH PATCH 3105", icon: "target", tint: Neon.ok, filled: true) {
                    engine.patchTargetPath = item.path
                    note = "Đã đặt đích patch: \(item.path)"
                }
                NeonButton(title: confirmDelete ? "BẤM LẦN NỮA ĐỂ XOÁ" : "XOÁ THƯ MỤC",
                           icon: "trash", tint: Neon.bad) {
                    if confirmDelete {
                        if FileBrowser.shared.delete(item) { dismiss() }
                        confirmDelete = false
                    } else {
                        confirmDelete = true
                    }
                }
            }
        }
    }

    private var contentCard: some View {
        NeonCard(title: "NỘI DUNG", subtitle: loading ? "đang đọc…" : "\(hex.count) ký tự hex", icon: "doc.text.magnifyingglass") {
            VStack(alignment: .leading, spacing: 10) {
                Picker("", selection: $mode) {
                    ForEach(ViewMode.allCases, id: \.self) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)

                if loading {
                    ProgressView().tint(Neon.cyan)
                } else if mode == .hex {
                    ScrollView(.horizontal, showsIndicators: true) {
                        Text(hex)
                            .font(.system(size: 9, weight: .regular, design: .monospaced))
                            .foregroundColor(Neon.ok)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 260)
                } else {
                    TextEditor(text: $text)
                        .font(.system(size: 10, weight: .regular, design: .monospaced))
                        .foregroundColor(Neon.text)
                        .frame(minHeight: 220)
                        .background(Neon.blackSoft)
                        .disabled(!item.writable)
                }
                if mode == .text {
                    Toggle("Cho sửa", isOn: $editable)
                        .toggleStyle(SwitchToggleStyle(tint: Neon.cyan))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundColor(Neon.textDim)
                }
            }
        }
    }

    private var byteCard: some View {
        NeonCard(title: "SỬA BYTE", subtitle: "tìm & thay nhị phân", icon: "hammer.fill", accent: Neon.magenta) {
            VStack(alignment: .leading, spacing: 9) {
                field("Chuỗi cần tìm (HEX)", text: $findHex)
                field("Thay bằng (HEX)", text: $replaceHex)
                Toggle("Thay tất cả", isOn: $replaceAll)
                    .toggleStyle(SwitchToggleStyle(tint: Neon.magenta))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundColor(Neon.textDim)

                HStack(spacing: 8) {
                    NeonButton(title: "TÌM", icon: "magnifyingglass", tint: Neon.cyan) {
                        run(apply: false)
                    }
                    NeonButton(title: "THAY & GHI", icon: "square.and.arrow.down", tint: Neon.magenta, filled: true) {
                        run(apply: true)
                    }
                }
                InlineNote(text: "Dùng đúng số byte. Ví dụ tìm 41 42 43 thay bằng 58 59 5A. Muốn thay bằng chuỗi dài/ngắn hơn vẫn được, app ghi lại cả tệp.",
                           icon: "exclamationmark.triangle", tint: Neon.warn)
            }
        }
    }

    private var saveCard: some View {
        NeonCard(title: "GHI TỆP", subtitle: mode == .text ? "lưu nội dung văn bản" : "chỉ dùng khi sửa văn bản",
                 icon: "square.and.arrow.down.fill", accent: Neon.ok) {
            VStack(spacing: 8) {
                NeonButton(title: "LƯU NỘI DUNG", icon: "checkmark.circle.fill", tint: Neon.ok, filled: true) {
                    guard editable else {
                        note = "Bật \"Cho sửa\" trước khi lưu."
                        return
                    }
                    guard let data = text.data(using: .utf8) else {
                        note = "Nội dung không mã hoá được UTF-8."
                        return
                    }
                    do {
                        try FileBrowser.shared.write(path: item.path, data: data)
                        note = "Đã ghi \(data.count) byte vào tệp."
                    } catch {
                        note = error.localizedDescription
                    }
                }
                NeonButton(title: confirmDelete ? "BẤM LẦN NỮA ĐỂ XOÁ" : "XOÁ TỆP", icon: "trash", tint: Neon.bad) {
                    if confirmDelete {
                        if FileBrowser.shared.delete(item) { dismiss() }
                        confirmDelete = false
                    } else {
                        confirmDelete = true
                    }
                }
            }
        }
    }

    private func field(_ title: String, text binding: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                .foregroundColor(Neon.textDim)
            TextField("", text: binding)
                .font(.system(size: 11, weight: .regular, design: .monospaced))
                .foregroundColor(Neon.text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .padding(8)
                .background(Neon.blackSoft, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Neon.cardStroke, lineWidth: 1))
        }
    }

    // MARK: Hành động

    private func load() {
        loading = true
        do {
            let blob = try FileBrowser.shared.read(path: item.path, limit: 512 * 1024)
            hex = FileBrowser.hexDump(blob.data, limit: 4096)
            if let s = String(data: blob.data, encoding: .utf8) {
                text = s
            } else {
                text = "(tệp nhị phân — không đọc được dạng UTF-8)"
            }
            note = blob.truncated ? "Tệp lớn hơn 512 KB, chỉ nạp phần đầu để xem. Sửa byte vẫn thao tác trên toàn tệp." : ""
        } catch {
            hex = ""
            text = ""
            note = error.localizedDescription
        }
        loading = false
    }

    private func run(apply: Bool) {
        guard let find = FileBrowser.parseHex(findHex), !find.isEmpty else {
            note = "Chuỗi cần tìm không hợp lệ. Nhập dạng HEX, ví dụ 41 42 43."
            return
        }
        let rep = FileBrowser.parseHex(replaceHex) ?? Data()
        do {
            let result = try FileBrowser.shared.replaceBytes(path: item.path,
                                                              find: find,
                                                              replace: rep,
                                                              all: replaceAll,
                                                              apply: apply)
            if result.matches.isEmpty {
                note = "Không tìm thấy chuỗi này trong tệp. Không ghi gì cả."
            } else if result.written {
                note = "Đã thay \(result.matches.count) chỗ · tệp mới \(result.bytes) byte."
                load()
            } else {
                let offsets = result.matches.prefix(8).map { String(format: "0x%X", $0) }.joined(separator: ", ")
                note = "Tìm thấy \(result.matches.count) chỗ: \(offsets)\(result.matches.count > 8 ? " …" : "")"
            }
        } catch {
            note = error.localizedDescription
        }
    }
}

// MARK: - Ổn định cho sheet

private struct SharePayload: Identifiable {
    let items: [Any]
    var id: String { "\(items.count)-\(String(describing: items.first))" }

    init(_ items: [Any]) { self.items = items }
}

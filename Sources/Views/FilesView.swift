//
//  FilesView.swift
//  PEDINHIOS AIMLOCK
//
//  Người dùng chọn tệp bằng Files (UIDocumentPicker) rồi app quản lý trong thư mục riêng.
//  Chỉ nhận những đuôi tệp đã khai báo; tệp khác bị từ chối và báo rõ.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Chọn tệp

struct DocumentPicker: UIViewControllerRepresentable {

    var onPick: ([URL]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.item], asCopy: false)
        picker.allowsMultipleSelection = true
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onPick: ([URL]) -> Void
        init(onPick: @escaping ([URL]) -> Void) { self.onPick = onPick }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }
    }
}

// MARK: - Chia sẻ tệp

struct ShareSheet: UIViewControllerRepresentable {
    var items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - Màn hình

struct FilesView: View {

    @EnvironmentObject private var vault: FileVault
    var onMenu: () -> Void

    @State private var showPicker = false
    @State private var shareItems: [Any]?
    @State private var confirmClear = false

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(subtitle: "TỆP · \(vault.files.count) mục", onMenu: onMenu)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    pickCard
                    listCard
                    rulesCard
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 28)
            }
        }
        .sheet(isPresented: $showPicker) {
            DocumentPicker { urls in
                vault.importFiles(from: urls)
            }
        }
        .sheet(item: Binding(
            get: { shareItems.map(SharePayload.init) },
            set: { if $0 == nil { shareItems = nil } }
        )) { payload in
            ShareSheet(items: payload.items)
        }
    }

    private var pickCard: some View {
        NeonCard(title: "CHỌN TỆP", subtitle: "Mở bằng ứng dụng Files", icon: "folder.badge.plus") {
            VStack(alignment: .leading, spacing: 10) {
                NeonButton(title: "CHỌN TỆP TỪ FILES", icon: "plus.circle.fill", tint: Neon.cyan, filled: true) {
                    showPicker = true
                }
                Text("Đuôi được nhận: " + FileVault.allowedExtensions.sorted().prefix(10).joined(separator: ", ") + " …")
                    .font(.system(size: 10, weight: .regular, design: .rounded))
                    .foregroundColor(Neon.textDim)
                if !vault.lastMessage.isEmpty {
                    InlineNote(text: vault.lastMessage, icon: "info.circle", tint: Neon.cyan)
                }
            }
        }
    }

    private var listCard: some View {
        NeonCard(title: "TỆP ĐÃ NẠP", subtitle: ByteCountFormatter.string(fromByteCount: vault.totalSize(), countStyle: .file),
                 icon: "tray.full") {
            VStack(spacing: 0) {
                if vault.files.isEmpty {
                    InlineNote(text: "Chưa có tệp nào. Bấm nút phía trên để chọn từ Files (iCloud Drive, Trên iPhone, Drive…).",
                               icon: "tray")
                } else {
                    ForEach(vault.files) { file in
                        HStack(spacing: 10) {
                            Image(systemName: file.isPatch ? "shippingbox.fill" : "doc.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(file.isPatch ? Neon.magenta : Neon.cyan)
                                .frame(width: 22)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(file.name)
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundColor(Neon.text)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text("\(file.sizeText) · \(file.dateText)")
                                    .font(.system(size: 9.5, weight: .regular, design: .rounded))
                                    .foregroundColor(Neon.textDim)
                            }
                            Spacer(minLength: 6)

                            Button {
                                shareItems = [file.url]
                            } label: {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(Neon.textDim)
                                    .frame(width: 30, height: 30)
                            }
                            .buttonStyle(.plain)

                            Button {
                                vault.delete(file)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(Neon.bad.opacity(0.85))
                                    .frame(width: 30, height: 30)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 5)
                    }

                    Divider().background(Color.white.opacity(0.06)).padding(.vertical, 6)

                    NeonButton(title: confirmClear ? "BẤM LẦN NỮA ĐỂ XOÁ HẾT" : "XOÁ TẤT CẢ TỆP",
                               icon: "trash", tint: Neon.bad, filled: confirmClear) {
                        if confirmClear {
                            vault.deleteAll()
                            confirmClear = false
                        } else {
                            confirmClear = true
                        }
                    }
                }
            }
        }
    }

    private var rulesCard: some View {
        NeonCard(title: "CÁCH HOẠT ĐỘNG", subtitle: nil, icon: "text.alignleft") {
            VStack(alignment: .leading, spacing: 7) {
                InlineNote(text: "Tệp bạn chọn được sao chép vào thư mục riêng của app, nên bản gốc trong Files không bị sửa hay xoá.")
                InlineNote(text: "Gói .3105 nạp ở đây sẽ xuất hiện ngay trong mục PATCH 3105.")
                InlineNote(text: "Tệp sai đuôi bị từ chối và app ghi rõ tên tệp bị bỏ, không im lặng bỏ qua.")
            }
        }
    }
}

private struct SharePayload: Identifiable {
    let id = UUID()
    let items: [Any]
    init(_ items: [Any]) { self.items = items }
}

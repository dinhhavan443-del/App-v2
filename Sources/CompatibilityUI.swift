//
//  CompatibilityUI.swift
//  PEDINHIOS AIMLOCK
//
//  UIKit bridges and read-only bundle inventory used by the SwiftUI screens.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct DocumentPicker: UIViewControllerRepresentable {
    var onPick: ([URL]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void

        init(onPick: @escaping ([URL]) -> Void) {
            self.onPick = onPick
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onPick([])
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Kiểm kê thư viện theo hai nguồn tách biệt:
/// 1) Bundle.main: được đóng gói cùng bản cài PEDINHIOS.
/// 2) Kho PEDINHIOS: người dùng đã nhập thủ công từ Files.
/// Không nạp dylib, không inject và không suy ra quyền kernel từ việc có tệp.
enum KernelLibraryProbe {
    struct Library: Identifiable {
        let name: String
        let stateText: String
        let url: URL?
        let isReadable: Bool
        let detail: String

        var id: String { name }
    }

    @MainActor
    static func inspect() -> [Library] {
        // Các tên cần kiểm tra luôn xuất hiện, kể cả khi chưa có tệp.
        let names = [
            "KernelPatch.dylib",
            "libkernel.dylib",
            "libxpf.dylib",
            "libgrabkernel2.dylib"
        ]

        let imported = FileVault.shared.files
        return names.map { name in
            let base = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension

            if let bundledURL = Bundle.main.url(forResource: base, withExtension: ext) {
                let readable = FileManager.default.isReadableFile(atPath: bundledURL.path)
                return Library(
                    name: name,
                    stateText: readable ? "ĐÃ ĐÓNG GÓI" : "KHÔNG ĐỌC ĐƯỢC",
                    url: bundledURL,
                    isReadable: readable,
                    detail: readable
                        ? "Tìm thấy trong Bundle.main của PEDINHIOS. Tệp chưa được nạp hay thực thi."
                        : "Có trong Bundle.main nhưng không đọc được."
                )
            }

            if let file = imported.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                let readable = FileManager.default.isReadableFile(atPath: file.path)
                return Library(
                    name: name,
                    stateText: readable ? "ĐÃ NHẬP FILES" : "ĐÃ NHẬP · LỖI ĐỌC",
                    url: file.url,
                    isReadable: readable,
                    detail: readable
                        ? "Đã sao chép vào kho riêng PEDINHIOS (\(file.sizeText)). Không nằm trong Bundle.main và không được tự nạp."
                        : "Có bản trong kho riêng nhưng không đọc được."
                )
            }

            return Library(
                name: name,
                stateText: "CHƯA TÌM THẤY",
                url: nil,
                isReadable: false,
                detail: "Không thấy trong Bundle.main hoặc kho tệp đã nhập từ Files."
            )
        }
    }
}

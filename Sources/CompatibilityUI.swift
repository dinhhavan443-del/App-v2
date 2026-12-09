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

/// Chỉ kiểm tra các thư viện đã được đóng gói bên trong app hiện tại.
/// Không nạp dylib và không dò tiến trình của ứng dụng khác.
enum KernelLibraryProbe {
    struct Library: Identifiable {
        let name: String
        let stateText: String
        let url: URL?
        let isReadable: Bool
        let detail: String

        var id: String { name }
    }

    static func inspect() -> [Library] {
        let names = ["libxpf.dylib", "KernelPatch.dylib", "libkernel.dylib"]
        return names.map { name in
            let url = Bundle.main.url(forResource: (name as NSString).deletingPathExtension,
                                      withExtension: (name as NSString).pathExtension)
            guard let url else {
                return Library(name: name,
                               stateText: "CHƯA ĐÓNG GÓI",
                               url: nil,
                               isReadable: false,
                               detail: "Không tìm thấy thư viện này trong Bundle.main.")
            }
            let readable = FileManager.default.isReadableFile(atPath: url.path)
            return Library(name: name,
                           stateText: readable ? "CÓ TỆP" : "KHÔNG ĐỌC ĐƯỢC",
                           url: url,
                           isReadable: readable,
                           detail: readable ? "Tệp nằm trong gói ứng dụng; chưa được nạp hay thực thi." : "Có đường dẫn nhưng iOS không cho đọc tệp.")
        }
    }
}

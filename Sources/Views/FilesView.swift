//
//  FilesView.swift
//  PEDINHIOS AIMLOCK
//
//  Hiển thị các tệp được đóng gói bên trong chính ứng dụng đã cài.
//  Không yêu cầu người dùng mở Files hoặc tự tìm tệp trên iPhone.
//

import SwiftUI

struct FilesView: View {

    @EnvironmentObject private var vault: FileVault
    var onMenu: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(subtitle: "TỆP ỨNG DỤNG · \\(vault.bundledFiles.filter { !$0.isDirectory }.count) mục", onMenu: onMenu)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    statusCard
                    bundledFilesCard
                    explanationCard
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 28)
            }
        }
        .onAppear {
            vault.scanAppBundle()
        }
    }

    private var statusCard: some View {
        NeonCard(title: "KIỂM TRA GÓI ỨNG DỤNG", subtitle: "Các tệp được cài cùng PEDINHIOS", icon: "app.badge.checkmark") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(Neon.ok)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("GÓI ỨNG DỤNG HIỆN TẠI")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundColor(Neon.text)
                        Text("Đang quét Bundle.main của PEDINHIOS, không cần chọn tệp từ Files.")
                            .font(.system(size: 10, design: .rounded))
                            .foregroundColor(Neon.textDim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Divider().background(Color.white.opacity(0.08))
                InlineNote(text: vault.bundleScanMessage, icon: "doc.text.magnifyingglass", tint: Neon.cyan)
                NeonButton(title: "QUÉT LẠI TỆP ỨNG DỤNG", icon: "arrow.clockwise", tint: Neon.cyan, filled: false) {
                    vault.scanAppBundle()
                }
            }
        }
    }

    private var bundledFilesCard: some View {
        NeonCard(title: "TỆP ĐÃ ĐÓNG GÓI", subtitle: "Chỉ đọc · nằm trong bản cài PEDINHIOS", icon: "shippingbox") {
            VStack(alignment: .leading, spacing: 0) {
                if vault.bundledFiles.isEmpty {
                    InlineNote(text: "Chưa tìm thấy tài nguyên trong gói ứng dụng hoặc iOS không cho phép liệt kê.", icon: "exclamationmark.triangle", tint: Neon.warn)
                } else {
                    ForEach(vault.bundledFiles) { file in
                        HStack(alignment: .top, spacing: 9) {
                            Image(systemName: iconName(for: file))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(file.ext == "dylib" ? Neon.magenta : (file.ext == "3105" ? Neon.cyan : Neon.textDim))
                                .frame(width: 22)
                                .padding(.top, 2)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(file.name)
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundColor(Neon.text)
                                    .lineLimit(2)
                                    .textSelection(.enabled)
                                Text(file.relativePath)
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundColor(Neon.textDim)
                                    .lineLimit(2)
                                    .textSelection(.enabled)
                                Text("\(file.kindText) · \(file.sizeText)")
                                    .font(.system(size: 9, design: .rounded))
                                    .foregroundColor(Neon.cyan.opacity(0.85))
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "lock.fill")
                                .font(.system(size: 9))
                                .foregroundColor(Neon.textDim)
                                .padding(.top, 3)
                        }
                        .padding(.vertical, 8)

                        if file.id != vault.bundledFiles.last?.id {
                            Divider().background(Color.white.opacity(0.06))
                        }
                    }
                }
            }
        }
    }

    private var explanationCard: some View {
        NeonCard(title: "LƯU Ý QUAN TRỌNG", subtitle: nil, icon: "info.circle") {
            VStack(alignment: .leading, spacing: 7) {
                InlineNote(text: "Đây là danh sách tệp nằm trong chính gói PEDINHIOS đã cài từ App Store hoặc nguồn phân phối.")
                InlineNote(text: "Các tệp trong app bundle là chỉ đọc. Muốn thêm thư viện hoặc tài nguyên mới, nhà phát triển phải đóng gói chúng vào bản build rồi phát hành/cài đặt lại app.")
                InlineNote(text: "iOS không cho ứng dụng tự đọc thư mục riêng hoặc tệp cài đặt của game và ứng dụng khác.", icon: "lock.fill", tint: Neon.warn)
            }
        }
    }

    private func iconName(for file: BundledAppFile) -> String {
        if file.isDirectory { return "folder.fill" }
        switch file.ext {
        case "dylib": return "shippingbox.fill"
        case "3105": return "doc.zipper"
        case "json", "plist": return "curlybraces"
        case "png", "jpg", "jpeg", "webp": return "photo"
        default: return "doc.fill"
        }
    }
}

//
//  LabView.swift
//  PEDINHIOS AIMLOCK
//
//  IPA LAB — màn hình làm việc thật trên gói .ipa:
//  mở gói, xem cấu trúc, xem chỗ chứa payload, sửa byte, nhúng dylib, xuất gói chưa ký.
//

import SwiftUI
import UIKit

struct LabView: View {
    var onMenu: () -> Void = {}

    @ObservedObject private var lab = IPALab.shared
    @ObservedObject private var power = PowerGuard.shared

    @State private var showIPAPicker = false
    @State private var showDylibPicker = false
    @State private var showShare = false

    @State private var entryName = ""
    @State private var findHex = ""
    @State private var replaceHex = ""

    @State private var dylibRemotePath = ""
    @State private var injectLC = true
    @State private var dryRun = "chưa kiểm tra"

    @State private var alertText: String?
    @State private var showAlert = false

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(subtitle: "IPA LAB · chưa ký là chưa cài được", onMenu: onMenu)

            ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                packageCard
                if let s = lab.summary {
                    infoCard(s)
                    payloadCard(s)
                }
                if lab.hasPackage {
                    patchCard
                    dylibCard
                    exportCard
                }
                limitsCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 40)
            }
        }
        .background(Neon.black.ignoresSafeArea())
        .sheet(isPresented: $showIPAPicker) {
            DocumentPicker { urls in
                guard let first = urls.first else { return }
                lab.open(first)
            }
        }
        .sheet(isPresented: $showDylibPicker) {
            DocumentPicker { urls in
                guard let first = urls.first else { return }
                let name = first.lastPathComponent
                if dylibRemotePath.isEmpty, let s = lab.summary {
                    dylibRemotePath = "\(s.appPath)/Frameworks/\(name)"
                }
                let report = lab.embedDylib(from: first, remotePath: dylibRemotePath, injectLoadCommand: injectLC)
                flush(report)
            }
        }
        .sheet(isPresented: $showShare) {
            if let url = lab.exportedURL {
                ShareSheet(items: [url])
            }
        }
        .alert(isPresented: $showAlert) {
            Alert(title: Text("IPA LAB"), message: Text(alertText ?? ""), dismissButton: .default(Text("OK")))
        }
        .onChange(of: lab.summary?.executable ?? "") { exe in
            if let s = lab.summary, !exe.isEmpty, exe != "—" {
                entryName = "\(s.appPath)/\(exe)"
            }
        }
    }

    private func flush(_ report: IPALab.PatchReport) {
        alertText = report.message
        showAlert = true
    }

    // MARK: - Gói

    private var packageCard: some View {
        NeonCard(title: "Gói IPA", subtitle: "Mở gói bằng Files — đọc cấu trúc thật", icon: "shippingbox.fill") {
            VStack(spacing: 10) {
                KeyValueRow(key: "Tệp nguồn", value: lab.sourceName.isEmpty ? "—" : lab.sourceName)
                KeyValueRow(key: "Dung lượng", value: lab.sourceSize == 0 ? "—" : bytes(lab.sourceSize))
                KeyValueRow(key: "Bản đang sửa", value: lab.workingName.isEmpty ? "—" : lab.workingName, accent: Neon.cyan)

                HStack(spacing: 8) {
                    StatusPill(text: lab.busy ? "ĐANG CHẠY" : (lab.hasPackage ? "ĐÃ NẠP" : "CHƯA NẠP"),
                               level: lab.busy ? .warn : (lab.hasPackage ? .ok : .idle),
                               pulsing: lab.busy)
                    Spacer()
                    if lab.hasPackage {
                        Text(bytes(lab.workingSize))
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundColor(Neon.textDim)
                    }
                }

                Text(lab.statusLine)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundColor(Neon.textDim)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 10) {
                    LabButton(title: "CHỌN .IPA", icon: "folder.badge.plus", accent: Neon.cyan, disabled: lab.busy) {
                        showIPAPicker = true
                    }
                    LabButton(title: "ĐẶT LẠI", icon: "arrow.counterclockwise", accent: Neon.warn, disabled: lab.busy) {
                        lab.reset()
                        entryName = ""
                        alertText = "Đã xoá bản đang sửa và tệp tạm."
                        showAlert = true
                    }
                }
            }
        }
    }

    // MARK: - Thông tin

    private func infoCard(_ s: IPASummary) -> some View {
        NeonCard(title: "Cấu trúc gói", subtitle: s.bundleID, icon: "doc.text.magnifyingglass", accent: Neon.purple) {
            VStack(spacing: 8) {
                KeyValueRow(key: "Tên app", value: s.displayName)
                KeyValueRow(key: "Bundle ID", value: s.bundleID)
                KeyValueRow(key: "Phiên bản", value: "\(s.version) (\(s.build))")
                KeyValueRow(key: "iOS tối thiểu", value: s.minOS)
                KeyValueRow(key: "Kiến trúc", value: s.archText)
                KeyValueRow(key: "Binary mã hoá", value: s.encryptedText,
                            accent: s.encrypted == true ? Neon.bad : Neon.ok)
                KeyValueRow(key: "Header trống", value: s.freeHeader.map { "\($0) byte" } ?? "—")
                KeyValueRow(key: "Số mục trong gói", value: "\(s.entryCount)")
                KeyValueRow(key: "Dylib khai báo", value: "\(s.dylibs.count)")

                ForEach(s.notes, id: \.self) { n in
                    Text("• \(n)")
                        .font(.system(size: 10.5, weight: .regular, design: .rounded))
                        .foregroundColor(Neon.textDim)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: - Payload

    private func payloadCard(_ s: IPASummary) -> some View {
        NeonCard(title: "Chỗ chứa payload trong gói",
                 subtitle: "Đường dẫn tìm thấy thật trong gói này",
                 icon: "point.topleft.down.curvedto.point.bottomright.up",
                 accent: Neon.magenta) {
            VStack(alignment: .leading, spacing: 8) {
                if s.payloadPaths.isEmpty {
                    Text("Không thấy tên thư mục quen thuộc (ContentCache / Compulsory / .3105…) trong gói này.")
                        .font(.system(size: 11, design: .rounded))
                        .foregroundColor(Neon.textDim)
                } else {
                    ForEach(s.payloadPaths, id: \.self) { p in
                        Button {
                            UIPasteboard.general.string = p
                            alertText = "Đã sao chép đường dẫn:\n\(p)"
                            showAlert = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 9, weight: .bold))
                                Text(p)
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 0)
                            }
                            .foregroundColor(Neon.cyanDim)
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text("Đây là đường dẫn bên trong gói .ipa. Container của Free Fire đang cài trên máy là thư mục khác và bị iOS khoá — xem mục cuối màn này.")
                    .font(.system(size: 10, design: .rounded))
                    .foregroundColor(Neon.textDim)
            }
        }
    }

    // MARK: - Sửa byte

    private var patchCard: some View {
        NeonCard(title: "Sửa byte trong gói", subtitle: "Tìm và thay chuỗi hex, ghi ra gói mới", icon: "scissors", accent: Neon.warn) {
            VStack(alignment: .leading, spacing: 10) {
                LabField(title: "Mục cần sửa", placeholder: "Payload/App.app/AppBinary", text: $entryName)
                LabField(title: "Chuỗi cần tìm (hex)", placeholder: "1F 8B 08 00", text: $findHex)
                LabField(title: "Thay bằng (hex)", placeholder: "00 00 00 00", text: $replaceHex)

                HStack(spacing: 10) {
                    LabButton(title: "ĐẾM", icon: "number", accent: Neon.cyan) {
                        guard let f = hexData(findHex) else { alertText = "Chuỗi hex không hợp lệ."; showAlert = true; return }
                        let n = lab.countMatches(entry: entryName, find: f)
                        alertText = n == 0 ? "Không tìm thấy mẫu trong mục này." : "Tìm thấy \(n) chỗ khớp."
                        showAlert = true
                    }
                    LabButton(title: "THAY THẾ", icon: "arrow.left.arrow.right", accent: Neon.magenta) {
                        guard let f = hexData(findHex), let r = hexData(replaceHex) else {
                            alertText = "Chuỗi hex không hợp lệ."; showAlert = true; return
                        }
                        let report = lab.patchBytes(entry: entryName, find: f, replace: r)
                        flush(report)
                    }
                }
            }
        }
    }

    // MARK: - Dylib

    private var dylibCard: some View {
        NeonCard(title: "Nhúng dylib", subtitle: "Thêm tệp và chèn lệnh load vào binary", icon: "shippingbox.and.arrow.backward.fill", accent: Neon.purple) {
            VStack(alignment: .leading, spacing: 10) {
                LabField(title: "Đích trong gói", placeholder: "Payload/App.app/Frameworks/x.dylib", text: $dylibRemotePath)
                ToggleRow(title: "Chèn LC_LOAD_DYLIB",
                          detail: dryRun,
                          icon: "link",
                          isOn: $injectLC,
                          accent: Neon.purple)

                HStack(spacing: 10) {
                    LabButton(title: "KIỂM TRA CHỖ", icon: "ruler", accent: Neon.cyan) {
                        let name = (dylibRemotePath as NSString).lastPathComponent
                        dryRun = lab.dryRunLoadCommand(dylibName: name.isEmpty ? "x.dylib" : name)
                        alertText = "Header: \(dryRun)"
                        showAlert = true
                    }
                    LabButton(title: "CHỌN DYLIB", icon: "square.and.arrow.down", accent: Neon.ok, disabled: lab.busy) {
                        showDylibPicker = true
                    }
                }

                Text("Nhúng dylib chỉ có tác dụng khi gói được cài trong môi trường cho phép chạy dylib chưa ký. Trên máy thường, iOS bỏ qua bước này — app không giả vờ là đã chạy.")
                    .font(.system(size: 10, design: .rounded))
                    .foregroundColor(Neon.textDim)
            }
        }
    }

    // MARK: - Xuất

    private var exportCard: some View {
        NeonCard(title: "Xuất gói", subtitle: "IPA chưa ký — ký lại trước khi cài", icon: "square.and.arrow.up", accent: Neon.ok) {
            VStack(alignment: .leading, spacing: 10) {
                if let out = lab.exportedURL {
                    KeyValueRow(key: "Tệp đã xuất", value: out.lastPathComponent, accent: Neon.ok)
                }
                HStack(spacing: 10) {
                    LabButton(title: "XUẤT IPA", icon: "tray.and.arrow.down", accent: Neon.ok) {
                        if lab.export() != nil {
                            showShare = true
                        } else {
                            alertText = "Chưa có gì để xuất."
                            showAlert = true
                        }
                    }
                    LabButton(title: "CHIA SẺ", icon: "square.and.arrow.up.on.square", accent: Neon.cyan,
                              disabled: lab.exportedURL == nil) {
                        showShare = true
                    }
                }
                Text("Gói xuất ra là bản chưa ký. Cài bằng Sideloadly / ESign / TrollStore (máy có hỗ trợ).")
                    .font(.system(size: 10, design: .rounded))
                    .foregroundColor(Neon.textDim)
            }
        }
    }

    // MARK: - Giới hạn

    private var limitsCard: some View {
        NeonCard(title: "Giới hạn thật", subtitle: "Đọc kỹ trước khi thắc mắc", icon: "exclamationmark.triangle.fill", accent: Neon.bad) {
            VStack(alignment: .leading, spacing: 8) {
                bullet("App này KHÔNG ghi vào container của Free Fire đang cài. iOS sandbox chặn việc đó với app ký thường — không phải lỗi của app.")
                bullet("Vì vậy không có nút nào báo “đã kết nối thành công” khi thật ra chưa kết nối.")
                bullet("Muốn thấy hiệu lực trong game: dùng gói .ipa đã sửa ở đây rồi cài bằng môi trường cho phép (TrollStore / jailbreak / chứng chỉ dev có entitlement).")
                bullet("Header chỉ chèn thêm lệnh load khi còn chỗ trống thật. Không đủ chỗ thì app báo đúng số byte thiếu, không cắt dữ liệu.")
                bullet("Sau khi sửa binary, chữ ký cũ mất hiệu lực — luôn phải ký lại.")
            }
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text("•").foregroundColor(Neon.bad)
            Text(text)
                .font(.system(size: 10.5, design: .rounded))
                .foregroundColor(Neon.textDim)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Helpers

    private func bytes(_ n: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file)
    }

    private func hexData(_ s: String) -> Data? {
        let cleaned = s.replacingOccurrences(of: "0x", with: " ")
            .replacingOccurrences(of: "<", with: " ")
            .replacingOccurrences(of: ">", with: " ")
        let parts = cleaned.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "-" })
        guard !parts.isEmpty else { return nil }
        var out = Data()
        for p in parts {
            guard p.count <= 2, let v = UInt8(p, radix: 16) else { return nil }
            out.append(v)
        }
        return out
    }
}

// MARK: - Thành phần nhỏ

struct LabButton: View {
    var title: String
    var icon: String
    var accent: Color = Neon.cyan
    var disabled: Bool = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 10, weight: .bold))
                Text(title).font(.system(size: 10.5, weight: .heavy, design: .rounded)).tracking(0.8)
            }
            .foregroundColor(disabled ? Neon.textDim : accent)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(accent.opacity(disabled ? 0.04 : 0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(accent.opacity(disabled ? 0.12 : 0.45), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

struct LabField: View {
    var title: String
    var placeholder: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title.uppercased())
                .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                .tracking(1.2)
                .foregroundColor(Neon.textDim)
            TextField(placeholder, text: $text)
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .foregroundColor(Neon.text)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(Neon.blackSoft.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                )
        }
    }
}

//
//  Fl0rkView.swift
//  PEDINHIOS AIMLOCK · FL0RK CORE
//
//  Màn hình chính của tầng engine: nói thật máy này có gì, attach tiến trình,
//  xem image, giải symbol, đọc thử bộ nhớ.
//
//  Không ô nào hiện số bịa: chưa attach thì hiện "chưa attach", lỗi thì hiện mã lỗi thật.
//

import SwiftUI

struct Fl0rkView: View {

    @EnvironmentObject private var core: Fl0rkCore
    @EnvironmentObject private var engine: AimEngine
    var onMenu: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(subtitle: "FL0RK CORE · tầng engine", onMenu: onMenu)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    capabilityCard
                    licenseCard
                    attachCard
                    imageCard
                    symbolCard
                    readCard
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 28)
            }
        }
    }

    // MARK: Khả năng máy

    private var capabilityCard: some View {
        NeonCard(title: "Máy này có gì", subtitle: "đọc trực tiếp từ lời gọi hệ thống", icon: "cpu") {
            VStack(spacing: 8) {
                row("Kiến trúc", core.probeInfo["arch"] as? String ?? "?", .idle)

                if let note = core.probeInfo["note"] as? String {
                    Text(note)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundColor(Neon.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                row("task_for_pid", boolText("has_task_for_pid"), boolLevel("has_task_for_pid"))
                row("sandbox_extension_consume", boolText("has_sandbox"), boolLevel("has_sandbox"))
                row("fileport_makeport", boolText("has_fileport"), boolLevel("has_fileport"))
                row("Quyền hiện tại", boolText("entitled"), boolLevel("entitled"))

                Button {
                    core.probeNow()
                } label: {
                    Label("DÒ LẠI", systemImage: "arrow.clockwise")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .tracking(1.2)
                        .foregroundColor(Neon.cyan)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Neon.cyan.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Neon.cyan.opacity(0.4), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Cổng bản quyền

    private var licenseCard: some View {
        NeonCard(title: "Cổng bản quyền",
                 subtitle: "khoá gắn với máy — đổi máy là khoá cũ hết hiệu lực",
                 icon: "key.fill",
                 accent: core.licensed ? Neon.ok : Neon.warn) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Mã máy")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundColor(Neon.textDim)
                    Spacer()
                    Text(core.deviceCode)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(Neon.cyan)
                        .textSelection(.enabled)
                }

                HStack {
                    StatusPill(text: core.licensed ? "ĐÃ MỞ" : "ĐANG KHOÁ",
                               level: core.licensed ? .ok : .warn,
                               pulsing: core.licensed)
                    Spacer()
                    if core.licensed {
                        Button("KHOÁ LẠI") { core.lockLicense() }
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .foregroundColor(Neon.bad)
                    }
                }

                if !core.licensed {
                    HStack(spacing: 8) {
                        TextField("Nhập khoá FL0RK-…", text: $core.keyText)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 9)
                            .background(Color.white.opacity(0.05),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                        Button("MỞ") { core.activateLicense() }
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .foregroundColor(Neon.black)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(Neon.brand, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }

                Text("Khoá kiểm cục bộ trên máy này. Muốn cấp khoá theo máy chủ thì thay hàm activateLicense bằng lời gọi mạng — chỗ đó đã tách riêng một hàm.")
                    .font(.system(size: 10, weight: .regular, design: .rounded))
                    .foregroundColor(Neon.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Attach

    private var attachCard: some View {
        NeonCard(title: "Gắn tiến trình",
                 subtitle: "task_for_pid → giữ task port",
                 icon: "link",
                 accent: neonForAttachment) {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    TextField("pid (ví dụ \(core.probeInfo["pid"] as? Int ?? 0))", text: $core.pidText)
                        .keyboardType(.numberPad)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .background(Color.white.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    Button(core.isAttached ? "ĐÓNG" : "GẮN") {
                        if core.isAttached { core.detach() } else { core.attach() }
                    }
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundColor(core.isAttached ? Neon.bad : Neon.black)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(
                        Group {
                            if core.isAttached {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Neon.bad.opacity(0.16))
                            } else {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Neon.brand)
                            }
                        }
                    )
                }

                switch core.attachment {
                case .idle:
                    Text("Chưa gắn tiến trình nào. Đọc bộ nhớ sẽ báo đúng là chưa có quyền.")
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundColor(Neon.textDim)
                        .frame(maxWidth: .infinity, alignment: .leading)
                case .attached(let pid):
                    HStack {
                        StatusPill(text: "PID \(pid) · ĐÃ GẮN", level: .ok, pulsing: true)
                        Spacer()
                        Text("task port đang mở")
                            .font(.system(size: 10, design: .rounded))
                            .foregroundColor(Neon.textDim)
                    }
                case .failed(let message):
                    Text(message)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundColor(Neon.bad)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: Image

    private var imageCard: some View {
        NeonCard(title: "Image đã nạp",
                 subtitle: core.isAttached ? "tiến trình \(core.targetPID)" : "app này",
                 icon: "square.stack.3d.up") {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    TextField("Lọc theo tên…", text: $core.imageFilter)
                        .font(.system(size: 12, design: .rounded))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    Button {
                        core.reloadImages()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Neon.cyan)
                            .frame(width: 36, height: 34)
                            .background(Neon.cyan.opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                if core.filteredImages.isEmpty {
                    Text("Không có image nào khớp.")
                        .font(.system(size: 11, design: .rounded))
                        .foregroundColor(Neon.textDim)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(spacing: 0) {
                        ForEach(core.filteredImages.prefix(60)) { row in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(row.name)
                                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                        .foregroundColor(Neon.text)
                                        .lineLimit(1)
                                    Spacer(minLength: 6)
                                    if row.local {
                                        Text("APP NÀY")
                                            .font(.system(size: 8, weight: .heavy, design: .rounded))
                                            .foregroundColor(Neon.purple)
                                    }
                                }
                                Text(String(format: "base 0x%llX · slide 0x%llX", row.base, row.slide))
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundColor(Neon.textDim)
                            }
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .overlay(
                                Rectangle()
                                    .fill(Color.white.opacity(0.06))
                                    .frame(height: 1),
                                alignment: .bottom
                            )
                        }
                    }
                }
            }
        }
    }

    // MARK: Symbol

    private var symbolCard: some View {
        NeonCard(title: "Giải symbol", subtitle: "LC_SYMTAB trước, thiếu thì export trie", icon: "function") {
            VStack(spacing: 9) {
                fieldBox(title: "Image", placeholder: "tên image (vd AimlockPedinhios)", text: $core.symbolImage)
                fieldBox(title: "Symbol", placeholder: "tên symbol (vd main)", text: $core.symbolName)

                Button {
                    core.resolveSymbol()
                } label: {
                    Text("GIẢI")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .tracking(1.2)
                        .foregroundColor(Neon.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Neon.brand, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                if !core.symbolAnswer.isEmpty {
                    Text(core.symbolAnswer)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundColor(core.symbolOK ? Neon.ok : Neon.warn)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color.white.opacity(0.04),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
    }

    // MARK: Đọc bộ nhớ

    private var readCard: some View {
        NeonCard(title: "Đọc thử bộ nhớ", subtitle: "hex dump thật", icon: "memorychip") {
            VStack(spacing: 9) {
                HStack(spacing: 8) {
                    fieldBox(title: "Địa chỉ", placeholder: "1048A2000", text: $core.readAddress)
                    fieldBox(title: "Số byte", placeholder: "64", text: $core.readLength)
                }

                Button {
                    core.readMemory()
                } label: {
                    Text("ĐỌC")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .tracking(1.2)
                        .foregroundColor(Neon.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Neon.brand, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                if !core.readHex.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(core.readHex)
                            .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                            .foregroundColor(Neon.text.opacity(0.9))
                            .textSelection(.enabled)
                            .padding(10)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.black.opacity(0.35),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
    }

    // MARK: Phụ

    private var neonForAttachment: Color {
        switch core.attachment {
        case .attached: return Neon.ok
        case .failed:   return Neon.bad
        case .idle:     return Neon.cyan
        }
    }

    private func boolText(_ key: String) -> String {
        let on = (core.probeInfo[key] as? NSNumber)?.boolValue ?? false
        return on ? "có" : "không"
    }

    private func boolLevel(_ key: String) -> Level {
        let on = (core.probeInfo[key] as? NSNumber)?.boolValue ?? false
        return on ? .ok : .warn
    }

    private func row(_ label: String, _ value: String, _ level: Level) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11.5, design: .rounded))
                .foregroundColor(Neon.textDim)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                .foregroundColor(level == .ok ? Neon.ok : (level == .warn ? Neon.warn : Neon.text))
        }
    }

    private func fieldBox(title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                .foregroundColor(Neon.textDim)
            TextField(placeholder, text: text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .font(.system(size: 11.5, design: .monospaced))
                .padding(.horizontal, 9)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
    }
}

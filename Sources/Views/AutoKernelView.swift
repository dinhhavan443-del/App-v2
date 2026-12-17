//
//  AutoKernelView.swift
//  PEDINHIOS AIMLOCK
//
//  Màn "AUTO KERNEL": một nút dò tự động, 9 bước, mỗi bước hiện đúng kết quả
//  đo được. Không có nút nào tự nhận "đã kết nối thành công".
//

import SwiftUI
import UniformTypeIdentifiers

struct AutoKernelView: View {

    @EnvironmentObject private var auto: KernelAutoEngine
    var onMenu: () -> Void

    @State private var showPicker = false
    @State private var shareURL: URL?
    @State private var showShare = false
    @State private var expanded: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(subtitle: "AUTO KERNEL · iOS \(auto.build.ios)", onMenu: onMenu)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    runCard
                    resultCard
                    stepsCard
                    filesCard
                    firmwareCard
                    truthCard
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 28)
            }
        }
        .fileImporter(isPresented: $showPicker,
                      allowedContentTypes: [UTType.data],
                      allowsMultipleSelection: false) { result in
            if case let .success(urls) = result, let u = urls.first {
                auto.attach(u)
            }
        }
        .sheet(isPresented: $showShare) {
            if let shareURL {
                ShareSheet(items: [shareURL])
            }
        }
    }

    // MARK: - 1. Nút chạy

    private var runCard: some View {
        NeonCard(title: "DÒ TỰ ĐỘNG",
                 subtitle: "Một nút · 9 bước · tự chọn đường chạy được trên máy này",
                 icon: "bolt.circle.fill",
                 accent: auto.mode == .live ? Neon.ok : Neon.cyan) {
            VStack(alignment: .leading, spacing: 10) {

                HStack(spacing: 8) {
                    StatusPill(text: auto.running ? "ĐANG DÒ" : auto.mode.title,
                               level: auto.running ? .warn : auto.mode.level,
                               pulsing: auto.running)
                    Spacer(minLength: 0)
                    Text("lần cuối \(auto.lastRunText)")
                        .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                        .foregroundColor(Neon.textDim)
                }

                Text(auto.deviceLine)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundColor(Neon.text)

                Text("Đường đang dùng: \(auto.grade.title)")
                    .font(.system(size: 10, weight: .regular, design: .rounded))
                    .foregroundColor(Neon.textDim)
                    .fixedSize(horizontal: false, vertical: true)

                NeonButton(title: auto.running ? "ĐANG CHẠY…" : "DÒ TỰ ĐỘNG",
                           icon: auto.running ? "hourglass" : "bolt.fill",
                           tint: Neon.cyan,
                           filled: true) {
                    if !auto.running { auto.run() }
                }

                HStack(spacing: 8) {
                    NeonButton(title: "CHỌN TỆP / IPSW",
                               icon: "folder.badge.plus",
                               tint: Neon.purple) {
                        showPicker = true
                    }

                    NeonButton(title: "XUẤT JSON",
                               icon: "square.and.arrow.up",
                               tint: Neon.textDim) {
                        if let u = auto.exportReport() {
                            shareURL = u
                            showShare = true
                        }
                    }
                }

                if auto.fetching {
                    VStack(alignment: .leading, spacing: 5) {
                        ProgressView(value: max(0, min(1, auto.fetchProgress)))
                            .progressViewStyle(LinearProgressViewStyle(tint: Neon.cyan))
                        Text(auto.fetchText.isEmpty ? "đang tải…" : auto.fetchText)
                            .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                            .foregroundColor(Neon.cyan.opacity(0.9))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Neon.cyan.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                Text("Nguồn tệp: \(auto.pickSource)")
                    .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                    .foregroundColor(Neon.cyan.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)

                InlineNote(text: "Máy chưa có tệp thì app TỰ tải kernelcache đúng build \(auto.build.build) từ IPSW chính thức "
                                 + "của Apple (chỉ tải đúng phần kernelcache, không tải cả gói vài GB) — không cần jailbreak. "
                                 + "Nếu đã có tệp trên máy, nó quét và ưu tiên tệp khớp build; tệp .ipsw/.zip cũng bóc được.",
                           icon: "sparkle.magnifyingglass",
                           tint: Neon.cyan)
            }
        }
    }

    // MARK: - 2. Kết quả

    private var resultCard: some View {
        NeonCard(title: "KẾT QUẢ",
                 subtitle: "Chỉ ghi cái đo được — không suy diễn",
                 icon: "checklist",
                 accent: auto.verdictLevel == .ok ? Neon.ok : (auto.verdictLevel == .bad ? Neon.bad : Neon.warn)) {
            VStack(alignment: .leading, spacing: 8) {

                HStack(spacing: 8) {
                    StatusPill(text: auto.mode.title, level: auto.mode.level)
                    Spacer(minLength: 0)
                }

                Text(auto.verdict)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundColor(Neon.text)
                    .fixedSize(horizontal: false, vertical: true)

                Text(auto.mode.explain)
                    .font(.system(size: 10.5, weight: .regular, design: .rounded))
                    .foregroundColor(Neon.textDim)
                    .fixedSize(horizontal: false, vertical: true)

                if !auto.liveProof.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("BẰNG CHỨNG ĐỌC THẬT")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundColor(Neon.ok)
                        Text(auto.liveProof)
                            .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                            .foregroundColor(Neon.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Neon.ok.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if let r = auto.imageReport {
                    Divider().background(Color.white.opacity(0.08))
                    KeyValueRow(key: "Tệp", value: r.fileName)
                    KeyValueRow(key: "Vỏ", value: r.container + (r.decompressed ? " · đã giải nén" : ""))
                    KeyValueRow(key: "Kiến trúc", value: r.arch)
                    KeyValueRow(key: "Segment / Section", value: "\(r.segmentCount) / \(r.sectionCount)")
                    KeyValueRow(key: "Symbol", value: r.hasSymtab ? "\(r.symbolCount)" : "\(r.symbolCount) (không symtab)")
                    KeyValueRow(key: "Text base", value: r.textBaseHex)
                    KeyValueRow(key: "Khoá offset khớp", value: "\(r.hits.count)")
                }

                if !auto.slides.isEmpty {
                    Divider().background(Color.white.opacity(0.08))
                    Text("KASLR")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundColor(Neon.textDim)
                    ForEach(auto.slides.prefix(2), id: \.slideHex) { s in
                        HStack(alignment: .top, spacing: 6) {
                            Text(s.isValid ? "✓" : "!")
                                .font(.system(size: 11, weight: .heavy, design: .monospaced))
                                .foregroundColor(s.level == .ok ? Neon.ok : (s.level == .bad ? Neon.bad : Neon.warn))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("base \(s.baseHex) · slide \(s.slideHex)")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundColor(Neon.text)
                                Text(s.notes.first ?? "")
                                    .font(.system(size: 9.5, weight: .regular, design: .rounded))
                                    .foregroundColor(Neon.textDim)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 3. Từng bước

    private var stepsCard: some View {
        NeonCard(title: "CÁC BƯỚC APP ĐÃ LÀM",
                 subtitle: "Chạm một dòng để xem bằng chứng thô",
                 icon: "list.number",
                 accent: Neon.purple) {
            VStack(alignment: .leading, spacing: 9) {
                ForEach(auto.steps) { s in
                    VStack(alignment: .leading, spacing: 4) {
                        Button {
                            if expanded.contains(s.id) {
                                expanded.remove(s.id)
                            } else {
                                expanded.insert(s.id)
                            }
                        } label: {
                            HStack(alignment: .top, spacing: 8) {
                                Text(s.state.glyph)
                                    .font(.system(size: 12, weight: .heavy, design: .monospaced))
                                    .foregroundColor(color(for: s.state.level))
                                    .frame(width: 14)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.title)
                                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                        .foregroundColor(Neon.text)
                                    Text(s.detail)
                                        .font(.system(size: 9.8, weight: .regular, design: .rounded))
                                        .foregroundColor(Neon.textDim)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                }

                                Spacer(minLength: 0)

                                Text(s.state.text)
                                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                    .foregroundColor(color(for: s.state.level))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if expanded.contains(s.id), !s.evidence.isEmpty {
                            VStack(alignment: .leading, spacing: 3) {
                                ForEach(Array(s.evidence.enumerated()), id: \.offset) { _, line in
                                    Text("· " + line)
                                        .font(.system(size: 9, weight: .regular, design: .monospaced))
                                        .foregroundColor(Neon.textDim)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(.leading, 22)
                            .padding(.vertical, 5)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 4. Tệp tìm thấy

    private var filesCard: some View {
        NeonCard(title: "TỆP TÌM THẤY TRÊN MÁY",
                 subtitle: "Chạm để dùng tệp đó",
                 icon: "internaldrive",
                 accent: Neon.cyan) {
            VStack(alignment: .leading, spacing: 9) {
                if auto.candidates.isEmpty {
                    InlineNote(text: "Chưa thấy tệp nào. Đưa kernelcache hoặc .ipsw vào máy rồi bấm CHỌN TỆP — "
                                     + "hoặc copy vào thư mục PEDINHIOS/Kernel của app để lần sau tự quét ra.",
                               icon: "tray",
                               tint: Neon.textDim)
                } else {
                    ForEach(auto.candidates.prefix(10)) { c in
                        Button {
                            auto.attach(c.url)
                        } label: {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: c.isArchive ? "shippingbox" : "memorychip")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(c.isArchive ? Neon.purple : Neon.cyan)
                                    .frame(width: 16)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.name)
                                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                        .foregroundColor(Neon.text)
                                        .lineLimit(1)
                                    Text("\(c.sizeText) · \(c.source)")
                                        .font(.system(size: 9, weight: .regular, design: .monospaced))
                                        .foregroundColor(Neon.textDim)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(Neon.cyan.opacity(0.7))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - 5. Gợi ý IPSW

    private var firmwareCard: some View {
        NeonCard(title: "BẢN IPSW ĐÚNG MÁY",
                 subtitle: "Chỉ để biết cần tải tệp nào — app không tự tải",
                 icon: "arrow.down.circle",
                 accent: Neon.warn) {
            VStack(alignment: .leading, spacing: 6) {
                if let f = auto.firmware {
                    KeyValueRow(key: "iOS", value: f.version)
                    KeyValueRow(key: "Build", value: f.build)
                    KeyValueRow(key: "Dung lượng", value: f.sizeText)
                    Text(URL(string: f.url)?.lastPathComponent ?? f.url)
                        .font(.system(size: 9, weight: .regular, design: .monospaced))
                        .foregroundColor(Neon.cyan.opacity(0.85))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)

                    if f.build != auto.build.build {
                        InlineNote(text: "Bản này KHÁC build máy bạn (\(auto.build.build)). Offset của build khác thì không dùng cho máy này — "
                                         + "cần đúng bản đang chạy, hoặc bản mà máy bạn từng cài.",
                                   icon: "exclamationmark.triangle",
                                   tint: Neon.warn)
                    }
                } else {
                    InlineNote(text: "Chưa lấy được danh sách firmware (mạng hoặc máy không có trong danh mục). "
                                     + "Không ảnh hưởng việc đọc tệp — bạn vẫn chọn kernelcache thủ công được.",
                               icon: "wifi.exclamationmark",
                               tint: Neon.textDim)
                }
            }
        }
    }

    // MARK: - 6. Sự thật

    private var truthCard: some View {
        NeonCard(title: "PHẦN KHÔNG GIẢ ĐƯỢC",
                 subtitle: "Đọc kỹ trước khi mong đợi",
                 icon: "shield.lefthalf.filled",
                 accent: Neon.bad) {
            VStack(alignment: .leading, spacing: 8) {
                bullet("Máy không JB / không TrollStore: iOS chặn task port của kernel_task. Không có cách nào vòng qua bằng code thường — app ghi đúng mã lỗi thay vì giả bật.")
                bullet("Đường chạy được trên mọi iOS 15 → 27: đọc kernelcache đúng build (offset thật) · sửa gói IPA · nhúng dylib · tự ký. Bốn việc này chỉ đụng tệp trên máy bạn.")
                bullet("Kernelcache lấy từ IPSW: chọn thẳng gói .ipsw hoặc tệp kernelcache — app tự bóc IMG4/IM4P, tự giải nén LZFSE (bvx2), rồi parse Mach-O. Giải không ra Mach-O thì nó báo thật, không đoán số.")
                bullet("Có offset rồi vẫn cần môi trường để can thiệp lúc game chạy. Offset không tự biến thành quyền đọc RAM.")
            }
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Text("—")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundColor(Neon.bad.opacity(0.8))
            Text(text)
                .font(.system(size: 10, weight: .regular, design: .rounded))
                .foregroundColor(Neon.textDim)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func color(for level: Level) -> Color {
        switch level {
        case .ok:   return Neon.ok
        case .warn: return Neon.warn
        case .bad:  return Neon.bad
        case .idle: return Neon.textDim
        }
    }
}

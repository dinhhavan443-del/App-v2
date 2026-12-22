//
//  MatrixView.swift
//  PEDINHIOS AIMLOCK
//
//  Màn "MA TRẬN KERNEL": kernel hỗ trợ thiết bị nào.
//
//  v2.6.0 — đổi cách trả lời cho đúng câu hỏi của người dùng:
//    · Không còn "KHÔNG HỖ TRỢ" treo lơ lửng. Mỗi máy × mỗi iOS đều hiện TẦNG A/B/C,
//      tầng A (ngoại tuyến) luôn có trên mọi iOS 15 → 26, không cần jailbreak.
//    · Thêm khối "LUÔN DÙNG ĐƯỢC" — 4 đường thật, kèm chỗ bấm trong app.
//    · Thêm khối "LỘ KERNEL" — máy nào lộ, lộ kiểu gì, và lộ thì được thêm cái gì.
//    · Thêm nút giải thích "KHÔNG HỖ TRỢ nghĩa là gì".
//
//  Không có nút "bật", không có dòng nào tự nhận đã kết nối. Chỉ dữ liệu và lý do.
//

import SwiftUI

struct MatrixView: View {

    @EnvironmentObject private var core: OffsetCore
    var onMenu: () -> Void
    /// Bấm vào một đường là nhảy thẳng tới màn làm việc tương ứng.
    var onGo: (AppSection) -> Void = { _ in }

    @State private var query = ""
    @State private var selected: DeviceRecord?
    @State private var shareURL: URL?
    @State private var showShare = false
    @State private var showExplain = false

    private var report: KernelSupportReport {
        KernelSupportMatrix.report(machine: core.build.machine,
                                   ios: core.build.ios,
                                   build: core.build.build)
    }

    private var filtered: [DeviceRecord] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return KernelSupportMatrix.devices }
        return KernelSupportMatrix.devices.filter {
            $0.name.lowercased().contains(q)
                || $0.machine.lowercased().contains(q)
                || $0.soc.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(subtitle: "MA TRẬN KERNEL · iOS \(core.build.ios)", onMenu: onMenu)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    deviceCard
                    alwaysCard
                    envCard
                    explainCard
                    tableCard
                    legendCard
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 28)
            }
        }
        .sheet(item: $selected) { d in
            DeviceDetailSheet(device: d,
                              currentMachine: core.build.machine,
                              ios: core.build.ios)
        }
        .sheet(isPresented: $showExplain) {
            ExplainSheet()
        }
        .sheet(isPresented: $showShare) {
            if let shareURL {
                ShareSheet(items: [shareURL])
            }
        }
    }

    // MARK: 1. Máy này là thiết bị nào

    private var deviceCard: some View {
        let r = report
        return NeonCard(title: "MÁY NÀY",
                        subtitle: "Đối chiếu từ machine id, iOS và build thật",
                        icon: "iphone",
                        accent: Neon.cyan) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    StatusPill(text: r.headline, level: r.headlineLevel)
                    Spacer(minLength: 0)
                }

                CapRow(title: "Thiết bị", value: r.device?.name ?? "KHÔNG CÓ TRONG BẢNG",
                       level: r.device == nil ? .idle : .ok,
                       note: "\(r.machine) · \(r.device?.soc ?? "—") · \(r.device?.arch ?? "—")")
                CapRow(title: "iOS", value: r.ios, level: .idle,
                       note: "build \(r.build)")
                CapRow(title: "Bootrom", value: (r.device?.checkm8 ?? false) ? "checkm8" : "không có",
                       level: (r.device?.checkm8 ?? false) ? .ok : .idle,
                       note: (r.device?.checkm8 ?? false)
                        ? "A5–A11: lỗi bootrom không vá được, dùng được ở mọi iOS (giới hạn bởi tool)."
                        : "A12 trở lên: Apple đã vá bootrom. Mọi đường phải dựa vào phần mềm, mà Apple vá theo từng bản.")
                CapRow(title: "Lộ kernel", value: r.exposure.title,
                       level: r.exposure.level,
                       note: r.exposure.note)
                CapRow(title: "Tổng kết đường", value: r.grade.glyph, level: r.grade.level,
                       note: "\(r.ratioText) — \(r.grade.meaning)")
            }
        }
    }

    // MARK: 2. Bốn đường luôn có

    private var alwaysCard: some View {
        NeonCard(title: "LUÔN DÙNG ĐƯỢC · KHÔNG CẦN JAILBREAK",
                 subtitle: "iOS 15 → 26 · không phụ thuộc phiên bản",
                 icon: "checkmark.seal",
                 accent: Neon.ok) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(report.noJBPaths) { p in
                    Button {
                        if let s = sectionFor(p.id) { onGo(s) }
                    } label: {
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text("✓")
                                        .font(.system(size: 11, weight: .heavy, design: .monospaced))
                                        .foregroundColor(Neon.ok)
                                    Text(p.title)
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                        .foregroundColor(Neon.text)
                                }
                                Text(p.what)
                                    .font(.system(size: 10, weight: .regular, design: .rounded))
                                    .foregroundColor(Neon.textDim)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("→ \(p.route)")
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .foregroundColor(Neon.cyan)
                            }
                            Spacer(minLength: 0)
                            if sectionFor(p.id) != nil {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(Neon.cyan.opacity(0.8))
                                    .padding(.top, 2)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Text("Bốn việc này chỉ đụng vào tệp trên máy bạn (kernelcache, gói .ipa), nên iOS không chặn. "
                     + "Khác biệt duy nhất so với tầng B/C: bạn sửa gói TRƯỚC khi cài, không sửa lúc game đang chạy.")
                    .font(.system(size: 10, weight: .regular, design: .rounded))
                    .foregroundColor(Neon.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Đường nào dẫn tới màn nào trong app.
    private func sectionFor(_ pathID: String) -> AppSection? {
        switch pathID {
        case "kerneldump":  return .kernel
        case "ipapatch":    return .lab
        case "ipainject":   return .lab
        case "sign":        return .guide
        default:            return nil
        }
    }

    // MARK: 3. Đường cần môi trường

    private var envCard: some View {
        NeonCard(title: "CẦN MÔI TRÌNH · KHÔNG BẮT BUỘC",
                 subtitle: "Mở được thì thêm, không mở được thì thôi — không ảnh hưởng 4 đường trên",
                 icon: "exclamationmark.triangle",
                 accent: Neon.warn) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(report.envItems) { item in
                    CapRow(title: "\(item.verdict.glyph)  \(item.title)",
                           value: item.verdict.text,
                           level: item.verdict.level,
                           note: "\(item.tool) — \(item.note)"
                                + (item.verdict == .yes ? "" : "\n→ Thay bằng: \(item.fallback)"))
                    Divider().background(Color.white.opacity(0.05))
                }
            }
        }
    }

    // MARK: 4. Giải thích "không hỗ trợ"

    private var explainCard: some View {
        NeonCard(title: "「KHÔNG HỖ TRỢ」 NGHĨA LÀ GÌ",
                 subtitle: "Đọc 20 giây là hiểu, khỏi đoán",
                 icon: "questionmark.circle",
                 accent: Neon.magenta) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Bản cũ chỉ hỏi “iOS này có jailbreak không?”. Không có → ghi KHÔNG, "
                     + "nhìn như app vô dụng. Nhưng app có 7 đường: 4 đường KHÔNG cần jailbreak vẫn chạy nguyên.")
                    .font(.system(size: 10.5, weight: .regular, design: .rounded))
                    .foregroundColor(Neon.textDim)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    gradeChip(.offline)
                    gradeChip(.troll)
                    gradeChip(.jailbreak)
                }

                NeonButton(title: "MỞ GIẢI THÍCH ĐẦY ĐỦ", icon: "text.book.closed", tint: Neon.magenta) {
                    showExplain = true
                }
            }
        }
    }

    private func gradeChip(_ g: PathGrade) -> some View {
        VStack(spacing: 2) {
            Text(g.glyph)
                .font(.system(size: 15, weight: .heavy, design: .monospaced))
                .foregroundColor(g.level == .ok ? Neon.ok : (g.level == .warn ? Neon.warn : Neon.cyan))
            Text(g.rawValue.uppercased())
                .font(.system(size: 7, weight: .heavy, design: .rounded))
                .foregroundColor(color(of: g))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: 5. Bảng thiết bị

    private var tableCard: some View {
        NeonCard(title: "BẢNG THIẾT BỊ",
                 subtitle: "\(filtered.count) / \(KernelSupportMatrix.devices.count) máy · chạm để xem lý do",
                 icon: "tablecells",
                 accent: Neon.magenta) {
            VStack(alignment: .leading, spacing: 10) {

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Neon.textDim)
                    TextField("Tìm: iPhone XS, A12, iPhone11,2…", text: $query)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(Neon.text)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
                )

                // Tiêu đề cột
                HStack(spacing: 6) {
                    Text("THIẾT BỊ")
                        .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                        .tracking(0.8)
                        .foregroundColor(Neon.textDim)
                    Spacer(minLength: 0)
                    ForEach(KernelSupportMatrix.matrixColumns, id: \.self) { major in
                        Text("iOS\(major)")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .foregroundColor(Neon.textDim)
                            .frame(width: 34)
                    }
                }

                LazyVStack(spacing: 0) {
                    ForEach(filtered) { d in
                        deviceRow(d)
                        Divider().background(Color.white.opacity(0.05))
                    }
                }

                if filtered.isEmpty {
                    Text("Không có máy nào khớp từ khoá. Xoá ô tìm để xem toàn bộ bảng.")
                        .font(.system(size: 10.5, weight: .regular, design: .rounded))
                        .foregroundColor(Neon.textDim)
                }
            }
        }
    }

    private func deviceRow(_ d: DeviceRecord) -> some View {
        Button {
            selected = d
        } label: {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(d.name)
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundColor(d.machine == core.build.machine ? Neon.cyan : Neon.text)
                        if d.machine == core.build.machine {
                            Text("MÁY BẠN")
                                .font(.system(size: 7.5, weight: .heavy, design: .rounded))
                                .foregroundColor(Neon.black)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Neon.cyan, in: Capsule())
                        }
                    }
                    Text("\(d.machine) · \(d.soc)\(d.checkm8 ? " · checkm8" : "")")
                        .font(.system(size: 8.5, weight: .regular, design: .monospaced))
                        .foregroundColor(Neon.textDim)
                }
                Spacer(minLength: 0)

                ForEach(KernelSupportMatrix.matrixColumns, id: \.self) { major in
                    let g = KernelSupportMatrix.grade(device: d, iosMajor: major)
                    let partial = KernelSupportMatrix.gradePartial(device: d, iosMajor: major)
                    Text(g.glyph + (partial ? "*" : ""))
                        .font(.system(size: 12, weight: .heavy, design: .monospaced))
                        .foregroundColor(color(of: g))
                        .frame(width: 34)
                }
            }
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func color(of g: PathGrade) -> Color {
        switch g {
        case .offline:    return Neon.cyan
        case .troll:      return Neon.magenta
        case .jailbreak:  return Neon.ok
        }
    }

    // MARK: 6. Chú giải + xuất bảng

    private var legendCard: some View {
        NeonCard(title: "ĐỌC BẢNG THẾ NÀO",
                 subtitle: "Dữ liệu chốt \(KernelSupportMatrix.dataDate)",
                 icon: "info.circle",
                 accent: Neon.textDim) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    legendItem("A", "NGOẠI TUYẾN", Neon.cyan)
                    legendItem("B", "+TROLLSTORE", Neon.magenta)
                    legendItem("C", "+JAILBREAK", Neon.ok)
                }

                Text("· A = dùng được ngay, không cần JB: bóc offset · sửa IPA · nhúng dylib · tự ký. Mọi máy, mọi iOS 15 → 26.")
                Text("· B = A + TrollStore (cài không cần chứng chỉ, chèn tweak vào app đã cài). Không có kernel R/W.")
                Text("· C = A + jailbreak (can thiệp được lúc game chạy, vẫn cần offset đúng build).")
                Text("· Dấu * = tầng đó CHỈ đúng một phần dòng iOS: C* ở iOS 16 nghĩa là 16.0–16.6.1 thôi, 16.7 trở lên chỉ còn A. B* ở iOS 17 nghĩa là chỉ 17.0. Chạm vào máy để đọc đúng dải.")
                Text("· " + KernelSupportMatrix.disclaimer)
                Text("· Bảng này là thông tin. Nó không mang exploit, không tự mở quyền, không làm máy yếu đi.")

                NeonButton(title: "XUẤT BẢNG .JSON", icon: "square.and.arrow.up", tint: Neon.magenta) {
                    exportMatrix()
                }
            }
            .font(.system(size: 10, weight: .regular, design: .rounded))
            .foregroundColor(Neon.textDim)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func legendItem(_ glyph: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 3) {
            Text(glyph)
                .font(.system(size: 11, weight: .heavy, design: .monospaced))
                .foregroundColor(color)
            Text(text)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundColor(Neon.textDim)
        }
    }

    private func exportMatrix() {
        guard let data = KernelSupportMatrix.exportJSON() else {
            core.feedback("Không tạo được bảng JSON.")
            return
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("pedinhios-kernel-matrix-\(KernelSupportMatrix.dataDate).json")
        do {
            try data.write(to: url, options: .atomic)
            shareURL = url
            showShare = true
        } catch {
            core.feedback("Không ghi được tệp bảng.")
        }
    }
}

// MARK: - Giải thích đầy đủ

struct ExplainSheet: View {

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Neon.black.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("KHÔNG HỖ TRỢ = GÌ?")
                                .font(.system(size: 20, weight: .heavy, design: .rounded))
                                .foregroundStyle(Neon.brand)
                            Text("Ba tầng đường · bảy cách · máy nào cũng có đường dùng được")
                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                .foregroundColor(Neon.textDim)
                        }
                        Spacer(minLength: 0)
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(Neon.textDim)
                                .frame(width: 34, height: 34)
                                .background(Color.white.opacity(0.06), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 18)

                    ForEach(KernelSupportMatrix.explainBlocks) { b in
                        NeonCard(title: b.title,
                                 subtitle: nil,
                                 icon: "circle.fill",
                                 accent: Neon.cyan) {
                            Text(b.body)
                                .font(.system(size: 11, weight: .regular, design: .rounded))
                                .foregroundColor(Neon.textDim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Spacer(minLength: 12)
                }
                .padding(.horizontal, 14)
            }
        }
    }
}

// MARK: - Chi tiết một thiết bị

struct DeviceDetailSheet: View {

    let device: DeviceRecord
    let currentMachine: String
    let ios: String

    @Environment(\.dismiss) private var dismiss

    private var exposure: ExposureInfo {
        KernelSupportMatrix.exposure(device: device, ios: ios)
    }

    var body: some View {
        ZStack {
            Neon.black.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.name)
                                .font(.system(size: 20, weight: .heavy, design: .rounded))
                                .foregroundStyle(Neon.brand)
                            Text("\(device.machine) · \(device.soc) · \(device.arch)")
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundColor(Neon.textDim)
                        }
                        Spacer(minLength: 0)
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(Neon.textDim)
                                .frame(width: 34, height: 34)
                                .background(Color.white.opacity(0.06), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 18)

                    NeonCard(title: "4 ĐƯỜNG NGOẠI TUYẾN",
                             subtitle: "Máy này luôn có — không cần jailbreak",
                             icon: "checkmark.seal",
                             accent: Neon.ok) {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(KernelSupportMatrix.noJBPaths) { p in
                                CapRow(title: p.title, value: "CÓ", level: .ok, note: "→ \(p.route)")
                            }
                        }
                    }

                    NeonCard(title: "TỪNG PHIÊN BẢN",
                             subtitle: "Thiết bị này ở từng iOS lớn — tầng A/B/C",
                             icon: "calendar",
                             accent: Neon.cyan) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(KernelSupportMatrix.matrixColumns, id: \.self) { major in
                                let g = KernelSupportMatrix.grade(device: device, iosMajor: major)
                                let partial = KernelSupportMatrix.gradePartial(device: device, iosMajor: major)
                                CapRow(title: "\(g.glyph)\(partial ? "*" : "")  iOS \(major)",
                                       value: g.glyph + (partial ? "*" : ""),
                                       level: g.level,
                                       note: KernelSupportMatrix.gradeNote(device: device, iosMajor: major))
                                Divider().background(Color.white.opacity(0.05))
                            }
                        }
                    }

                    NeonCard(title: "PHẦN CỨNG",
                             subtitle: "Điều không thể thay đổi bằng phần mềm",
                             icon: "cpu",
                             accent: device.checkm8 ? Neon.ok : Neon.textDim) {
                        VStack(alignment: .leading, spacing: 4) {
                            CapRow(title: "SoC", value: device.soc, level: .idle,
                                   note: "Kiến trúc \(device.arch).")
                            CapRow(title: "checkm8",
                                   value: device.checkm8 ? "CÓ" : "KHÔNG",
                                   level: device.checkm8 ? .ok : .idle,
                                   note: device.checkm8
                                    ? "Bootrom A5–A11: lỗi không thể vá, dùng được ở mọi iOS trong giới hạn của tool."
                                    : "Từ A12 trở đi Apple đã vá bootrom. Mọi exploit đều nằm ở phần mềm → bị vá theo từng bản iOS.")
                            if device.machine == currentMachine {
                                CapRow(title: "Máy đang chạy app", value: "ĐÚNG MÁY NÀY", level: .ok,
                                       note: "iOS hiện tại: \(ios). Lộ kernel: \(exposure.title).")
                            }
                        }
                    }

                    Text(KernelSupportMatrix.disclaimer)
                        .font(.system(size: 10, weight: .regular, design: .rounded))
                        .foregroundColor(Neon.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 2)

                    Spacer(minLength: 12)
                }
                .padding(.horizontal, 14)
            }
        }
    }
}

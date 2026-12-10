//
//  MatrixView.swift
//  PEDINHIOS AIMLOCK
//
//  Màn "MA TRẬN KERNEL": kernel hỗ trợ thiết bị nào.
//    · Máy đang chạy: kết luận từng mục (offset / kfd / jailbreak / kernel R-W / TrollStore / tiến trình game / ký IPA).
//    · Bảng toàn bộ thiết bị × iOS lớn 15 · 16 · 17 · 18 · 26.
//    · Chạm một dòng để xem vì sao CÓ / KHÔNG.
//
//  Không có nút "bật", không có dòng nào tự nhận đã kết nối. Chỉ dữ liệu và lý do.
//

import SwiftUI

struct MatrixView: View {

    @EnvironmentObject private var core: OffsetCore
    var onMenu: () -> Void

    @State private var query = ""
    @State private var selected: DeviceRecord?
    @State private var shareURL: URL?
    @State private var showShare = false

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
                    verdictCard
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
                        accent: r.headlineLevel == .ok ? Neon.ok : (r.headlineLevel == .bad ? Neon.bad : Neon.warn)) {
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
                CapRow(title: "Bootrom", value: (r.device?.checkm8 ?? false) ? "checkm8" : "KHÔNG",
                       level: (r.device?.checkm8 ?? false) ? .ok : .bad,
                       note: (r.device?.checkm8 ?? false)
                        ? "A5–A11: lỗi bootrom không vá được, dùng được ở mọi iOS (giới hạn bởi tool)."
                        : "A12 trở lên: không có checkm8. Mọi đường phải dựa vào lỗ hổng phần mềm, mà Apple vá theo từng bản.")
            }
        }
    }

    // MARK: 2. Kết luận từng mục

    private var verdictCard: some View {
        NeonCard(title: "TỪNG ĐƯỜNG TRÊN MÁY NÀY",
                 subtitle: "CÓ / TÙY / KHÔNG — kèm lý do",
                 icon: "checklist",
                 accent: Neon.cyan) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(report.items) { item in
                    CapRow(title: "\(item.verdict.glyph)  \(item.title)",
                           value: item.verdict.text,
                           level: item.verdict.level,
                           note: "\(item.tool) — \(item.note)")
                    Divider().background(Color.white.opacity(0.05))
                }
            }
        }
    }

    // MARK: 3. Bảng thiết bị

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
                    let v = KernelSupportMatrix.cell(device: d, iosMajor: major)
                    Text(v.glyph)
                        .font(.system(size: 12, weight: .heavy, design: .monospaced))
                        .foregroundColor(color(of: v))
                        .frame(width: 34)
                }
            }
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func color(of v: SupportVerdict) -> Color {
        switch v {
        case .yes:          return Neon.ok
        case .conditional:  return Neon.warn
        case .no:           return Neon.bad
        case .unknown:      return Neon.textDim
        }
    }

    // MARK: 4. Chú giải + xuất bảng

    private var legendCard: some View {
        NeonCard(title: "ĐỌC BẢNG THẾ NÀO",
                 subtitle: "Dữ liệu chốt \(KernelSupportMatrix.dataDate)",
                 icon: "info.circle",
                 accent: Neon.textDim) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    legendItem("✓", "CÓ", Neon.ok)
                    legendItem("~", "TÙY", Neon.warn)
                    legendItem("✗", "KHÔNG", Neon.bad)
                    legendItem("?", "CHƯA RÕ", Neon.textDim)
                }

                Text("· ✓/~/✗ chỉ nói CÓ ĐƯỜNG hay không, không nói tỉ lệ thành công. Cùng một dòng vẫn có thể hỏng nếu tool ngoài đời đổi.")
                Text("· Dòng iOS 26 để \"?\" vì chưa có dữ liệu công khai tính đến \(KernelSupportMatrix.dataDate) — app không điền bừa cho đẹp bảng.")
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

// MARK: - Chi tiết một thiết bị

struct DeviceDetailSheet: View {

    let device: DeviceRecord
    let currentMachine: String
    let ios: String

    @Environment(\.dismiss) private var dismiss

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

                    NeonCard(title: "TỪNG PHIÊN BẢN",
                             subtitle: "Thiết bị này ở từng iOS lớn",
                             icon: "calendar",
                             accent: Neon.cyan) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(KernelSupportMatrix.matrixColumns, id: \.self) { major in
                                let v = KernelSupportMatrix.cell(device: device, iosMajor: major)
                                CapRow(title: "\(v.glyph)  iOS \(major)",
                                       value: v.text,
                                       level: v.level,
                                       note: KernelSupportMatrix.cellNote(device: device, iosMajor: major))
                                Divider().background(Color.white.opacity(0.05))
                            }
                        }
                    }

                    NeonCard(title: "PHẦN CỨNG",
                             subtitle: "Điều không thể thay đổi bằng phần mềm",
                             icon: "cpu",
                             accent: device.checkm8 ? Neon.ok : Neon.bad) {
                        VStack(alignment: .leading, spacing: 4) {
                            CapRow(title: "SoC", value: device.soc, level: .idle,
                                   note: "Kiến trúc \(device.arch).")
                            CapRow(title: "checkm8",
                                   value: device.checkm8 ? "CÓ" : "KHÔNG",
                                   level: device.checkm8 ? .ok : .bad,
                                   note: device.checkm8
                                    ? "Bootrom A5–A11: lỗi không thể vá, dùng được ở mọi iOS trong giới hạn của tool."
                                    : "Từ A12 trở đi Apple đã vá bootrom. Mọi exploit đều nằm ở phần mềm → bị vá theo từng bản iOS.")
                            if device.machine == currentMachine {
                                CapRow(title: "Máy đang chạy app", value: "ĐÚNG MÁY NÀY", level: .ok,
                                       note: "iOS hiện tại: \(ios).")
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

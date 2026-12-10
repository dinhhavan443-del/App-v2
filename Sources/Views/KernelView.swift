//
//  KernelView.swift
//  PEDINHIOS AIMLOCK
//
//  Màn hình "Kernel / Offset": nói thật về cái đang có.
//    - 79 khoá libxpf cần cho build này (lấy từ manifest tách trong IPA).
//    - Bảng offset khớp build hay chưa: khớp = dùng được, chưa khớp = không ghi gì.
//    - Chọn kernelcache để app tự dò symbol table -> tạo bảng thật.
//    - Tạo / nhập / xuất bảng mẫu, chia sẻ, xoá.
//
//  Không có nút nào "bật" một thứ chưa tồn tại, và không dòng nào tự nhận đã kết nối.
//

import SwiftUI
import UniformTypeIdentifiers

struct KernelView: View {

    @EnvironmentObject private var engine: AimEngine
    @EnvironmentObject private var core: OffsetCore
    var onMenu: () -> Void

    @State private var showKernelPicker = false
    @State private var showTablePicker = false
    @State private var shareURL: URL?
    @State private var showShare = false
    @State private var confirmWrite = false
    @State private var showMatrix = false

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(subtitle: "KERNEL / OFFSET · iOS \(core.build.ios)", onMenu: onMenu)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    buildCard
                    matrixCard
                    coverageCard
                    analyzeCard
                    tablesCard
                    privilegeCard
                    truthCard
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 28)
            }
        }
        .fileImporter(isPresented: $showKernelPicker,
                      allowedContentTypes: kernelTypes,
                      allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    Task { @MainActor in core.analyzeFile(url: url) }
                }
            case .failure(let error):
                let text = error.localizedDescription
                Task { @MainActor in core.feedback("Không mở được tệp: \(text)") }
            }
        }
        .fileImporter(isPresented: $showTablePicker,
                      allowedContentTypes: [.json, .data, .text],
                      allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    Task { @MainActor in importTable(url) }
                }
            case .failure(let error):
                let text = error.localizedDescription
                Task { @MainActor in core.feedback("Không mở được tệp: \(text)") }
            }
        }
        .sheet(isPresented: $showShare) {
            if let shareURL {
                ShareSheet(items: [shareURL])
            }
        }
        .sheet(isPresented: $showMatrix) {
            MatrixView(onMenu: { showMatrix = false })
                .environmentObject(core)
        }
        .alert("Ghi offsets.json vào container game?", isPresented: $confirmWrite) {
            Button("Huỷ", role: .cancel) {}
            Button("Ghi") { writeNow() }
        } message: {
            Text("Chỉ ghi khi có bảng offset khớp build \(core.build.build). Nếu chưa khớp, app sẽ không ghi gì và báo lý do.")
        }
    }

    private var kernelTypes: [UTType] {
        var types: [UTType] = [.data, .item]
        if let im4p = UTType(filenameExtension: "im4p") { types.append(im4p) }
        if let img4 = UTType(filenameExtension: "img4") { types.append(img4) }
        if let kc = UTType(filenameExtension: "kernelcache") { types.append(kc) }
        if let bin = UTType(filenameExtension: "bin") { types.append(bin) }
        return types
    }

    // MARK: 1. Build của máy

    private var buildCard: some View {
        NeonCard(title: "BUILD CỦA MÁY NÀY",
                 subtitle: "Đọc từ kernel, không hard-code",
                 icon: "cpu",
                 accent: Neon.cyan) {
            VStack(alignment: .leading, spacing: 4) {
                CapRow(title: "iOS", value: core.build.ios, level: .idle,
                       note: "Mọi thứ bên dưới gắn với đúng build này.")
                CapRow(title: "Build", value: core.build.build, level: .idle,
                       note: "Offset của build khác không dùng được cho build này.")
                CapRow(title: "Thiết bị", value: core.build.machine, level: .idle,
                       note: "\(DeviceProfile.marketingName) · \(DeviceProfile.chipFamily)")
                CapRow(title: "Kiến trúc", value: core.build.arch, level: .idle,
                       note: core.build.arch == "arm64e"
                        ? "arm64e — địa chỉ symbol có PAC, offset tĩnh vẫn dùng được, chỉ phần hook là phải tính."
                        : "arm64 — không PAC.")
                Divider().background(Color.white.opacity(0.06)).padding(.vertical, 3)
                Text(core.build.kernelVersion)
                    .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                    .foregroundColor(Neon.textDim)
                    .fixedSize(horizontal: false, vertical: true)
                if let src = core.manifest?.source {
                    Text("Nguồn danh sách khoá: \(src.libxpf ?? "libxpf.dylib") · \(src.xpfExports ?? 0) export · \(core.manifest?.items.count ?? 0) mục")
                        .font(.system(size: 9.5, weight: .regular, design: .rounded))
                        .foregroundColor(Neon.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: 1b. Ma trận kernel theo thiết bị

    private var matrixCard: some View {
        let r = KernelSupportMatrix.report(machine: core.build.machine,
                                           ios: core.build.ios,
                                           build: core.build.build)

        return NeonCard(title: "MA TRẬN KERNEL",
                        subtitle: "Kernel hỗ trợ thiết bị nào · dữ liệu \(r.dataDate)",
                        icon: "square.grid.3x3",
                        accent: r.headlineLevel == .ok ? Neon.ok : (r.headlineLevel == .bad ? Neon.bad : Neon.warn)) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    StatusPill(text: r.headline, level: r.headlineLevel)
                    Spacer(minLength: 0)
                }

                CapRow(title: "Máy này", value: r.device?.name ?? "KHÔNG CÓ TRONG BẢNG",
                       level: r.device == nil ? .idle : .ok,
                       note: "\(r.machine) · \(r.device?.soc ?? "—") · bootrom \(r.device?.checkm8 == true ? "checkm8" : "không có")")

                ForEach(r.items.prefix(4)) { item in
                    HStack(spacing: 8) {
                        Text(item.verdict.glyph)
                            .font(.system(size: 11, weight: .heavy, design: .monospaced))
                            .foregroundColor(item.verdict.level == .ok ? Neon.ok
                                             : item.verdict.level == .warn ? Neon.warn
                                             : item.verdict.level == .bad ? Neon.bad : Neon.textDim)
                            .frame(width: 14)
                        Text(item.title)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundColor(Neon.text)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Text(item.verdict.text)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(item.verdict.level == .ok ? Neon.ok
                                             : item.verdict.level == .warn ? Neon.warn
                                             : item.verdict.level == .bad ? Neon.bad : Neon.textDim)
                    }
                }

                Text("Máy này dùng được tầng \(r.grade.glyph) · \(r.ratioText). Bảng đầy đủ \(KernelSupportMatrix.devices.count) thiết bị × iOS 15/16/17/18/26 — mọi máy đều có ít nhất tầng A (ngoại tuyến, không cần JB).")
                    .font(.system(size: 10, weight: .regular, design: .rounded))
                    .foregroundColor(Neon.textDim)
                    .fixedSize(horizontal: false, vertical: true)

                NeonButton(title: "MỞ MA TRẬN ĐẦY ĐỦ", icon: "square.grid.3x3", tint: Neon.cyan) {
                    showMatrix = true
                }
            }
        }
    }

    // MARK: 2. Độ phủ bảng offset
    private var coverageCard: some View {
        let table = core.activeTable
        let cov = core.coverage(of: table)
        let complete = cov.isComplete

        return NeonCard(title: "BẢNG OFFSET CHO BUILD NÀY",
                        subtitle: "Khớp build mới dùng được",
                        icon: "tablecells",
                        accent: complete ? Neon.ok : Neon.warn) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    StatusPill(text: table == nil ? "CHƯA CÓ BẢNG KHỚP" : (complete ? "ĐỦ \(cov.text)" : "THIẾU \(cov.total - cov.filled) MỤC"),
                               level: table == nil ? .bad : (complete ? .ok : .warn))
                    Spacer(minLength: 0)
                    Text(cov.text)
                        .font(.system(size: 12, weight: .heavy, design: .monospaced))
                        .foregroundColor(complete ? Neon.ok : Neon.warn)
                }

                if let t = table {
                    CapRow(title: "Bảng đang dùng", value: t.build, level: .ok,
                           note: "\(t.name) · nguồn \(t.source) · \(t.dateText)")
                    if !cov.missing.isEmpty {
                        Text("Còn trống \(cov.missing.count) mục, ví dụ: " + cov.missing.prefix(3).map { $0.replacingOccurrences(of: "kernelSymbol.", with: "") }.joined(separator: ", "))
                            .font(.system(size: 10, weight: .regular, design: .rounded))
                            .foregroundColor(Neon.textDim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text("Chưa có bảng nào khớp build \(core.build.build) của máy này. App không lấy số của build khác gán vào — vì sai build là treo máy, không phải \"gần đúng\".")
                        .font(.system(size: 10.5, weight: .regular, design: .rounded))
                        .foregroundColor(Neon.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    NeonButton(title: "CHỌN KERNELCACHE", icon: "doc.badge.gearshape", tint: Neon.cyan) {
                        showKernelPicker = true
                    }
                    NeonButton(title: "GHI OFFSETS.JSON", icon: "square.and.arrow.down", tint: Neon.magenta) {
                        confirmWrite = true
                    }
                }
            }
        }
    }

    // MARK: 3. Đọc kernelcache

    private var analyzeCard: some View {
        NeonCard(title: "ĐỌC KERNELCACHE",
                 subtitle: "Bóc IMG4 → giải nén → Mach-O → symbol",
                 icon: "doc.text.magnifyingglass",
                 accent: Neon.magenta) {
            VStack(alignment: .leading, spacing: 10) {
                if core.analyzing {
                    HStack(spacing: 8) {
                        ProgressView().scaleEffect(0.7)
                        Text("Đang đọc tệp…")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundColor(Neon.textDim)
                    }
                }

                if let r = core.report {
                    CapRow(title: "Kết quả", value: r.ok ? "ĐỌC ĐƯỢC" : "KHÔNG ĐỌC ĐƯỢC",
                           level: r.ok ? .warn : .bad,
                           note: r.ok ? r.summary : r.note)

                    if r.ok {
                        CapRow(title: "Container", value: r.container, level: .idle, note: r.fileName)
                        CapRow(title: "Kích thước", value: "\(r.imageBytes / 1024) KB",
                               level: .idle, note: "Payload \(r.payloadBytes / 1024) KB · nén: \(r.decompressed ? "đã giải" : "không")")
                        CapRow(title: "__TEXT", value: r.textBaseHex, level: .idle,
                               note: "\(r.segmentCount) segment · \(r.sectionCount) section")
                        CapRow(title: "Symbol table", value: r.hasSymtab ? "\(r.symbolCount)" : "KHÔNG CÓ",
                               level: r.hasSymtab ? .ok : .bad,
                               note: r.hasSymtab
                                ? "Khớp \(r.hits.count) khoá libxpf trong bảng symbol."
                                : "Bản kernelcache này bị strip — không suy ra được offset từ tên. Không điền số đoán.")
                        if r.hits.count > 0 {
                            NeonButton(title: "TẠO BẢNG TỪ KẾT QUẢ NÀY", icon: "square.stack.3d.up", tint: Neon.ok, filled: true) {
                                let (_, msg) = core.buildTableFromReport()
                                core.feedback(msg)
                            }
                        }
                    }

                    ForEach(r.warnings, id: \.self) { w in
                        Text("· " + w)
                            .font(.system(size: 9.5, weight: .regular, design: .rounded))
                            .foregroundColor(Neon.warn.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text("Chọn kernelcache của đúng build (tệp .im4p / .img4 / kernelcache / .bin). App tự bóc lớp IMG4, thử giải nén, rồi dò symbol thật — không có bước nào ghi số đoán.")
                        .font(.system(size: 10.5, weight: .regular, design: .rounded))
                        .foregroundColor(Neon.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: 4. Quản lý bảng

    private var tablesCard: some View {
        NeonCard(title: "BẢNG ĐÃ LƯU",
                 subtitle: "\(core.tables.count) bảng · do người dùng tạo",
                 icon: "externaldrive",
                 accent: Neon.cyan) {
            VStack(alignment: .leading, spacing: 10) {
                if core.tables.isEmpty {
                    Text("Chưa có bảng nào. Tạo bảng mẫu để điền, hoặc chọn kernelcache để app tự dò.")
                        .font(.system(size: 10.5, weight: .regular, design: .rounded))
                        .foregroundColor(Neon.textDim)
                } else {
                    ForEach(core.tables) { t in
                        let cov = core.coverage(of: t)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(t.build.isEmpty ? "build —" : t.build)
                                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                    .foregroundColor(Neon.text)
                                Spacer(minLength: 0)
                                Text(cov.text)
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundColor(cov.isComplete ? Neon.ok : Neon.warn)
                            }
                            Text("\(t.name) · \(t.machine) · \(t.dateText)")
                                .font(.system(size: 9.5, weight: .regular, design: .rounded))
                                .foregroundColor(Neon.textDim)
                            HStack(spacing: 8) {
                                Button {
                                    share(t)
                                } label: {
                                    Text("CHIA SẺ")
                                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                        .foregroundColor(Neon.cyan)
                                }
                                Button {
                                    core.delete(t)
                                } label: {
                                    Text("XOÁ")
                                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                        .foregroundColor(Neon.bad)
                                }
                            }
                        }
                        Divider().background(Color.white.opacity(0.05))
                    }
                }

                HStack(spacing: 8) {
                    NeonButton(title: "BẢNG MẪU", icon: "doc.badge.plus", tint: Neon.cyan) {
                        core.add(core.templateTable())
                        core.feedback("Đã tạo bảng mẫu cho build \(core.build.build): 79 khoá, giá trị để trống.")
                    }
                    NeonButton(title: "XUẤT .JSON", icon: "square.and.arrow.up", tint: Neon.magenta) {
                        if let url = core.exportTemplateFile() {
                            shareURL = url
                            showShare = true
                            core.feedback("Đã xuất tệp mẫu kèm hướng dẫn.")
                        } else {
                            core.feedback("Không xuất được tệp mẫu.")
                        }
                    }
                }
                NeonButton(title: "NHẬP BẢNG TỪ FILES", icon: "tray.and.arrow.down", tint: Neon.cyan) {
                    showTablePicker = true
                }
            }
        }
    }

    // MARK: 5. Quyền thật

    private var privilegeCard: some View {
        NeonCard(title: "QUYỀN THẬT CỦA MÁY",
                 subtitle: "Đo lại mỗi lần mở",
                 icon: "lock.shield",
                 accent: Neon.warn) {
            VStack(alignment: .leading, spacing: 4) {
                CapRow(title: "Sandbox", value: core.privileges.sandboxEscaped ? "ĐÃ MỞ" : "KÍN",
                       level: core.privileges.sandboxEscaped ? .ok : .bad,
                       note: core.privileges.sandboxEscaped
                        ? "Đọc được thư mục ngoài sandbox."
                        : "Chưa đọc được container của app khác.")
                CapRow(title: "task_for_pid", value: core.privileges.taskForPid ? "CÓ" : "KHÔNG",
                       level: core.privileges.taskForPid ? .ok : .bad,
                       note: core.privileges.taskForPid
                        ? "Gắn được vào pid khác."
                        : "Gọi thật lên pid 1 bị từ chối.")
                CapRow(title: "Kernel R/W", value: core.privileges.kernelRW ? "CÓ" : "KHÔNG",
                       level: core.privileges.kernelRW ? .ok : .bad,
                       note: core.privileges.note)
                CapRow(title: "Dấu hiệu JB", value: core.privileges.jailbreakMarkers.isEmpty ? "KHÔNG" : "\(core.privileges.jailbreakMarkers.count)",
                       level: core.privileges.jailbreakMarkers.isEmpty ? .bad : .ok,
                       note: core.privileges.jailbreakMarkers.isEmpty
                        ? "Không thấy đường dẫn jailbreak/TrollStore nào."
                        : core.privileges.jailbreakMarkers.prefix(3).joined(separator: " · "))
                CapRow(title: "TrollStore", value: core.privileges.trollStore ? "CÓ" : "KHÔNG",
                       level: core.privileges.trollStore ? .ok : .idle,
                       note: "Kiểm tra bằng scheme apple-magnifier:// — chỉ là dấu hiệu, không phải quyền.")

                NeonButton(title: "ĐO LẠI", icon: "arrow.clockwise", tint: Neon.cyan) {
                    core.refresh()
                }
            }
        }
    }

    // MARK: 6. Nói thật

    private var truthCard: some View {
        NeonCard(title: "PHẦN NÀY THẬT ĐẾN ĐÂU",
                 subtitle: "Không hứa, không giả",
                 icon: "info.circle",
                 accent: Neon.textDim) {
            VStack(alignment: .leading, spacing: 8) {
                Text("· Danh sách 79 khoá là thật: lấy từ libxpf trong IPA bạn gửi (danh sách `xfp_item_resolve`, `xfp_find_*`, `xfp_construct_*`).")
                Text("· Con số của từng khoá thì phụ thuộc build iOS. App không bịa số, cũng không lấy số của build khác.")
                Text("· Trên iOS 18.7.10 máy thường: sandbox còn kín, task_for_pid bị từ chối, không có kernel R/W. Vì vậy phần can thiệp trong game hiện là KHÔNG KHẢ DỤNG — đúng như bạn yêu cầu: không giả vờ chạy.")
                Text("· Muốn phần trong game chạy thật thì cần: bảng offset đúng build + môi trường thật sự ghi được vào tiến trình game (TrollStore/jailbreak + module có primitive). App chuẩn bị sẵn đường dẫn dữ liệu, không tự nhận đã có.")
            }
            .font(.system(size: 10, weight: .regular, design: .rounded))
            .foregroundColor(Neon.textDim)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Hành động

    private func writeNow() {
        guard let container = engine.containerPath else {
            core.feedback("Chưa lấy được container game trên máy này (sandbox chặn) — không có chỗ nào để ghi.")
            return
        }
        let (ok, msg) = core.writeToContainer(container: container)
        core.feedback((ok ? "" : "Không ghi: ") + msg)
    }

    private func importTable(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: url) else {
            core.feedback("Không đọc được tệp bảng.")
            return
        }

        if let table = try? JSONDecoder().decode(OffsetTable.self, from: data), !table.values.isEmpty {
            core.add(table)
            core.feedback("Đã nhập bảng \(table.name) (\(table.values.count) mục).")
            return
        }

        // Cho phép nhập dạng phẳng: {"kernel": {"khoá": "0x..."}}
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let kernel = obj["kernel"] as? [String: String], !kernel.isEmpty {
                var t = core.templateTable()
                t.name = url.deletingPathExtension().lastPathComponent
                t.source = "import:\(url.lastPathComponent)"
                t.values = kernel
                core.add(t)
                core.feedback("Đã nhập \(kernel.count) mục từ \(url.lastPathComponent).")
                return
            }
            if let flat = obj as? [String: String], !flat.isEmpty, flat.keys.contains(where: { $0.hasPrefix("kernelSymbol.") }) {
                var t = core.templateTable()
                t.name = url.deletingPathExtension().lastPathComponent
                t.source = "import:\(url.lastPathComponent)"
                t.values = flat
                core.add(t)
                core.feedback("Đã nhập \(flat.count) mục từ \(url.lastPathComponent).")
                return
            }
        }

        core.feedback("Tệp này không đúng dạng bảng offset (cần khoá `kernelSymbol.*`).")
    }

    private func share(_ table: OffsetTable) {
        guard let data = try? JSONEncoder().encode(table) else { return }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("pedinhios-offsets-\(table.build.isEmpty ? "unknown" : table.build).json")
        do {
            try data.write(to: url, options: .atomic)
            shareURL = url
            showShare = true
        } catch {
            core.feedback("Không tạo được tệp để chia sẻ.")
        }
    }
}

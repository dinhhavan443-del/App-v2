//
//  Fl0rkDNSView.swift
//  PEDINHIOS AIMLOCK · FL0RK CORE
//
//  Màn DNS: sửa danh sách host → ip, ghi thành tệp hosts trong container game,
//  rồi gọi sandbox_extension_consume cho đúng đường dẫn đó.
//
//  Bước nào lỗi thì hiện nguyên câu lỗi của hệ thống — không tự nhận đã ăn.
//

import SwiftUI

struct Fl0rkDNSView: View {

    @EnvironmentObject private var core: Fl0rkCore
    @EnvironmentObject private var engine: AimEngine
    var onMenu: () -> Void

    @State private var newHost: String = ""
    @State private var newIP: String = ""
    @State private var showHosts = false

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(subtitle: "FL0RK DNS · sandbox", onMenu: onMenu)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    pathCard
                    listCard
                    addCard
                    applyCard
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 28)
            }
        }
    }

    private var pathCard: some View {
        NeonCard(title: "Container game", subtitle: "nơi tệp hosts sẽ được ghi", icon: "shippingbox") {
            VStack(alignment: .leading, spacing: 8) {
                if let container = engine.containerPath, !container.isEmpty {
                    Text(container)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundColor(Neon.cyan)
                        .lineLimit(3)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Chưa dò được container. Mở TỔNG QUAN bấm dò lại, hoặc chọn app trong QUẢN LÝ TỆP.")
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundColor(Neon.warn)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var listCard: some View {
        NeonCard(title: "Bản ghi DNS", subtitle: "\(core.dnsEntries.count) dòng", icon: "network") {
            VStack(spacing: 0) {
                if core.dnsEntries.isEmpty {
                    Text("Chưa có dòng nào. Thêm ở ô bên dưới.")
                        .font(.system(size: 11, design: .rounded))
                        .foregroundColor(Neon.textDim)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(Array(core.dnsEntries.indices), id: \.self) { index in
                        HStack(spacing: 10) {
                            GlowToggle(isOn: Binding(
                                get: { core.dnsEntries[index].enabled },
                                set: { core.dnsEntries[index].enabled = $0 }
                            ), accent: Neon.cyan)
                                .scaleEffect(0.72)
                                .frame(width: 42)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(core.dnsEntries[index].host)
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundColor(core.dnsEntries[index].enabled ? Neon.text : Neon.textDim)
                                    .lineLimit(1)
                                Text(core.dnsEntries[index].ip)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(core.dnsEntries[index].enabled ? Neon.cyan : Neon.textDim)
                            }
                            Spacer(minLength: 0)

                            Button {
                                core.dnsEntries.remove(at: index)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(Neon.bad.opacity(0.85))
                                    .frame(width: 30, height: 30)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 6)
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

    private var addCard: some View {
        NeonCard(title: "Thêm dòng", subtitle: "host và ip", icon: "plus.circle") {
            VStack(spacing: 9) {
                TextField("host (vd api.example.com)", text: $newHost)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .font(.system(size: 12, design: .monospaced))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .background(Color.white.opacity(0.05),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                TextField("ip (vd 0.0.0.0)", text: $newIP)
                    .keyboardType(.numbersAndPunctuation)
                    .autocorrectionDisabled()
                    .font(.system(size: 12, design: .monospaced))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .background(Color.white.opacity(0.05),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                Button {
                    core.addDNS(host: newHost, ip: newIP)
                    newHost = ""
                    newIP = ""
                } label: {
                    Text("THÊM")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .tracking(1.2)
                        .foregroundColor(Neon.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Neon.brand, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var applyCard: some View {
        NeonCard(title: "Áp dụng", subtitle: "ghi hosts → consume", icon: "arrow.down.doc",
                 accent: Neon.purple) {
            VStack(spacing: 10) {
                Button {
                    core.applyDNS(container: engine.containerPath ?? "")
                } label: {
                    Text("GHI VÀO CONTAINER")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .tracking(1.2)
                        .foregroundColor(Neon.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Neon.brand, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    showHosts.toggle()
                } label: {
                    HStack {
                        Text(showHosts ? "ẨN NỘI DUNG TỆP" : "XEM NỘI DUNG TỆP")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .foregroundColor(Neon.cyan)
                        Spacer()
                        Image(systemName: showHosts ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(Neon.textDim)
                    }
                }
                .buttonStyle(.plain)

                if showHosts {
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(core.hostsFileContent)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(Neon.text.opacity(0.9))
                            .textSelection(.enabled)
                            .padding(10)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.black.opacity(0.35),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(Neon.warn)
                    Text("Bước consume cần API private. Máy không xuất ký hiệu đó thì app báo đúng là không có, không giả vờ thành công.")
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundColor(Neon.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

//
//  DashboardView.swift
//  PEDINHIOS AIMLOCK
//
//  Màn hình tổng quan: công tắc chính + trạng thái THẬT của máy.
//  Không có chỗ nào hiển thị "đã kết nối thành công" nếu chưa thật sự thấy payload.
//

import SwiftUI

struct DashboardView: View {

    @EnvironmentObject private var engine: AimEngine
    @EnvironmentObject private var power: PowerGuard

    var onMenu: () -> Void
    var onInfo: () -> Void

    private var switchBinding: Binding<Bool> {
        Binding(get: { engine.armed }, set: { engine.setArmed($0) })
    }

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(subtitle: DeviceProfile.shortLabel, onMenu: onMenu, onInfo: onInfo)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    appArtworkCard
                    masterCard
                    statusCard
                    blockerCard
                    targetCard
                    quickCard
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 28)
            }
        }
    }

    private var appArtworkCard: some View {
        NeonCard(title: "ẢNH ỨNG DỤNG", subtitle: "Chỗ trống để thêm ảnh sau", icon: "photo") {
            VStack(spacing: 8) {
                Image(systemName: "photo")
                    .font(.system(size: 30, weight: .light))
                    .foregroundColor(Neon.cyan.opacity(0.8))
                Text("KHU VỰC ẢNH")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(1.2)
                    .foregroundColor(Neon.textDim)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 110)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.02))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Neon.cyan.opacity(0.24), style: StrokeStyle(lineWidth: 1, dash: [6, 5]))
            )
        }
    }

    // MARK: - Công tắc chính

    private var masterCard: some View {
        NeonCard(title: "AIMLOCK",
                 subtitle: "Công tắc chính · trạng thái thật",
                 icon: "power",
                 accent: engine.armed ? Neon.cyan : Neon.textDim) {
            VStack(spacing: 12) {
                MasterSwitch(isOn: switchBinding, animated: !power.reduceMotionForPower)
                    .frame(height: 190)

                HStack(spacing: 6) {
                    StatusPill(text: engine.armed ? "ARMED" : "OFF",
                               level: engine.armed ? .ok : .idle,
                               pulsing: engine.armed && !power.reduceMotionForPower)
                    StatusPill(text: "CONTAINER \(engine.containerStateText)",
                               level: engine.containerPath == nil ? .warn : .ok)
                    StatusPill(text: "PAYLOAD \(engine.payloadStateText)",
                               level: engine.bridgeAlive ? .ok : .bad)
                }

                Text(engine.lastMessage)
                    .font(.system(size: 10.5, weight: .regular, design: .rounded))
                    .foregroundColor(Neon.textDim)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Trạng thái

    private var statusCard: some View {
        NeonCard(title: "TRẠNG THÁI", subtitle: "Đo lại lúc \(probedText)", icon: "waveform.path.ecg") {
            VStack(spacing: 9) {
                KeyValueRow(key: "Container \(engine.targetShort)",
                            value: engine.containerStateText,
                            accent: engine.containerPath == nil ? Neon.warn : Neon.ok)
                KeyValueRow(key: "Payload trong game",
                            value: engine.payloadStateText,
                            accent: engine.bridgeAlive ? Neon.ok : Neon.bad)
                KeyValueRow(key: "Heartbeat cuối", value: engine.heartbeatText)
                KeyValueRow(key: "Đẩy cấu hình", value: engine.pushText)
                KeyValueRow(key: "Thiết bị", value: DeviceProfile.marketingName)
                KeyValueRow(key: "iOS", value: "\(DeviceProfile.iosVersion) · build \(OffsetCore.shared.build.build)")
                KeyValueRow(key: "Kernel offset", value: OffsetCore.shared.statusShort,
                            accent: OffsetCore.shared.activeTable == nil ? Neon.warn : Neon.cyan)
                KeyValueRow(key: "Chip", value: DeviceProfile.chipFamily)
                KeyValueRow(key: "Pin", value: "\(power.batteryText) · \(power.charging ? "đang sạc" : "dùng pin")",
                            accent: power.batteryPercent >= 0 && power.batteryPercent <= 20 && !power.charging ? Neon.warn : Neon.text)

                Divider().background(Color.white.opacity(0.08)).padding(.vertical, 2)

                HStack(spacing: 8) {
                    NeonButton(title: engine.probing ? "ĐANG ĐO…" : "ĐO LẠI QUYỀN",
                               icon: "arrow.clockwise", tint: Neon.cyan) {
                        engine.refreshEnvironment()
                    }
                    NeonButton(title: "ĐẶT LẠI", icon: "arrow.counterclockwise", tint: Neon.bad) {
                        engine.resetAll()
                    }
                }
            }
        }
    }

    private var probedText: String {
        guard let date = engine.caps.probedAt else { return "—" }
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: date)
    }

    // MARK: - Điều kiện bật

    @ViewBuilder
    private var blockerCard: some View {
        if engine.canArm {
            NeonCard(title: "ĐIỀU KIỆN", subtitle: "Đủ để bật", icon: "checkmark.seal", accent: Neon.ok) {
                CapRow(title: "Quyền truy cập container", value: "OK", level: .ok,
                       note: "App đọc được thư mục dữ liệu của \(engine.targetShort).")
                CapRow(title: "Payload phản hồi", value: "OK", level: .ok,
                       note: "Payload trong game đang gửi heartbeat.")
            }
        } else {
            NeonCard(title: "VÌ SAO CHƯA BẬT ĐƯỢC",
                     subtitle: "App không giả vờ — đây là chặn thật của iOS",
                     icon: "exclamationmark.triangle",
                     accent: Neon.warn) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(engine.armBlockers, id: \.self) { reason in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "xmark.octagon")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(Neon.bad)
                                .padding(.top, 1)
                            Text(reason)
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                .foregroundColor(Neon.text.opacity(0.85))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    InlineNote(text: "Công tắc này chỉ nói về việc can thiệp LÚC GAME ĐANG CHẠY. Máy không có môi trường thì nó luôn OFF — không phải app hỏng. 4 đường ngoại tuyến vẫn chạy được ngay: bóc offset · sửa IPA · nhúng dylib · tự ký (mở IPA LAB).",
                               icon: "lock.shield", tint: Neon.warn)

                    NeonButton(title: "XEM CHI TIẾT Ở MỤC HỆ THỐNG", icon: "cpu", tint: Neon.cyan) {
                        engine.refreshEnvironment()
                    }
                }
            }
        }
    }

    // MARK: - Chọn game

    private var targetCard: some View {
        NeonCard(title: "GAME ĐÍCH", subtitle: "Tự dò bản đã cài", icon: "gamecontroller") {
            VStack(spacing: 8) {
                ForEach(ContainerAccess.targets) { target in
                    let state = engine.caps.install(target.id)
                    Button {
                        engine.targetID = target.id
                        engine.refreshEnvironment()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: engine.targetID == target.id ? "largecircle.fill.circle" : "circle")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(engine.targetID == target.id ? Neon.cyan : Neon.textDim)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(target.name)
                                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                    .foregroundColor(Neon.text)
                                Text(state.detail)
                                    .font(.system(size: 9.5, weight: .regular, design: .rounded))
                                    .foregroundColor(Neon.textDim)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 6)
                            StatusPill(text: state.text, level: state.level)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(engine.targetID == target.id ? Neon.cyan.opacity(0.08) : Color.white.opacity(0.02))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(engine.targetID == target.id ? Neon.cyan.opacity(0.35) : Color.white.opacity(0.06), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }

                InlineNote(text: "“KHÔNG XÁC ĐỊNH” nghĩa là iOS chặn cả 3 cách kiểm tra — app không đoán bừa thành “đã cài”.")
            }
        }
    }

    // MARK: - Bật nhanh

    private var quickCard: some View {
        NeonCard(title: "BẬT NHANH", subtitle: engine.armed ? "Có hiệu lực ngay" : "Chỉ ghi cấu hình, chưa có hiệu lực",
                 icon: "bolt", accent: engine.armed ? Neon.cyan : Neon.warn) {
            VStack(spacing: 10) {
                quickRow(title: "Tâm ngắm", icon: "scope", isOn: $engine.aimOn)
                Divider().background(Color.white.opacity(0.06))
                quickRow(title: "Bắn tự động", icon: "hand.tap", isOn: $engine.triggerOn)
                Divider().background(Color.white.opacity(0.06))
                quickRow(title: "ESP khung / máu", icon: "viewfinder", isOn: $engine.espOn)
                Divider().background(Color.white.opacity(0.06))
                quickRow(title: "Radar", icon: "dot.radiowaves.left.and.right", isOn: $engine.radar)
            }
        }
    }

    private func quickRow(title: String, icon: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(isOn.wrappedValue ? Neon.cyan : Neon.textDim)
                .frame(width: 20)
            Text(title)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundColor(Neon.text.opacity(0.9))
            Spacer(minLength: 6)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(Neon.cyan)
        }
    }
}

// MARK: - Bảng thông tin

struct InfoSheet: View {

    @EnvironmentObject private var engine: AimEngine
    @Environment(\.presentationMode) private var presentation

    var body: some View {
        ZStack {
            NeonBackground()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("PEDINHIOS AIMLOCK")
                                .font(.system(size: 18, weight: .heavy, design: .rounded))
                                .tracking(1.6)
                                .foregroundStyle(Neon.brand)
                            Text("Bản 2.0 · Universal iOS")
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .foregroundColor(Neon.textDim)
                        }
                        Spacer()
                        Button {
                            presentation.wrappedValue.dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(Neon.textDim)
                                .frame(width: 34, height: 34)
                                .background(Neon.cardFill, in: Circle())
                        }
                        .buttonStyle(.plain)
                    }

                    NeonCard(title: "NGUYÊN TẮC", subtitle: "Không báo sai", icon: "shield.lefthalf.filled", accent: Neon.ok) {
                        VStack(alignment: .leading, spacing: 8) {
                            InlineNote(text: "App chỉ hiện những gì đo được. Không có “kết nối thành công” giả, không có “đã có quyền” giả.", icon: "checkmark.seal", tint: Neon.ok)
                            InlineNote(text: "Tính năng nào iOS không cho phép thì hiện đúng là không khả dụng và công tắc tự trả về OFF.", icon: "lock.shield", tint: Neon.warn)
                            InlineNote(text: "Không chạy nền, không giữ màn hình sáng, không quét liên tục — máy bớt nóng và bớt hao pin.", icon: "battery.75", tint: Neon.cyan)
                        }
                    }

                    NeonCard(title: "THIẾT BỊ", subtitle: DeviceProfile.shortLabel, icon: "iphone") {
                        VStack(spacing: 8) {
                            KeyValueRow(key: "Model", value: DeviceProfile.marketingName)
                            KeyValueRow(key: "Mã máy", value: DeviceProfile.machine)
                            KeyValueRow(key: "iOS", value: "\(DeviceProfile.iosVersion) · build \(OffsetCore.shared.build.build)")
                KeyValueRow(key: "Kernel offset", value: OffsetCore.shared.statusShort,
                            accent: OffsetCore.shared.activeTable == nil ? Neon.warn : Neon.cyan)
                            KeyValueRow(key: "Màn hình", value: "\(DeviceProfile.screenPoints) pt · \(DeviceProfile.screenScale)")
                            KeyValueRow(key: "Tương thích", value: DeviceProfile.meetsMinimumOS ? "iOS 15+" : "cần iOS 15 trở lên",
                                        accent: DeviceProfile.meetsMinimumOS ? Neon.ok : Neon.warn)
                        }
                        InlineNote(text: DeviceProfile.compatibilityNote)
                    }

                    NeonCard(title: "GHI CHÚ", subtitle: nil, icon: "text.alignleft") {
                        Text("Bản này giữ nguyên giao diện Cyber Neon Pedinhios. Toàn bộ trạng thái lấy từ máy thật, không lấy từ giá trị mặc định.")
                            .font(.system(size: 11, weight: .regular, design: .rounded))
                            .foregroundColor(Neon.textDim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(16)
            }
        }
    }
}

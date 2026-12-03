//
//  SystemView.swift
//  PEDINHIOS AIMLOCK
//
//  Ma trận quyền thật của máy + tình trạng pin. Mọi dòng đều lấy từ lần đo thật.
//

import SwiftUI

struct SystemView: View {

    @EnvironmentObject private var engine: AimEngine
    @EnvironmentObject private var power: PowerGuard
    var onMenu: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(subtitle: "HỆ THỐNG · iOS \(DeviceProfile.iosVersion)", onMenu: onMenu)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    capsCard
                    targetsCard
                    compatibilityCard
                    powerCard
                    whyCard
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 28)
            }
        }
    }

    private var capsCard: some View {
        NeonCard(title: "QUYỀN THẬT", subtitle: "Đo bằng cách thử, không đoán", icon: "lock.shield") {
            VStack(alignment: .leading, spacing: 4) {
                CapRow(title: "Thoát sandbox",
                       value: engine.caps.sandboxEscaped ? "CÓ" : "KHÔNG",
                       level: engine.caps.sandboxEscaped ? .ok : .bad,
                       note: engine.caps.sandboxEscaped
                        ? "App đọc được thư mục hệ thống ngoài sandbox."
                        : "App vẫn nằm trong sandbox — đọc thư mục của app khác bị chặn.")

                CapRow(title: "task_for_pid",
                       value: engine.caps.taskForPid ? "CÓ" : "KHÔNG",
                       level: engine.caps.taskForPid ? .ok : .bad,
                       note: engine.caps.taskForPid
                        ? "Có quyền gắn vào tiến trình khác."
                        : "Gọi thật lên pid 1 bị từ chối — không gắn được vào tiến trình game.")

                CapRow(title: "Đọc/ghi kernel",
                       value: "KHÔNG",
                       level: .bad,
                       note: engine.caps.kernelNote)

                Divider().background(Color.white.opacity(0.06)).padding(.vertical, 4)

                CapRow(title: "Container game",
                       value: engine.containerPath == nil ? "KHÔNG" : "CÓ",
                       level: engine.containerPath == nil ? .bad : .ok,
                       note: engine.containerPath == nil
                        ? "Chưa mở được thư mục dữ liệu của \(engine.targetShort)."
                        : "Đã mở được thư mục dữ liệu của \(engine.targetShort).")

                NeonButton(title: engine.probing ? "ĐANG ĐO…" : "ĐO LẠI TOÀN BỘ", icon: "arrow.clockwise") {
                    engine.refreshEnvironment()
                }
                .padding(.top, 6)
            }
        }
    }

    private var targetsCard: some View {
        NeonCard(title: "GAME TRÊN MÁY", subtitle: "Dò bằng 3 cách độc lập", icon: "gamecontroller") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(ContainerAccess.targets) { target in
                    let state = engine.caps.install(target.id)
                    CapRow(title: target.name, value: state.text, level: state.level, note: state.detail)
                }
            }
        }
    }

    private var compatibilityCard: some View {
        NeonCard(title: "TƯƠNG THÍCH", subtitle: "iOS 15 trở lên", icon: "iphone") {
            VStack(spacing: 8) {
                KeyValueRow(key: "Thiết bị", value: DeviceProfile.marketingName)
                KeyValueRow(key: "iOS", value: DeviceProfile.iosVersion)
                KeyValueRow(key: "Chip", value: DeviceProfile.chipFamily)
                KeyValueRow(key: "Kiến trúc", value: DeviceProfile.isArm64e ? "arm64e" : "arm64")
                InlineNote(text: DeviceProfile.compatibilityNote)
            }
        }
    }

    private var powerCard: some View {
        NeonCard(title: "PIN & NHIỆT", subtitle: power.powerNote, icon: "battery.75", accent: Neon.ok) {
            VStack(spacing: 8) {
                KeyValueRow(key: "Mức pin", value: power.batteryText,
                            accent: power.batteryPercent >= 0 && power.batteryPercent <= 20 && !power.charging ? Neon.warn : Neon.text)
                KeyValueRow(key: "Trạng thái", value: power.charging ? "đang sạc" : "dùng pin")
                KeyValueRow(key: "Tiết kiệm pin", value: power.lowPower ? "BẬT" : "TẮT",
                            accent: power.lowPower ? Neon.warn : Neon.text)
                KeyValueRow(key: "Nhiệt độ máy", value: power.thermalText,
                            accent: power.thermal == .serious || power.thermal == .critical ? Neon.bad : Neon.text)
                KeyValueRow(key: "Giảm hiệu ứng", value: power.reduceMotionForPower ? "CÓ" : "KHÔNG")

                Divider().background(Color.white.opacity(0.06)).padding(.vertical, 4)

                VStack(alignment: .leading, spacing: 7) {
                    InlineNote(text: "App không chạy nền, không giữ màn hình sáng, không bật GPS.")
                    InlineNote(text: "Vòng quét tự dừng khi app xuống nền và tự giãn nhịp khi máy bật Tiết kiệm pin hoặc nóng lên.")
                    InlineNote(text: "Hiệu ứng động tự tắt khi máy nóng hoặc đang tiết kiệm pin.")
                }
            }
        }
    }

    private var whyCard: some View {
        NeonCard(title: "VÌ SAO BỊ CHẶN", subtitle: "Sự thật, không tô hồng", icon: "questionmark.circle") {
            VStack(alignment: .leading, spacing: 8) {
                InlineNote(text: "iOS 15 trở lên chỉ cho app đọc thư mục của chính nó. Muốn đọc container của game khác phải có quyền hệ thống thật.")
                InlineNote(text: "Công cụ tuyên bố “kết nối thành công” mà không cần quyền nào thì đó là hiển thị giả — bản này bỏ hẳn cách làm đó.")
                InlineNote(text: "Nếu máy bạn đã có môi trường đủ quyền, app sẽ tự nhận và bật được. Không đủ thì nó nói thẳng và giữ công tắc ở OFF.",
                           icon: "checkmark.shield", tint: Neon.ok)
            }
        }
    }
}

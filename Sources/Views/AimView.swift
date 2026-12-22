//
//  AimView.swift
//  PEDINHIOS AIMLOCK
//
//  Cấu hình tâm ngắm. Chỉ chỉnh được thông số, hiệu lực thật vẫn phụ thuộc
//  trạng thái AIMLOCK ở màn hình Tổng quan.
//

import SwiftUI

// MARK: - Chọn nhanh

struct NeonSegmented: View {
    var options: [String]
    @Binding var index: Int
    var onSelect: ((Int) -> Void)? = nil

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options.indices, id: \.self) { i in
                Button {
                    index = i
                    onSelect?(i)
                } label: {
                    Text(options[i])
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .tracking(0.4)
                        .foregroundColor(index == i ? Neon.black : Neon.textDim)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(index == i ? Neon.cyan.opacity(0.92) : Color.white.opacity(0.04))
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct AimView: View {

    @EnvironmentObject private var engine: AimEngine
    var onMenu: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(subtitle: "AIM CORE · \(engine.targetShort)", onMenu: onMenu)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    if !engine.armed {
                        banner
                    }
                    aimCard
                    targetCard
                    weaponCard
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 28)
            }
        }
    }

    private var banner: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Neon.warn)
            Text("AIMLOCK đang OFF. Thông số dưới đây chỉ được lưu lại, chưa đẩy sang game nên chưa có hiệu lực.")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundColor(Neon.text.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Neon.warn.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Neon.warn.opacity(0.3), lineWidth: 1))
    }

    private var aimCard: some View {
        NeonCard(title: "TÂM NGẮM", subtitle: "Bán kính, độ mượt, dự đoán", icon: "scope") {
            VStack(spacing: 12) {
                ToggleRow(title: "Tâm ngắm", detail: "Bám mục tiêu trong bán kính",
                          icon: "scope", isOn: $engine.aimOn)
                Divider().background(Color.white.opacity(0.06))
                ToggleRow(title: "Bắn tự động", detail: "Tự bóp cò khi khoá được mục tiêu",
                          icon: "hand.tap", isOn: $engine.triggerOn, accent: Neon.magenta)

                Divider().background(Color.white.opacity(0.06))

                TuneRow(title: "Bán kính khoá", unit: "°", value: $engine.fov, range: 20...360, step: 5)
                TuneRow(title: "Độ mượt", unit: "%", value: Binding(
                    get: { engine.smooth * 100 },
                    set: { engine.smooth = $0 / 100 }
                ), range: 5...100, step: 5, accent: Neon.purple)
                TuneRow(title: "Dự đoán di chuyển", unit: "%", value: Binding(
                    get: { engine.prediction * 100 },
                    set: { engine.prediction = $0 / 100 }
                ), range: 0...100, step: 5, accent: Neon.magenta)
                TuneRow(title: "Khoảng cách tối đa", unit: "m", value: $engine.maxDistance, range: 10...300, step: 10)
            }
        }
    }

    private var targetCard: some View {
        NeonCard(title: "CHỌN MỤC TIÊU", subtitle: "Vị trí khoá và ưu tiên", icon: "target") {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("KHÓA VÀO")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .tracking(1.2)
                        .foregroundColor(Neon.textDim)
                    NeonSegmented(options: ["ĐẦU", "NGỰC", "GẦN TÂM"], index: $engine.targetMode)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("ƯU TIÊN")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .tracking(1.2)
                        .foregroundColor(Neon.textDim)
                    NeonSegmented(options: ["GẦN NHẤT", "MÁU THẤP"], index: $engine.priority)
                }

                Divider().background(Color.white.opacity(0.06))

                ToggleRow(title: "Bỏ qua người đã gục", detail: "Không khoá mục tiêu đang nằm",
                          icon: "figure.fall", isOn: $engine.ignoreKnocked)
            }
        }
    }

    private var weaponCard: some View {
        NeonCard(title: "SÚNG", subtitle: "Giảm giật và tốc độ", icon: "flame", accent: Neon.magenta) {
            VStack(spacing: 10) {
                ToggleRow(title: "Không giật", detail: "Triệt độ nảy khi bắn", icon: "arrow.up.and.down",
                          isOn: $engine.noRecoil, accent: Neon.magenta)
                Divider().background(Color.white.opacity(0.06))
                ToggleRow(title: "Không tản", detail: "Loại bỏ độ tản đạn", icon: "arrow.left.and.right",
                          isOn: $engine.noSpread, accent: Neon.magenta)
                Divider().background(Color.white.opacity(0.06))
                ToggleRow(title: "Bắn nhanh", detail: "Tăng nhịp bắn", icon: "bolt.fill",
                          isOn: $engine.rapidFire, accent: Neon.magenta)
                Divider().background(Color.white.opacity(0.06))
                ToggleRow(title: "Nạp nhanh", detail: "Rút ngắn thời gian thay băng", icon: "arrow.triangle.2.circlepath",
                          isOn: $engine.fastReload, accent: Neon.magenta)

                InlineNote(text: "Các mục này chỉ có tác dụng khi payload trong game đọc được cấu hình — xem mục Tổng quan để biết payload có đang chạy hay không.")
            }
        }
    }
}

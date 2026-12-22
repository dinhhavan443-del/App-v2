//
//  Chrome.swift
//  PEDINHIOS AIMLOCK
//
//  Khung giao diện dùng chung: header, menu trượt, hàng thông tin, nút neon.
//

import SwiftUI

// MARK: - Section của menu

enum AppSection: String, CaseIterable, Identifiable {
    case dashboard, aim, visual, patch, files, browser, lab, scout, kernel, matrix, autoKernel, fl0rk, fl0rkESP, fl0rkDNS, fl0rkLog, system, guide

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "TỔNG QUAN"
        case .aim:       return "AIM CORE"
        case .visual:    return "ESP / RADAR"
        case .patch:     return "PATCH 3105"
        case .files:     return "TỆP CỦA TÔI"
        case .browser:   return "QUẢN LÝ TỆP"
        case .lab:       return "IPA LAB"
        case .scout:     return "DỮ LIỆU GAME"
        case .kernel:    return "KERNEL / OFFSET"
        case .matrix:    return "MA TRẬN KERNEL"
        case .autoKernel: return "AUTO KERNEL"
        case .fl0rk:     return "FL0RK CORE"
        case .fl0rkESP:  return "FL0RK ESP"
        case .fl0rkDNS:  return "FL0RK DNS"
        case .fl0rkLog:  return "FL0RK LOG"
        case .system:    return "HỆ THỐNG"
        case .guide:     return "HƯỚNG DẪN"
        }
    }

    var subtitle: String {
        switch self {
        case .dashboard: return "Trạng thái thật của máy"
        case .aim:       return "Tâm ngắm, độ mượt, dự đoán"
        case .visual:    return "Khung, tên, máu, radar"
        case .patch:     return "Gói thay tệp trong game"
        case .files:     return "Chọn và quản lý tệp"
        case .browser:   return "Duyệt toàn bộ tệp · kiểu Filza"
        case .lab:       return "Sửa gói IPA thật trên máy"
        case .scout:     return "Dò container, đọc và sửa tệp thật"
        case .kernel:    return "Bảng offset thật cho đúng build"
        case .matrix:    return "Kernel hỗ trợ máy nào, vì sao"
        case .autoKernel: return "Tự dò kernel, không cần jailbreak"
        case .fl0rk:     return "Task port, bộ nhớ, symbol"
        case .fl0rkESP:  return "Chọn mục tiêu, xem trước"
        case .fl0rkDNS:  return "Tệp hosts + sandbox"
        case .fl0rkLog:  return "Nhật ký lời gọi thật"
        case .system:    return "Quyền, thiết bị, pin"
        case .guide:     return "Cách dùng và giới hạn"
        }
    }

    var icon: String {
        switch self {
        case .dashboard: return "square.grid.2x2"
        case .aim:       return "scope"
        case .visual:    return "eye"
        case .patch:     return "shippingbox"
        case .files:     return "folder"
        case .browser:   return "externaldrive.fill.badge.checkmark"
        case .lab:       return "shippingbox.circle"
        case .scout:     return "externaldrive.badge.magnifyingglass"
        case .kernel:    return "memorychip"
        case .matrix:    return "tablecells"
        case .autoKernel: return "bolt.circle.fill"
        case .fl0rk:     return "cpu.fill"
        case .fl0rkESP:  return "scope"
        case .fl0rkDNS:  return "network"
        case .fl0rkLog:  return "list.bullet.rectangle"
        case .system:    return "cpu"
        case .guide:     return "book"
        }
    }
}

// MARK: - Header

struct AppHeader: View {
    var title: String = "PEDINHIOS"
    var subtitle: String
    var onMenu: () -> Void
    var onInfo: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Button(action: onMenu) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Neon.cyan)
                    .frame(width: 40, height: 40)
                    .background(Neon.cardFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Neon.cyan.opacity(0.35), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Mở menu")

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .tracking(1.6)
                    .foregroundStyle(Neon.brand)
                Text(subtitle)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundColor(Neon.textDim)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if let onInfo {
                Button(action: onInfo) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Neon.textDim)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

// MARK: - Menu trượt

struct DrawerMenu: View {
    @Binding var selection: AppSection
    @Binding var isOpen: Bool
    @EnvironmentObject private var engine: AimEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text("PEDINHIOS")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .tracking(2)
                    .foregroundStyle(Neon.brand)
                Text("AIMLOCK · Universal iOS")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .tracking(1.4)
                    .foregroundColor(Neon.textDim)
            }
            .padding(.horizontal, 18)
            .padding(.top, 26)
            .padding(.bottom, 14)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 5) {
                    ForEach(AppSection.allCases) { section in
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                selection = section
                                isOpen = false
                            }
                        } label: {
                            HStack(spacing: 11) {
                                Image(systemName: section.icon)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(selection == section ? Neon.cyan : Neon.textDim)
                                    .frame(width: 22)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(section.title)
                                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                        .tracking(0.8)
                                        .foregroundColor(selection == section ? Neon.text : Neon.text.opacity(0.75))
                                    Text(section.subtitle)
                                        .font(.system(size: 9.5, weight: .regular, design: .rounded))
                                        .foregroundColor(Neon.textDim)
                                }
                                Spacer(minLength: 0)

                                if selection == section {
                                    Circle().fill(Neon.cyan).frame(width: 5, height: 5)
                                        .neonGlow(Neon.cyan, radius: 6, opacity: 0.9)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(selection == section ? Neon.cyan.opacity(0.10) : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(selection == section ? Neon.cyan.opacity(0.35) : Color.clear, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 16)
            }

            Divider().background(Color.white.opacity(0.08))

            VStack(alignment: .leading, spacing: 6) {
                Text(DeviceProfile.marketingName)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundColor(Neon.text)
                Text("iOS \(DeviceProfile.iosVersion) · \(DeviceProfile.chipFamily)")
                    .font(.system(size: 10, weight: .regular, design: .rounded))
                    .foregroundColor(Neon.textDim)
                HStack(spacing: 6) {
                    StatusPill(text: engine.armed ? "ARMED" : "OFF", level: engine.armed ? .ok : .idle)
                    StatusPill(text: engine.containerPath == nil ? "NO CONTAINER" : "CONTAINER OK",
                               level: engine.containerPath == nil ? .warn : .ok)
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
        }
        .frame(width: 292)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            ZStack {
                Neon.blackSoft
                LinearGradient(colors: [Neon.purple.opacity(0.16), Color.clear],
                               startPoint: .topTrailing, endPoint: .bottomLeading)
            }
        )
        .overlay(
            Rectangle()
                .fill(Neon.brand)
                .frame(width: 1)
                .opacity(0.5),
            alignment: .trailing
        )
        .ignoresSafeArea(edges: .vertical)
    }
}

// MARK: - Hàng thông tin

struct KeyValueRow: View {
    var key: String
    var value: String
    var accent: Color = Neon.text

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(key)
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundColor(Neon.textDim)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundColor(accent)
                .multilineTextAlignment(.trailing)
        }
    }
}

struct CapRow: View {
    var title: String
    var value: String
    var level: Level
    var note: String?

    private var color: Color {
        switch level {
        case .ok: return Neon.ok
        case .warn: return Neon.warn
        case .bad: return Neon.bad
        case .idle: return Neon.textDim
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Circle().fill(color).frame(width: 6, height: 6)
                    .neonGlow(color, radius: 5, opacity: 0.7)
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundColor(Neon.text)
                Spacer(minLength: 6)
                Text(value)
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundColor(color)
            }
            if let note {
                Text(note)
                    .font(.system(size: 10, weight: .regular, design: .rounded))
                    .foregroundColor(Neon.textDim)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 14)
            }
        }
        .padding(.vertical, 3)
    }
}

// MARK: - Nút neon

struct NeonButton: View {
    var title: String
    var icon: String = "bolt.fill"
    var tint: Color = Neon.cyan
    var filled: Bool = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 11, weight: .bold))
                Text(title)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .tracking(0.6)
            }
            .foregroundColor(filled ? Neon.black : tint)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(filled ? tint.opacity(0.92) : tint.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(tint.opacity(filled ? 0 : 0.4), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Dòng ghi chú

struct InlineNote: View {
    var text: String
    var icon: String = "info.circle"
    var tint: Color = Neon.textDim

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(tint)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 10.5, weight: .regular, design: .rounded))
                .foregroundColor(Neon.textDim)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

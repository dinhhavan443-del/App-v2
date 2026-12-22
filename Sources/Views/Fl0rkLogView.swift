//
//  Fl0rkLogView.swift
//  PEDINHIOS AIMLOCK · FL0RK CORE
//
//  Nhật ký tầng engine: mỗi lời gọi hệ thống đều để lại một dòng thật.
//  Đây là chỗ để soi khi một bước báo lỗi — câu lỗi giữ nguyên, không bị làm mềm.
//

import SwiftUI

struct Fl0rkLogView: View {

    @EnvironmentObject private var core: Fl0rkCore
    var onMenu: () -> Void

    @State private var tagFilter: String = "TẤT CẢ"

    private let tags = ["TẤT CẢ", "CORE", "PROBE", "ATTACH", "IMAGE", "SYMBOL", "READ", "DNS", "LICENSE"]

    private var rows: [Fl0rkLog] {
        guard tagFilter != "TẤT CẢ" else { return core.logs }
        return core.logs.filter { $0.tag == tagFilter }
    }

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(subtitle: "FL0RK LOG · \(core.logs.count) dòng", onMenu: onMenu)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(tags, id: \.self) { tag in
                        Button {
                            tagFilter = tag
                        } label: {
                            Text(tag)
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .tracking(0.6)
                                .foregroundColor(tagFilter == tag ? Neon.black : Neon.textDim)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    Group {
                                        if tagFilter == tag {
                                            Capsule().fill(Neon.brand)
                                        } else {
                                            Capsule().fill(Color.white.opacity(0.06))
                                        }
                                    }
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }

            ScrollView(showsIndicators: false) {
                VStack(spacing: 10) {
                    if rows.isEmpty {
                        NeonCard(title: "Chưa có dòng nào", subtitle: nil, icon: "doc.text") {
                            Text("Thao tác ở các màn FL0RK khác rồi quay lại đây xem.")
                                .font(.system(size: 11, design: .rounded))
                                .foregroundColor(Neon.textDim)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        NeonCard(title: "Nhật ký", subtitle: "mới nhất ở trên", icon: "list.bullet.rectangle") {
                            VStack(spacing: 0) {
                                ForEach(rows) { entry in
                                    HStack(alignment: .top, spacing: 8) {
                                        Circle()
                                            .fill(color(for: entry.level))
                                            .frame(width: 5, height: 5)
                                            .padding(.top, 5)

                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(entry.tag)
                                                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                                                    .tracking(0.8)
                                                    .foregroundColor(Neon.cyan)
                                                Text(Self.timeFormatter.string(from: entry.at))
                                                    .font(.system(size: 9, design: .monospaced))
                                                    .foregroundColor(Neon.textDim)
                                            }
                                            Text(entry.text)
                                                .font(.system(size: 10.5, design: .monospaced))
                                                .foregroundColor(Neon.text.opacity(0.9))
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.vertical, 6)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .overlay(
                                        Rectangle()
                                            .fill(Color.white.opacity(0.05))
                                            .frame(height: 1),
                                        alignment: .bottom
                                    )
                                }
                            }
                        }
                    }

                    Button {
                        core.clearLogs()
                    } label: {
                        Text("XOÁ NHẬT KÝ")
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .tracking(1.2)
                            .foregroundColor(Neon.bad)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(Neon.bad.opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Neon.bad.opacity(0.35), lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 28)
            }
        }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private func color(for level: Level) -> Color {
        switch level {
        case .ok:   return Neon.ok
        case .warn: return Neon.warn
        case .bad:  return Neon.bad
        case .idle: return Neon.textDim
        }
    }
}

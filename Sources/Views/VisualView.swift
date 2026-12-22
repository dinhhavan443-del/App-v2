//
//  VisualView.swift
//  PEDINHIOS AIMLOCK
//
//  Cấu hình hiển thị trong game (ESP + radar).
//

import SwiftUI

struct VisualView: View {

    @EnvironmentObject private var engine: AimEngine
    var onMenu: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(subtitle: "ESP / RADAR · \(engine.targetShort)", onMenu: onMenu)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    NeonCard(title: "ESP", subtitle: "Vẽ thông tin mục tiêu", icon: "eye") {
                        VStack(spacing: 10) {
                            ToggleRow(title: "Bật ESP", detail: "Hiển thị mục tiêu trong tầm nhìn",
                                      icon: "eye.fill", isOn: $engine.espOn)

                            Divider().background(Color.white.opacity(0.06))

                            ToggleRow(title: "Khung", detail: "Viền quanh mục tiêu",
                                      icon: "viewfinder", isOn: $engine.espBox, disabled: !engine.espOn)
                            ToggleRow(title: "Đường nối", detail: "Đường chỉ từ tâm màn hình",
                                      icon: "line.diagonal", isOn: $engine.espLine, disabled: !engine.espOn)
                            ToggleRow(title: "Tên", detail: "Tên người chơi",
                                      icon: "textformat", isOn: $engine.espName, disabled: !engine.espOn)
                            ToggleRow(title: "Máu", detail: "Thanh máu trên đầu mục tiêu",
                                      icon: "heart.fill", isOn: $engine.espHealth, accent: Neon.bad, disabled: !engine.espOn)
                            ToggleRow(title: "Khoảng cách", detail: "Số mét tới mục tiêu",
                                      icon: "ruler", isOn: $engine.espDistance, disabled: !engine.espOn)
                        }
                    }

                    NeonCard(title: "RADAR", subtitle: "Bản đồ nhỏ", icon: "dot.radiowaves.left.and.right", accent: Neon.purple) {
                        VStack(spacing: 10) {
                            ToggleRow(title: "Bật radar", detail: "Hiện hướng mục tiêu quanh bạn",
                                      icon: "location.north.line", isOn: $engine.radar, accent: Neon.purple)
                            InlineNote(text: "Radar chỉ vẽ những gì payload đọc được. Không có dữ liệu thì không có hình — app không vẽ giả để trông như đang chạy.")
                        }
                    }

                    NeonCard(title: "LƯU Ý", subtitle: nil, icon: "exclamationmark.circle", accent: Neon.warn) {
                        InlineNote(text: "ESP và radar cần quyền đọc bộ nhớ game. Trên iOS không cấp quyền đó, các mục này sẽ không hiện trong game dù công tắc đang bật.",
                                   icon: "lock.shield", tint: Neon.warn)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 28)
            }
        }
    }
}

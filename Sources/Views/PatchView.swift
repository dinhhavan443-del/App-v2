//
//  PatchView.swift
//  PEDINHIOS AIMLOCK
//
//  Gói PATCH 3105: áp dụng / hoàn tác tệp trong container game.
//  Chỉ chạy khi app thật sự mở được container. Không mở được thì nói thật.
//

import SwiftUI

struct PatchView: View {

    @EnvironmentObject private var engine: AimEngine
    var onMenu: () -> Void

    @State private var confirmRestore = false

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(subtitle: "PATCH 3105 · \(engine.targetShort)", onMenu: onMenu)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    containerCard

                    if engine.packages.isEmpty {
                        NeonCard(title: "CHƯA CÓ GÓI", subtitle: "Thêm tệp .3105 ở mục Tệp của tôi", icon: "shippingbox", accent: Neon.warn) {
                            InlineNote(text: "App đang tìm gói trong thư mục riêng và trong bộ nhớ sẵn có của app.",
                                       icon: "folder", tint: Neon.warn)
                        }
                    } else {
                        ForEach(engine.packages) { pkg in
                            packageCard(pkg)
                        }
                    }

                    NeonCard(title: "HOÀN TÁC", subtitle: "Trả lại tệp gốc", icon: "arrow.uturn.backward", accent: Neon.bad) {
                        VStack(alignment: .leading, spacing: 10) {
                            InlineNote(text: "Mỗi lần áp dụng, app sao lưu tệp gốc trước. Hoàn tác sẽ trả lại đúng tệp đã sao lưu.",
                                       icon: "externaldrive.badge.timemachine")
                            NeonButton(title: confirmRestore ? "BẤM LẦN NỮA ĐỂ HOÀN TÁC" : "KHÔI PHỤC TẤT CẢ",
                                       icon: "arrow.uturn.backward", tint: Neon.bad, filled: confirmRestore) {
                                if confirmRestore {
                                    engine.restorePatches()
                                    confirmRestore = false
                                } else {
                                    confirmRestore = true
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 28)
            }
        }
    }

    private var containerCard: some View {
        let target = engine.patchContainer
        let chosen = engine.patchContainerIsUserChosen

        return NeonCard(title: chosen ? "ĐÍCH PATCH (BẠN CHỌN)" : "CONTAINER GAME",
                        subtitle: "Điều kiện bắt buộc",
                        icon: "folder.badge.gearshape",
                        accent: target == nil ? Neon.warn : Neon.ok) {
            VStack(alignment: .leading, spacing: 8) {
                KeyValueRow(key: engine.targetName,
                            value: target == nil ? "CHƯA CÓ ĐÍCH" : "ĐÃ MỞ",
                            accent: target == nil ? Neon.warn : Neon.ok)
                if let path = target {
                    Text(path)
                        .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                        .foregroundColor(Neon.textDim)
                        .lineLimit(2)
                        .truncationMode(.middle)
                } else {
                    InlineNote(text: "Chưa có đích patch. Vào QUẢN LÝ TỆP để chọn thư mục của game (nếu iOS cho), hoặc cài bản TrollStore để mở thẳng container.",
                               icon: "lock.shield", tint: Neon.warn)
                }

                if chosen {
                    InlineNote(text: "Đích này do bạn tự chọn trong Quản lý tệp. App chỉ ghi được nếu iOS thật sự cho ghi — không ghi được thì báo lỗi, không giả vờ.",
                               icon: "hand.point.up.left.fill", tint: Neon.cyan)
                }

                HStack(spacing: 8) {
                    NeonButton(title: "THỬ MỞ LẠI", icon: "arrow.clockwise", tint: Neon.cyan) {
                        engine.refreshEnvironment()
                    }
                    if chosen {
                        NeonButton(title: "BỎ ĐÍCH TỰ CHỌN", icon: "xmark", tint: Neon.bad) {
                            engine.patchTargetPath = nil
                        }
                    }
                }
            }
        }
    }

    private func packageCard(_ pkg: PatchPackage) -> some View {
        let applied = engine.isPatchApplied(pkg)
        return NeonCard(title: pkg.name,
                        subtitle: "\(pkg.shortBundle) · \(pkg.rules.count) tệp",
                        icon: "shippingbox",
                        accent: applied ? Neon.ok : Neon.cyan) {
            VStack(alignment: .leading, spacing: 9) {
                KeyValueRow(key: "Mã gói", value: String(pkg.id.prefix(10)) + (pkg.id.count > 10 ? "…" : ""))
                KeyValueRow(key: "Tác giả", value: pkg.author)
                KeyValueRow(key: "Ngày tạo", value: pkg.createdAt)
                KeyValueRow(key: "Trạng thái",
                            value: applied ? "ĐÃ ÁP DỤNG" : "CHƯA ÁP DỤNG",
                            accent: applied ? Neon.ok : Neon.textDim)

                if applied {
                    NeonButton(title: "ĐÃ ÁP DỤNG", icon: "checkmark.seal.fill", tint: Neon.ok) {}
                } else {
                    NeonButton(title: "ÁP DỤNG", icon: "arrow.down.to.line", tint: Neon.cyan, filled: false) {
                        engine.applyPatch(pkg)
                    }
                }
            }
        }
    }
}

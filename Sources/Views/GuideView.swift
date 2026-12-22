//
//  GuideView.swift
//  PEDINHIOS AIMLOCK
//
//  Hướng dẫn dùng và giới hạn thật của bản Universal iOS.
//

import SwiftUI

struct GuideView: View {

    @EnvironmentObject private var engine: AimEngine
    var onMenu: () -> Void

    private struct Step: Identifiable {
        let id = UUID()
        let index: String
        let title: String
        let detail: String
        let icon: String
    }

    private var steps: [Step] {
        [
            Step(index: "01", title: "Đo lại quyền", detail: "Mở Tổng quan, bấm ĐO LẠI QUYỀN để app thử thật các quyền trên máy này.", icon: "arrow.clockwise"),
            Step(index: "02", title: "Chọn game đích", detail: "App tự dò Free Fire / FF MAX / FF SG. Hiện KHÔNG XÁC ĐỊNH là iOS chặn kiểm tra, không phải lỗi.", icon: "gamecontroller"),
            Step(index: "03", title: "Nạp tệp cần dùng", detail: "Vào Tệp của tôi, chọn tệp bằng ứng dụng Files. Gói .3105 sẽ hiện trong mục PATCH 3105.", icon: "folder.badge.plus"),
            Step(index: "04", title: "Chỉnh cấu hình", detail: "Đặt bán kính, độ mượt, dự đoán, ESP, radar theo ý bạn. Cấu hình được lưu lại.", icon: "slider.horizontal.3"),
            Step(index: "05", title: "Bật công tắc", detail: "Chỉ bật được khi máy thật sự đủ quyền và payload đang phản hồi. Thiếu thì công tắc trả về OFF kèm lý do.", icon: "power")
        ]
    }

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(subtitle: "HƯỚNG DẪN · Bản 2.0", onMenu: onMenu)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    NeonCard(title: "CÁC BƯỚC", subtitle: "5 bước, không cần jailbreak để dùng phần quản lý",
                             icon: "list.number") {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(steps) { step in
                                HStack(alignment: .top, spacing: 10) {
                                    Text(step.index)
                                        .font(.system(size: 11, weight: .heavy, design: .monospaced))
                                        .foregroundColor(Neon.cyan)
                                        .frame(width: 24, height: 24)
                                        .background(Neon.cyan.opacity(0.10), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(step.title)
                                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                            .foregroundColor(Neon.text)
                                        Text(step.detail)
                                            .font(.system(size: 10.5, weight: .regular, design: .rounded))
                                            .foregroundColor(Neon.textDim)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }
                    }

                    NeonCard(title: "CÁI GÌ CHẠY THẬT", subtitle: "Trên máy iOS bị khoá", icon: "checkmark.circle", accent: Neon.ok) {
                        VStack(alignment: .leading, spacing: 7) {
                            InlineNote(text: "Giao diện, chọn tệp bằng Files, quản lý tệp, giải mã và áp dụng gói patch khi mở được container.", icon: "checkmark", tint: Neon.ok)
                            InlineNote(text: "Nhận diện phiên bản iOS, dòng máy, chip, mức pin, nhiệt độ.", icon: "checkmark", tint: Neon.ok)
                            InlineNote(text: "Công tắc ON/OFF phản ánh đúng trạng thái thật, có lý do khi không bật được.", icon: "checkmark", tint: Neon.ok)
                        }
                    }

                    NeonCard(title: "CÁI GÌ CẦN QUYỀN HỆ THỐNG", subtitle: "Không thể giả vờ", icon: "lock.shield", accent: Neon.warn) {
                        VStack(alignment: .leading, spacing: 7) {
                            InlineNote(text: "Can thiệp trực tiếp vào game: tâm ngắm, bắn tự động, ESP, radar, sửa bộ nhớ, đọc tệp trong container game.", icon: "xmark", tint: Neon.warn)
                            InlineNote(text: "Những mục này chỉ hoạt động khi máy đã ở môi trường đủ quyền. App không làm giả kết quả.")
                        }
                    }

                    NeonCard(title: "CÀI LÊN MÁY", subtitle: nil, icon: "square.and.arrow.down") {
                        VStack(alignment: .leading, spacing: 7) {
                            InlineNote(text: "Ký bằng công cụ bạn đang dùng (AltStore, Sideloadly, TrollStore…). App không tự ký và không cần tài khoản nào.")
                            InlineNote(text: "Một số bản iOS chặn hẳn apps không rõ nguồn; khi đó bản ghi chú này vẫn dùng đúng phần quản lý tệp.")
                        }
                    }

                    NeonCard(title: "KERNEL / OFFSET THẬT", subtitle: "Lấy từ IPA bạn đã gửi", icon: "memorychip", accent: Neon.magenta) {
                        VStack(alignment: .leading, spacing: 7) {
                            InlineNote(text: "Mục KERNEL / OFFSET chứa danh mục offset that lấy ra từ libxpf.dylib trong IPA bạn gửi: 79 khoá, chia 55 symbol / 10 gadget / 7 constant / 7 struct, kèm 22 hàm resolver.", icon: "checkmark.seal", tint: Neon.ok)
                            InlineNote(text: "Trong IPA không có sẵn bảng số cố định: libxpf giải mã offset lúc chạy từ kernelcache của đúng build. Vì vậy app không bịa số - build nào chưa có số thì ghi rõ CHƯA CÓ OFFSET.")
                            InlineNote(text: "Muốn ra địa chỉ chạy được trên iOS 18.7.10: chọn kernelcache cua đúng máy ở mục đó. App tự bóc Mach-O (LC_SEGMENT_64 + __TEXT_EXEC), trừ slide KASLR rồi ghép với khoá trong bảng.")
                            InlineNote(text: "Kernelcache nén kiểu mới thì app báo không bóc được và gợi ý bản chưa nén, không giả vờ đã đọc.", icon: "exclamationmark.triangle", tint: Neon.warn)
                        }
                    }

                    NeonCard(title: "TRẠNG THÁI HIỆN TẠI", subtitle: "Đọc từ máy", icon: "dot.radiowaves.left.and.right") {
                        VStack(spacing: 8) {
                            KeyValueRow(key: "AIMLOCK", value: engine.armed ? "ĐANG BẬT" : "ĐANG TẮT",
                                        accent: engine.armed ? Neon.ok : Neon.textDim)
                            KeyValueRow(key: "Payload", value: engine.payloadStateText,
                                        accent: engine.bridgeAlive ? Neon.ok : Neon.bad)
                            KeyValueRow(key: "Thiết bị", value: DeviceProfile.shortLabel)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 28)
            }
        }
    }
}

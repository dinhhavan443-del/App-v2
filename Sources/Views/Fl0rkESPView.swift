//
//  Fl0rkESPView.swift
//  PEDINHIOS AIMLOCK · FL0RK CORE
//
//  Màn ESP: chỉnh tham số thật của tầng engine và xem trước cách nó chọn mục tiêu.
//  Bảng "ai sẽ bị khoá" chạy bằng đúng hàm FLPickTarget mà engine dùng,
//  nên con số trên màn hình là kết quả tính thật, không phải hình trang trí.
//

import SwiftUI

struct Fl0rkESPView: View {

    @EnvironmentObject private var core: Fl0rkCore
    @EnvironmentObject private var engine: AimEngine
    var onMenu: () -> Void

    /// Vị trí mẫu trên màn hình 375×812 để minh hoạ cách chọn.
    private let samples: [(String, Double, Double, Double, Double, Bool)] = [
        ("A", 240, 300, 34, 100, false),
        ("B", 96, 520, 12, 60, false),
        ("C", 190, 250, 58, 100, false),
        ("D", 300, 640, 80, 25, false),
        ("E", 150, 700, 6, 0, true)
    ]

    private var center: (Double, Double) { (187.5, 406.0) }

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(subtitle: "FL0RK ESP · chọn mục tiêu", onMenu: onMenu)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    previewCard
                    targetCard
                    tuneCard
                    drawCard
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 28)
            }
        }
    }

    // MARK: Xem trước

    private var previewCard: some View {
        NeonCard(title: "Xem trước", subtitle: "khung 375×812 · điểm mẫu", icon: "eye") {
            VStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.black.opacity(0.45))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Neon.cyan.opacity(0.18), lineWidth: 1)
                        )

                    GeometryReader { geo in
                        let sx = geo.size.width / 375.0
                        let sy = geo.size.height / 812.0

                        Circle()
                            .strokeBorder(Neon.purple.opacity(0.45),
                                          style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .frame(width: engine.fov * 2 * sx, height: engine.fov * 2 * sx)
                            .position(x: center.0 * sx, y: center.1 * sy)

                        ForEach(Array(samples.enumerated()), id: \.offset) { item in
                            let (label, x, y, _, health, knocked) = item.element
                            let picked = item.offset == pickedIndex

                            VStack(spacing: 2) {
                                Text(label)
                                    .font(.system(size: 8, weight: .heavy, design: .rounded))
                                    .foregroundColor(.white)
                                    .padding(4)
                                    .background(
                                        Circle().fill(picked ? Neon.magenta : (knocked ? Neon.textDim : Neon.cyan))
                                    )
                                if health < 100 {
                                    Text("\(Int(health))")
                                        .font(.system(size: 7, weight: .bold, design: .monospaced))
                                        .foregroundColor(Neon.ok)
                                }
                            }
                            .position(x: x * sx, y: y * sy)
                        }

                        // Tâm ngắm
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .light))
                            .foregroundColor(Neon.cyan)
                            .position(x: center.0 * sx, y: center.1 * sy)
                    }
                }
                .frame(height: 240)

                HStack(spacing: 10) {
                    StatusPill(text: "KHOÁ \(pickedLabel)", level: pickedIndex >= 0 ? .ok : .idle,
                               pulsing: pickedIndex >= 0)
                    Spacer()
                    Text("FOV \(Int(engine.fov)) px")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(Neon.textDim)
                }
            }
        }
    }

    // MARK: Chọn mục tiêu

    private var targetCard: some View {
        NeonCard(title: "Quy tắc chọn", subtitle: "đúng hàm engine dùng", icon: "scope") {
            VStack(spacing: 12) {
                Picker("Điểm ngắm", selection: $engine.targetMode) {
                    Text("Đầu").tag(0)
                    Text("Ngực").tag(1)
                    Text("Gần tâm").tag(2)
                }
                .pickerStyle(.segmented)

                Picker("Ưu tiên", selection: $engine.priority) {
                    Text("Gần nhất").tag(0)
                    Text("Máu thấp").tag(1)
                }
                .pickerStyle(.segmented)

                TuneRow(title: "Bán kính FOV", unit: " px", value: $engine.fov,
                        range: 20...400, step: 5)

                TuneRow(title: "Khoảng cách tối đa", unit: " m", value: $engine.maxDistance,
                        range: 10...300, step: 5)

                ToggleRow(title: "Bỏ qua người đã gục",
                          detail: "không khoá người đang nằm",
                          icon: "figure.fall",
                          isOn: $engine.ignoreKnocked,
                          accent: Neon.purple)

                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(samples.enumerated()), id: \.offset) { item in
                        let (label, x, y, dist, health, knocked) = item.element
                        let dx = x - center.0
                        let dy = y - center.1
                        let radial = (dx * dx + dy * dy).squareRoot()

                        HStack(spacing: 6) {
                            Text(label)
                                .font(.system(size: 10, weight: .heavy, design: .monospaced))
                                .foregroundColor(Neon.cyan)
                                .frame(width: 14)
                            Text(String(format: "lệch %.0f px · xa %.0f m · máu %.0f%@",
                                        radial, dist, health, knocked ? " · gục" : ""))
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundColor(item.offset == pickedIndex ? Neon.magenta : Neon.textDim)
                            Spacer(minLength: 0)
                            if item.offset == pickedIndex {
                                Text("KHOÁ")
                                    .font(.system(size: 8, weight: .heavy, design: .rounded))
                                    .foregroundColor(Neon.magenta)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: Làm mượt

    private var tuneCard: some View {
        NeonCard(title: "Làm mượt", subtitle: "tốc độ bám và dự đoán", icon: "dial.medium") {
            VStack(spacing: 12) {
                TuneRow(title: "Độ mượt", unit: "%", value: Binding(
                    get: { engine.smooth * 100 },
                    set: { engine.smooth = $0 / 100 }
                ), range: 0...100, step: 1, accent: Neon.purple)

                TuneRow(title: "Dự đoán", unit: "%", value: Binding(
                    get: { engine.prediction * 100 },
                    set: { engine.prediction = $0 / 100 }
                ), range: 0...100, step: 1, accent: Neon.magenta)

                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(Neon.textDim)
                    Text("Ba tham số này được ghi xuống tệp cấu hình cho payload đọc, giống phần AIM CORE.")
                        .font(.system(size: 10, design: .rounded))
                        .foregroundColor(Neon.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: Bật/tắt vẽ

    private var drawCard: some View {
        NeonCard(title: "Vẽ trên màn hình", subtitle: "cái gì hiện trong game", icon: "rectangle.dashed") {
            VStack(spacing: 4) {
                ToggleRow(title: "ESP tổng", detail: "bật toàn bộ lớp vẽ",
                          icon: "eye.fill", isOn: $engine.espOn)
                ToggleRow(title: "Khung người", detail: "hộp bao quanh",
                          icon: "rectangle", isOn: $engine.espBox)
                ToggleRow(title: "Đường chỉ", detail: "nối từ tâm tới mục tiêu",
                          icon: "line.diagonal", isOn: $engine.espLine)
                ToggleRow(title: "Tên", detail: "hiện tên người chơi",
                          icon: "textformat", isOn: $engine.espName)
                ToggleRow(title: "Máu", detail: "thanh máu",
                          icon: "heart.fill", isOn: $engine.espHealth, accent: Neon.magenta)
                ToggleRow(title: "Khoảng cách", detail: "số mét",
                          icon: "ruler", isOn: $engine.espDistance)
                ToggleRow(title: "Radar", detail: "ô nhỏ góc màn hình",
                          icon: "dot.radiowaves.left.and.right", isOn: $engine.radar,
                          accent: Neon.purple)
            }
        }
    }

    // MARK: Tính mục tiêu bằng engine

    private var pickedIndex: Int {
        var rows: [[String: Any]] = []
        for (_, x, y, dist, health, knocked) in samples {
            rows.append([
                "x": x,
                "y": y,
                "distance": dist,
                "health": health,
                "knocked": knocked
            ])
        }
        let hit = FLPickTarget(rows,
                               centerX: center.0,
                               centerY: center.1,
                               fov: engine.fov,
                               mode: engine.targetMode,
                               priority: engine.priority,
                               maxDistance: engine.maxDistance,
                               ignoreKnocked: engine.ignoreKnocked)
        return Int(hit)
    }

    private var pickedLabel: String {
        let index = pickedIndex
        guard index >= 0, index < samples.count else { return "—" }
        return samples[index].0
    }
}

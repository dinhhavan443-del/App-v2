import SwiftUI

/// Bảng màu + hiệu ứng Gaming Cyber Neon cho Aimlock Pedinhios.
enum Neon {
    static let black      = Color(red: 0.016, green: 0.020, blue: 0.031)
    static let blackSoft  = Color(red: 0.043, green: 0.051, blue: 0.078)

    static let cyan       = Color(red: 0.000, green: 0.898, blue: 1.000)
    static let cyanDim    = Color(red: 0.000, green: 0.592, blue: 0.706)
    static let purple     = Color(red: 0.655, green: 0.298, blue: 1.000)
    static let magenta    = Color(red: 1.000, green: 0.235, blue: 0.729)

    static let ok         = Color(red: 0.196, green: 0.980, blue: 0.639)
    static let warn       = Color(red: 1.000, green: 0.760, blue: 0.235)
    static let bad        = Color(red: 1.000, green: 0.318, blue: 0.361)

    static let text       = Color.white.opacity(0.94)
    static let textDim    = Color.white.opacity(0.52)
    static let cardFill   = Color.white.opacity(0.045)
    static let cardStroke = Color.white.opacity(0.10)

    static let brand = LinearGradient(
        colors: [cyan, purple],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let brandSoft = LinearGradient(
        colors: [cyan.opacity(0.85), purple.opacity(0.85)],
        startPoint: .leading,
        endPoint: .trailing
    )

    static let glowWash = RadialGradient(
        colors: [purple.opacity(0.28), cyan.opacity(0.10), Color.clear],
        center: .topTrailing,
        startRadius: 8,
        endRadius: 420
    )
}

extension View {
    /// Quầng sáng neon hai lớp (lõi + tán xạ).
    func neonGlow(_ color: Color, radius: CGFloat = 12, opacity: Double = 0.55) -> some View {
        self
            .shadow(color: color.opacity(opacity), radius: radius, x: 0, y: 0)
            .shadow(color: color.opacity(opacity * 0.45), radius: radius * 2.2, x: 0, y: 0)
    }

    /// Viền gradient mảnh cho card.
    func neonBorder(_ gradient: LinearGradient = Neon.brand, width: CGFloat = 1, opacity: Double = 0.55) -> some View {
        overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(gradient.opacity(opacity), lineWidth: width)
        )
    }
}

/// Nền tối + lưới mờ + quầng sáng, không che nội dung (đặt dưới cùng).
struct NeonBackground: View {
    var body: some View {
        ZStack {
            Neon.black.ignoresSafeArea()
            Neon.glowWash.ignoresSafeArea()
            RadialGradient(
                colors: [Neon.cyan.opacity(0.16), .clear],
                center: .bottomLeading,
                startRadius: 4,
                endRadius: 380
            )
            .ignoresSafeArea()
            GridLines()
                .opacity(0.16)
                .ignoresSafeArea()
        }
    }
}

private struct GridLines: View {
    var body: some View {
        GeometryReader { geo in
            let step: CGFloat = 34
            Path { p in
                var x: CGFloat = 0
                while x <= geo.size.width {
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x, y: geo.size.height))
                    x += step
                }
                var y: CGFloat = 0
                while y <= geo.size.height {
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: geo.size.width, y: y))
                    y += step
                }
            }
            .stroke(Neon.cyan.opacity(0.16), lineWidth: 0.5)
        }
        .allowsHitTesting(false)
    }
}

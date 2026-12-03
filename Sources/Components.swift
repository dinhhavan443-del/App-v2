import SwiftUI

// MARK: - Card

struct NeonCard<Content: View>: View {
    var title: String
    var subtitle: String?
    var icon: String
    var accent: Color = Neon.cyan
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(accent)
                    .frame(width: 26, height: 26)
                    .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .neonGlow(accent, radius: 8, opacity: 0.4)

                VStack(alignment: .leading, spacing: 1) {
                    Text(title.uppercased())
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .tracking(1.6)
                        .foregroundColor(Neon.text)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundColor(Neon.textDim)
                    }
                }
                Spacer(minLength: 0)
            }

            content
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Neon.cardFill)
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Neon.blackSoft.opacity(0.55))
                )
        )
        .neonBorder()
    }
}

// MARK: - Toggle

struct GlowToggle: View {
    @Binding var isOn: Bool
    var accent: Color = Neon.cyan
    var disabled: Bool = false

    var body: some View {
        Button {
            guard !disabled else { return }
            withAnimation(.spring(response: 0.32, dampingFraction: 0.72)) {
                isOn.toggle()
            }
        } label: {
            ZStack {
                Capsule()
                    .fill(isOn ? accent.opacity(0.22) : Color.white.opacity(0.06))
                    .overlay(
                        Capsule().strokeBorder(
                            isOn ? accent.opacity(0.75) : Color.white.opacity(0.12),
                            lineWidth: 1
                        )
                    )
                    .frame(width: 52, height: 30)
                    .neonGlow(accent, radius: isOn ? 12 : 0, opacity: isOn ? 0.55 : 0)

                Circle()
                    .fill(isOn ? accent : Color.white.opacity(0.35))
                    .frame(width: 22, height: 22)
                    .neonGlow(accent, radius: isOn ? 8 : 0, opacity: isOn ? 0.8 : 0)
                    .offset(x: isOn ? 11 : -11)
            }
            .opacity(disabled ? 0.4 : 1)
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.32, dampingFraction: 0.72), value: isOn)
    }
}

struct ToggleRow: View {
    var title: String
    var detail: String
    var icon: String
    @Binding var isOn: Bool
    var accent: Color = Neon.cyan
    var disabled: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(isOn ? accent : Neon.textDim)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundColor(Neon.text)
                Text(detail)
                    .font(.system(size: 10.5, weight: .regular, design: .rounded))
                    .foregroundColor(Neon.textDim)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            GlowToggle(isOn: $isOn, accent: accent, disabled: disabled)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Slider row

struct TuneRow: View {
    var title: String
    var unit: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double
    var accent: Color = Neon.cyan

    var body: some View {
        VStack(spacing: 7) {
            HStack {
                Text(title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(Neon.text)
                Spacer()
                Text("\(Int(value))\(unit)")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundColor(accent)
            }
            Slider(value: $value, in: range, step: step)
                .tint(accent)
                .frame(height: 20)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Status

enum Level { case ok, warn, bad, idle }

struct StatusPill: View {
    var text: String
    var level: Level
    var pulsing: Bool = false
    @State private var on = false

    private var color: Color {
        switch level {
        case .ok: return Neon.ok
        case .warn: return Neon.warn
        case .bad: return Neon.bad
        case .idle: return Neon.textDim
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
                .neonGlow(color, radius: 6, opacity: 0.9)
                .scaleEffect(pulsing && on ? 1.5 : 1.0)
                .opacity(pulsing && on ? 0.55 : 1.0)
            Text(text)
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .tracking(0.6)
                .foregroundColor(color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(color.opacity(0.10), in: Capsule())
        .overlay(Capsule().strokeBorder(color.opacity(0.35), lineWidth: 1))
        .onAppear {
            guard pulsing else { return }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                on = true
            }
        }
    }
}

// MARK: - Primary toggle (AIMLOCK)

struct MasterSwitch: View {
    @Binding var isOn: Bool
    /// Tắt hiệu ứng thở khi máy đang tiết kiệm pin.
    var animated: Bool = true
    @State private var breathe = false

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                isOn.toggle()
            }
        } label: {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: isOn
                                ? [Neon.cyan.opacity(0.42), Neon.purple.opacity(0.20), .clear]
                                : [Color.white.opacity(0.08), .clear],
                            center: .center, startRadius: 2, endRadius: 120
                        )
                    )
                    .frame(width: 210, height: 210)
                    .scaleEffect(breathe && isOn ? 1.06 : 1.0)

                Circle()
                    .strokeBorder(Neon.brand.opacity(isOn ? 0.9 : 0.25), lineWidth: 2)
                    .frame(width: 148, height: 148)
                    .neonGlow(isOn ? Neon.cyan : .clear, radius: 18, opacity: 0.6)

                Circle()
                    .fill(Neon.blackSoft)
                    .frame(width: 132, height: 132)
                    .overlay(
                        Circle().strokeBorder(
                            (isOn ? Neon.cyan : Color.white).opacity(0.35),
                            lineWidth: 1
                        )
                    )

                VStack(spacing: 4) {
                    Image(systemName: isOn ? "scope" : "power")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundColor(isOn ? Neon.cyan : Neon.textDim)
                        .neonGlow(Neon.cyan, radius: isOn ? 14 : 0, opacity: isOn ? 0.85 : 0)
                    Text(isOn ? "ARMED" : "OFFLINE")
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .tracking(2.2)
                        .foregroundColor(isOn ? Neon.cyan : Neon.textDim)
                }
            }
        }
        .buttonStyle(.plain)
        .onAppear {
            guard animated else { return }
            withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                breathe = true
            }
        }
    }
}

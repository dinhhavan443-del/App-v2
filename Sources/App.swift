import SwiftUI
import Combine

@main
struct AimlockPedinhiosApp: App {

    @StateObject private var engine = AimEngine()
    @StateObject private var power = PowerGuard.shared
    @StateObject private var vault = FileVault.shared

    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(engine)
                .environmentObject(power)
                .environmentObject(vault)
                .preferredColorScheme(.dark)
                .tint(Neon.cyan)
                .onAppear {
                    power.start()
                    engine.setActive(true)
                }
                .onOpenURL { url in
                    // Mở tệp .3105 / .ipa / tệp dữ liệu từ Files → nhận vào kho rồi nạp lại gói.
                    _ = vault.importFiles(from: [url])

                    // Gói .ipa thì đưa thẳng vào IPA LAB — đây là đường A, chạy được trên iOS không JB.
                    if url.pathExtension.lowercased() == "ipa" {
                        IPALab.shared.open(url)
                        NotificationCenter.default.post(name: .pedinhiosOpenIPALab, object: nil)
                    } else {
                        engine.reloadPackages()
                    }
                }
        }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .active:
                engine.setActive(true)
            case .background, .inactive:
                // Tắt vòng quét khi app rời màn hình: đỡ hao pin, không chạy nền.
                engine.setActive(false)
            @unknown default:
                engine.setActive(false)
            }
        }
    }
}

// MARK: - Thông báo nội bộ

extension Notification.Name {
    /// Mở gói .ipa từ Files → nhảy sang IPA LAB.
    static let pedinhiosOpenIPALab = Notification.Name("pedinhios.open.ipalab")
}

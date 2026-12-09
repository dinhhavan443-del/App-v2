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
                    engine.reloadPackages()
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

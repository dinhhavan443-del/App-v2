//
//  AimEngine.swift
//  PEDINHIOS AIMLOCK
//
//  Bộ điều phối trung tâm: đo quyền thật, giữ trạng thái ON/OFF trung thực,
//  đẩy cấu hình sang payload trong game, và tiết kiệm pin.
//
//  Nguyên tắc bất di bất dịch của bản 2.0:
//  - Bật không được thì nói rõ vì sao, công tắc vẫn ở OFF.
//  - Không có "đã kết nối thành công" nếu chưa thật sự thấy payload.
//  - Timer tự dừng khi app xuống nền, nhịp tự giãn khi máy bật Tiết kiệm pin.
//

import Foundation
import Combine
import UIKit

@MainActor
final class AimEngine: ObservableObject {

    // MARK: - Môi trường đã đo

    @Published private(set) var caps: CapabilitySnapshot = .empty
    @Published private(set) var probing: Bool = false

    // MARK: - Container & payload

    @Published private(set) var containerPath: String?
    @Published private(set) var heartbeat: BridgeHeartbeat?
    @Published private(set) var heartbeatAge: TimeInterval?
    @Published private(set) var lastPush: Date?

    /// Thư mục đích cho patch 3105 do người dùng tự chọn trong màn Quản lý tệp
    /// (thường là thư mục đã cấp quyền qua Files). nil = dùng container của game.
    @Published var patchTargetPath: String?

    /// Đích patch thật đang dùng: ưu tiên thư mục người dùng chọn, rồi tới container game.
    var patchContainer: String? { patchTargetPath ?? containerPath }

    var patchContainerIsUserChosen: Bool { patchTargetPath != nil }

    // MARK: - Trạng thái chạy

    @Published private(set) var armed: Bool = false
    @Published private(set) var lastMessage: String = "Chưa đo quyền hệ thống."
    @Published private(set) var isActive: Bool = true

    // MARK: - Cấu hình aim

    @Published var targetID: String { didSet { if oldValue != targetID { targetDidChange() } } }
    @Published var aimOn: Bool = false { didSet { pushSoon() } }
    @Published var triggerOn: Bool = false { didSet { pushSoon() } }
    @Published var fov: Double = 140 { didSet { pushSoon() } }
    @Published var smooth: Double = 0.35 { didSet { pushSoon() } }
    @Published var prediction: Double = 0.20 { didSet { pushSoon() } }
    @Published var targetMode: Int = 0 { didSet { pushSoon() } }
    @Published var priority: Int = 0 { didSet { pushSoon() } }
    @Published var maxDistance: Double = 120 { didSet { pushSoon() } }
    @Published var ignoreKnocked: Bool = true { didSet { pushSoon() } }

    // MARK: - Cấu hình hiển thị

    @Published var espOn: Bool = false { didSet { pushSoon() } }
    @Published var espBox: Bool = true { didSet { pushSoon() } }
    @Published var espLine: Bool = false { didSet { pushSoon() } }
    @Published var espName: Bool = false { didSet { pushSoon() } }
    @Published var espHealth: Bool = true { didSet { pushSoon() } }
    @Published var espDistance: Bool = true { didSet { pushSoon() } }
    @Published var radar: Bool = false { didSet { pushSoon() } }

    // MARK: - Module vũ khí

    @Published var noRecoil: Bool = false { didSet { pushSoon() } }
    @Published var noSpread: Bool = false { didSet { pushSoon() } }
    @Published var rapidFire: Bool = false { didSet { pushSoon() } }
    @Published var fastReload: Bool = false { didSet { pushSoon() } }

    // MARK: - Patch

    @Published private(set) var packages: [PatchPackage] = []

    // MARK: - Nội bộ

    private var ticker: Timer?
    private var currentInterval: TimeInterval = 0
    private var pushWorkItem: DispatchWorkItem?
    private let defaults = UserDefaults.standard

    // MARK: - Khởi tạo

    init() {
        targetID = ContainerAccess.targets[0].id
        loadSettings()
        scheduleTicker()
        refreshEnvironment()
    }

    // MARK: - Tên gọi trên giao diện

    var targetName: String { ContainerAccess.target(targetID).name }
    var targetShort: String { ContainerAccess.target(targetID).short }

    var bridgeAlive: Bool {
        guard let age = heartbeatAge else { return false }
        return age < 15
    }

    var containerStateText: String { containerPath == nil ? "CHƯA MỞ" : "ĐÃ MỞ" }
    var payloadStateText: String {
        if bridgeAlive { return "ĐANG CHẠY" }
        return containerPath == nil ? "KHÔNG KẾT NỐI" : "CHƯA THẤY"
    }

    var heartbeatText: String {
        guard let age = heartbeatAge else { return "—" }
        return String(format: "%.0fs trước", age)
    }

    var pushText: String {
        guard let lastPush else { return "chưa đẩy lần nào" }
        let age = Date().timeIntervalSince(lastPush)
        return String(format: "%.0fs trước", age)
    }

    /// Những gì đang ngăn việc bật AIMLOCK. Rỗng = đủ điều kiện thật.
    var armBlockers: [String] {
        var out: [String] = []
        if containerPath == nil {
            out.append("Chưa mở được container \(targetName) — iOS không cấp quyền")
        } else if !bridgeAlive {
            out.append("Payload trong \(targetName) chưa gửi heartbeat")
        }

        // Bảng offset thật: không có bảng khớp build thì không có gì để payload dùng.
        let offsets = OffsetCore.shared
        if let table = offsets.activeTable {
            let cov = offsets.coverage(of: table)
            if !cov.isComplete {
                out.append("Bảng offset build \(table.build) còn thiếu \(cov.total - cov.filled) mục")
            }
        } else {
            out.append("Chưa có bảng offset khớp build \(offsets.build.build) — mở Kernel/Offset để nạp")
        }

        // Quyền ghi vào tiến trình game là điều kiện thật, không phải lời tuyên bố.
        if !offsets.privileges.kernelRW {
            let support = KernelSupportMatrix.report(machine: offsets.build.machine,
                                                     ios: offsets.build.ios,
                                                     build: offsets.build.build)
            out.append("CAN THIỆP LÚC GAME CHẠY cần môi trường — máy này tầng \(support.grade.glyph). "
                       + "Không phải app hỏng: 4 đường ngoại tuyến vẫn dùng được, mở IPA LAB để patch gói.")
        }
        return out
    }

    var canArm: Bool { armBlockers.isEmpty }

    // MARK: - Đo môi trường

    func refreshEnvironment() {
        probing = true
        caps = CapabilityProbe.shared.snapshot()
        probing = false
        refreshContainer()
        reloadPackages()
    }

    func refreshContainer() {
        let path = ContainerAccess.containerPath(for: targetID)
        containerPath = path

        guard let path else {
            heartbeat = nil
            heartbeatAge = nil
            if armed {
                armed = false
                lastMessage = "Đã tự tắt AIMLOCK: mất quyền truy cập container \(targetName)."
            } else {
                lastMessage = "Chưa truy cập được container \(targetName). Xem mục Hệ thống để biết lý do thật."
            }
            scheduleTicker()
            return
        }

        _ = path
        pollHeartbeat()
        lastMessage = "Đã mở container \(targetName)."
        if armed && !bridgeAlive {
            armed = false
            lastMessage = "Đã tự tắt AIMLOCK: không còn heartbeat từ payload."
        }
        scheduleTicker()
    }

    private func targetDidChange() {
        armed = false
        containerPath = nil
        heartbeat = nil
        heartbeatAge = nil
        refreshContainer()
    }

    // MARK: - Bật / tắt (trung thực)

    func setArmed(_ on: Bool) {
        guard on else {
            armed = false
            lastMessage = "Đã tắt AIMLOCK."
            pushNow()
            scheduleTicker()
            return
        }

        let blockers = armBlockers
        guard blockers.isEmpty else {
            armed = false
            lastMessage = "Không bật được: " + blockers.joined(separator: " · ")
            return
        }

        armed = true
        lastMessage = "Đã bật AIMLOCK — cấu hình đang được đẩy sang \(targetName)."
        pushNow()
        scheduleTicker()
    }

    func toggleArmed() { setArmed(!armed) }

    // MARK: - Đẩy cấu hình

    private func currentConfig() -> AimConfig {
        var c = AimConfig()
        c.armed = armed
        c.aimOn = aimOn
        c.triggerOn = triggerOn
        c.fovRadius = fov
        c.smooth = smooth
        c.prediction = prediction
        c.targetMode = targetMode
        c.priority = priority
        c.maxDistance = maxDistance
        c.ignoreKnocked = ignoreKnocked
        c.espOn = espOn
        c.espBox = espBox
        c.espLine = espLine
        c.espName = espName
        c.espHealth = espHealth
        c.espDistance = espDistance
        c.radar = radar
        c.noRecoil = noRecoil
        c.noSpread = noSpread
        c.rapidFire = rapidFire
        c.fastReload = fastReload
        return c
    }

    func pushNow() {
        guard let container = containerPath else {
            // Không có container thì không ghi bừa vào chỗ khác.
            saveSettings()
            return
        }
        do {
            try BridgeIO.write(currentConfig(), container: container)
            lastPush = Date()
        } catch {
            lastMessage = "Không ghi được cấu hình: \(error.localizedDescription)"
        }

        // Ghi kèm offsets.json (chỉ khi có bảng khớp). Không khớp thì bỏ qua và
        // để nguyên trạng thái thật của máy, không tạo tệp rỗng đánh lừa payload.
        let (wrote, note) = OffsetCore.shared.writeToContainer(container: container)
        if wrote {
            lastMessage = note
        }
        saveSettings()
    }

    private func pushSoon() {
        pushWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.pushNow() }
        }
        pushWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: item)
    }

    // MARK: - Heartbeat

    func pollHeartbeat() {
        guard let container = containerPath else { return }
        heartbeat = BridgeIO.readHeartbeat(container: container)
        heartbeatAge = BridgeIO.heartbeatAge(container: container)
    }

    // MARK: - Vòng quét tiết kiệm pin

    func setActive(_ active: Bool) {
        isActive = active
        scheduleTicker()
        if active {
            pollHeartbeat()
            PowerGuard.shared.start()
        }
    }

    private var desiredInterval: TimeInterval {
        var base: TimeInterval = 6
        if armed { base = bridgeAlive ? 2.0 : 3.0 }
        if PowerGuard.shared.reduceMotionForPower { base *= 1.6 }
        return base
    }

    private func scheduleTicker() {
        ticker?.invalidate()
        ticker = nil
        currentInterval = 0

        guard isActive else { return }

        let interval = desiredInterval
        currentInterval = interval

        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        timer.tolerance = interval * 0.35
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func tick() {
        guard isActive else { return }
        if containerPath != nil { pollHeartbeat() }
        if abs(desiredInterval - currentInterval) > 0.4 { scheduleTicker() }
    }

    // MARK: - Patch

    func reloadPackages() {
        var list = Patch3105Codec.bundled()
        let known = Set(list.map { $0.id })
        for file in FileVault.shared.patchFiles {
            if let pkg = try? Patch3105Codec.decode(fileURL: file.url), !known.contains(pkg.id) {
                list.append(pkg)
            }
        }
        packages = list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func isPatchApplied(_ pkg: PatchPackage) -> Bool {
        guard let container = patchContainer else { return false }
        return PatchApplier.isApplied(pkg, container: container)
    }

    func applyPatch(_ pkg: PatchPackage) {
        guard let container = patchContainer else {
            lastMessage = "Không áp dụng được: chưa có đích patch. Mở Quản lý tệp để chọn thư mục game, hoặc cài bản TrollStore để mở container."
            return
        }
        // Người dùng chọn thư mục bằng tay → cho phép ghi vào đó, miễn là thật sự ghi được.
        PatchApplier.extraRoots = patchTargetPath.map { [URL(fileURLWithPath: $0, isDirectory: true)] } ?? []
        do {
            let count = try PatchApplier.apply(pkg, bundleID: targetID, container: container,
                                               userGranted: patchContainerIsUserChosen)
            lastMessage = "Đã áp dụng \(pkg.name): \(count) tệp."
        } catch {
            lastMessage = "Không áp dụng được \(pkg.name): \(error.localizedDescription)"
        }
    }

    func restorePatches() {
        guard let container = patchContainer else {
            lastMessage = "Không khôi phục được: chưa có đích patch."
            return
        }
        PatchApplier.extraRoots = patchTargetPath.map { [URL(fileURLWithPath: $0, isDirectory: true)] } ?? []
        let count = PatchApplier.restoreAll(container: container)
        lastMessage = count == 0 ? "Không có tệp nào cần khôi phục." : "Đã khôi phục \(count) tệp gốc."
    }

    // MARK: - Đặt lại

    func resetAll() {
        armed = false
        aimOn = false
        triggerOn = false
        espOn = false
        radar = false
        noRecoil = false
        noSpread = false
        rapidFire = false
        fastReload = false
        fov = 140
        smooth = 0.35
        prediction = 0.20
        targetMode = 0
        priority = 0
        maxDistance = 120
        ignoreKnocked = true
        espBox = true
        espLine = false
        espName = false
        espHealth = true
        espDistance = true
        lastMessage = "Đã đưa toàn bộ cấu hình về mặc định."
        pushNow()
    }

    // MARK: - Lưu cấu hình

    private enum Key {
        static let target = "pedinhios.target"
        static let fov = "pedinhios.fov"
        static let smooth = "pedinhios.smooth"
        static let prediction = "pedinhios.prediction"
        static let targetMode = "pedinhios.targetMode"
        static let priority = "pedinhios.priority"
        static let maxDistance = "pedinhios.maxDistance"
        static let ignoreKnocked = "pedinhios.ignoreKnocked"
        static let aimOn = "pedinhios.aimOn"
        static let triggerOn = "pedinhios.triggerOn"
        static let espOn = "pedinhios.espOn"
        static let espBox = "pedinhios.espBox"
        static let espLine = "pedinhios.espLine"
        static let espName = "pedinhios.espName"
        static let espHealth = "pedinhios.espHealth"
        static let espDistance = "pedinhios.espDistance"
        static let radar = "pedinhios.radar"
        static let noRecoil = "pedinhios.noRecoil"
        static let noSpread = "pedinhios.noSpread"
        static let rapidFire = "pedinhios.rapidFire"
        static let fastReload = "pedinhios.fastReload"
    }

    private func saveSettings() {
        defaults.set(targetID, forKey: Key.target)
        defaults.set(fov, forKey: Key.fov)
        defaults.set(smooth, forKey: Key.smooth)
        defaults.set(prediction, forKey: Key.prediction)
        defaults.set(targetMode, forKey: Key.targetMode)
        defaults.set(priority, forKey: Key.priority)
        defaults.set(maxDistance, forKey: Key.maxDistance)
        defaults.set(ignoreKnocked, forKey: Key.ignoreKnocked)
        defaults.set(aimOn, forKey: Key.aimOn)
        defaults.set(triggerOn, forKey: Key.triggerOn)
        defaults.set(espOn, forKey: Key.espOn)
        defaults.set(espBox, forKey: Key.espBox)
        defaults.set(espLine, forKey: Key.espLine)
        defaults.set(espName, forKey: Key.espName)
        defaults.set(espHealth, forKey: Key.espHealth)
        defaults.set(espDistance, forKey: Key.espDistance)
        defaults.set(radar, forKey: Key.radar)
        defaults.set(noRecoil, forKey: Key.noRecoil)
        defaults.set(noSpread, forKey: Key.noSpread)
        defaults.set(rapidFire, forKey: Key.rapidFire)
        defaults.set(fastReload, forKey: Key.fastReload)
    }

    private func loadSettings() {
        if let saved = defaults.string(forKey: Key.target),
           ContainerAccess.targets.contains(where: { $0.id == saved }) {
            targetID = saved
        }
        if defaults.object(forKey: Key.fov) != nil { fov = defaults.double(forKey: Key.fov) }
        if defaults.object(forKey: Key.smooth) != nil { smooth = defaults.double(forKey: Key.smooth) }
        if defaults.object(forKey: Key.prediction) != nil { prediction = defaults.double(forKey: Key.prediction) }
        if defaults.object(forKey: Key.targetMode) != nil { targetMode = defaults.integer(forKey: Key.targetMode) }
        if defaults.object(forKey: Key.priority) != nil { priority = defaults.integer(forKey: Key.priority) }
        if defaults.object(forKey: Key.maxDistance) != nil { maxDistance = defaults.double(forKey: Key.maxDistance) }
        if defaults.object(forKey: Key.ignoreKnocked) != nil { ignoreKnocked = defaults.bool(forKey: Key.ignoreKnocked) }
        if defaults.object(forKey: Key.aimOn) != nil { aimOn = defaults.bool(forKey: Key.aimOn) }
        if defaults.object(forKey: Key.triggerOn) != nil { triggerOn = defaults.bool(forKey: Key.triggerOn) }
        if defaults.object(forKey: Key.espOn) != nil { espOn = defaults.bool(forKey: Key.espOn) }
        if defaults.object(forKey: Key.espBox) != nil { espBox = defaults.bool(forKey: Key.espBox) }
        if defaults.object(forKey: Key.espLine) != nil { espLine = defaults.bool(forKey: Key.espLine) }
        if defaults.object(forKey: Key.espName) != nil { espName = defaults.bool(forKey: Key.espName) }
        if defaults.object(forKey: Key.espHealth) != nil { espHealth = defaults.bool(forKey: Key.espHealth) }
        if defaults.object(forKey: Key.espDistance) != nil { espDistance = defaults.bool(forKey: Key.espDistance) }
        if defaults.object(forKey: Key.radar) != nil { radar = defaults.bool(forKey: Key.radar) }
        if defaults.object(forKey: Key.noRecoil) != nil { noRecoil = defaults.bool(forKey: Key.noRecoil) }
        if defaults.object(forKey: Key.noSpread) != nil { noSpread = defaults.bool(forKey: Key.noSpread) }
        if defaults.object(forKey: Key.rapidFire) != nil { rapidFire = defaults.bool(forKey: Key.rapidFire) }
        if defaults.object(forKey: Key.fastReload) != nil { fastReload = defaults.bool(forKey: Key.fastReload) }

        // AIMLOCK luôn khởi động ở OFF: payload có thể không chạy, không được giả vờ.
        armed = false
    }
}

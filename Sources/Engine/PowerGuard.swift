//
//  PowerGuard.swift
//  PEDINHIOS AIMLOCK
//
//  Theo dõi pin / nhiệt độ / chế độ tiết kiệm pin để app tự giảm tải.
//  Không tự bật GPS, không giữ màn hình sáng, không chạy nền.
//

import Foundation
import UIKit
import Combine

@MainActor
final class PowerGuard: ObservableObject {

    static let shared = PowerGuard()

    @Published private(set) var lowPower: Bool = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published private(set) var thermal: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState
    @Published private(set) var batteryPercent: Int = -1
    @Published private(set) var charging: Bool = false

    private var observers: [NSObjectProtocol] = []
    private var started = false

    private init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        readBattery()
    }

    func start() {
        guard !started else { return }
        started = true

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .NSProcessInfoPowerStateDidChange,
                                            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
        })
        observers.append(center.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.thermal = ProcessInfo.processInfo.thermalState
            }
        })
        observers.append(center.addObserver(forName: UIDevice.batteryLevelDidChangeNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.readBattery() }
        })
        observers.append(center.addObserver(forName: UIDevice.batteryStateDidChangeNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.readBattery() }
        })
    }

    func stop() {
        let center = NotificationCenter.default
        observers.forEach { center.removeObserver($0) }
        observers.removeAll()
        started = false
    }

    private func readBattery() {
        let level = UIDevice.current.batteryLevel
        batteryPercent = level < 0 ? -1 : Int((level * 100).rounded())
        charging = UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full
    }

    /// App có nên tắt hiệu ứng động để đỡ tốn pin không.
    var reduceMotionForPower: Bool {
        lowPower || thermal == .serious || thermal == .critical
    }

    var batteryText: String {
        batteryPercent < 0 ? "—" : "\(batteryPercent)%"
    }

    var thermalText: String {
        switch thermal {
        case .nominal:  return "bình thường"
        case .fair:     return "hơi ấm"
        case .serious:  return "nóng"
        case .critical: return "rất nóng"
        @unknown default: return "—"
        }
    }

    var powerNote: String {
        var parts: [String] = []
        if lowPower { parts.append("máy đang bật Tiết kiệm pin — app giãn nhịp quét") }
        if thermal == .serious || thermal == .critical { parts.append("máy nóng — app giảm hiệu ứng") }
        if batteryPercent >= 0 && batteryPercent <= 20 && !charging { parts.append("pin yếu") }
        return parts.isEmpty ? "Đang chạy chế độ bình thường." : parts.joined(separator: " · ") + "."
    }
}

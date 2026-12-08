import CoreBluetooth
import Foundation
import IOBluetooth

/// Reports when Bluetooth audio devices (AirPods, Beats, headphones…) connect or disconnect.
final class BluetoothService: NSObject {
    struct DeviceEvent {
        let name: String
        let symbol: String
        let connected: Bool
        let battery: Int?
    }

    var onEvent: ((DeviceEvent) -> Void)?

    private var connectNotification: IOBluetoothUserNotification?
    private var startedAt = Date()

    private let warmupQueue = DispatchQueue(label: "app.islet.bluetooth", qos: .utility)

    /// IOBluetooth's first call blocks its thread until Bluetooth privacy access is resolved
    /// (possibly waiting on the user's answer to the permission prompt). Warm it up on a
    /// background queue, then register for notifications on the main thread.
    func start() {
        switch CBCentralManager.authorization {
        case .denied, .restricted:
            return
        default:
            break
        }
        warmupQueue.async { [weak self] in
            let probe = IOBluetoothDevice.register(
                forConnectNotifications: self, selector: #selector(BluetoothService.ignoreProbe(_:device:)))
            probe?.unregister()
            DispatchQueue.main.async {
                guard let self else { return }
                guard CBCentralManager.authorization == .allowedAlways else { return }
                self.startedAt = Date()
                self.connectNotification = IOBluetoothDevice.register(
                    forConnectNotifications: self, selector: #selector(self.deviceConnected(_:device:)))
            }
        }
    }

    @objc private func ignoreProbe(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {}

    @objc private func deviceConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        device.register(forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:)))
        // Devices that were already connected at launch are reported immediately; ignore them.
        guard Date().timeIntervalSince(startedAt) > 3, Self.isAudio(device) else { return }
        // Battery levels arrive a moment after the link comes up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.onEvent?(DeviceEvent(
                name: device.name ?? "Bluetooth cihazı",
                symbol: Self.symbol(for: device),
                connected: true,
                battery: Self.battery(of: device)))
        }
    }

    @objc private func deviceDisconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        notification.unregister()
        guard Self.isAudio(device) else { return }
        onEvent?(DeviceEvent(
            name: device.name ?? "Bluetooth cihazı",
            symbol: Self.symbol(for: device),
            connected: false,
            battery: nil))
    }

    private static func isAudio(_ device: IOBluetoothDevice) -> Bool {
        let name = (device.name ?? "").lowercased()
        return UInt32(device.deviceClassMajor) == 0x04 || name.contains("airpods") || name.contains("beats")
    }

    static func symbol(for device: IOBluetoothDevice) -> String {
        let name = (device.name ?? "").lowercased()
        if name.contains("airpods max") { return "airpodsmax" }
        if name.contains("airpods pro") { return "airpodspro" }
        if name.contains("airpods") { return "airpods" }
        if name.contains("beats") { return "beats.headphones" }
        if name.contains("speaker") || name.contains("hoparlör") || name.contains("homepod") { return "hifispeaker.fill" }
        return "headphones"
    }

    /// Battery percentage from private IOBluetoothDevice accessors, when present.
    static func battery(of device: IOBluetoothDevice) -> Int? {
        func read(_ key: String) -> Int? {
            guard device.responds(to: Selector(key)), let n = device.value(forKey: key) as? NSNumber else { return nil }
            let value = n.intValue
            return value > 0 && value <= 100 ? value : nil
        }
        if let single = read("batteryPercentSingle") { return single }
        if let combined = read("batteryPercentCombined") { return combined }
        let left = read("batteryPercentLeft"), right = read("batteryPercentRight")
        switch (left, right) {
        case let (l?, r?): return min(l, r)
        case let (l?, nil): return l
        case let (nil, r?): return r
        default: return nil
        }
    }
}

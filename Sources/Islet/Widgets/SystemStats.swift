import Darwin
import Foundation
import Observation

/// Processor, memory, disk and network figures for the widgets — sampled every 2 seconds, and only
/// while a widget that shows them is on screen.
@MainActor
@Observable
final class SystemStats {
    private(set) var cpu: Double = 0
    private(set) var cpuHistory: [Double] = []
    private(set) var memoryUsed: Double = 0
    private(set) var memoryTotal: Double = Double(ProcessInfo.processInfo.physicalMemory)
    private(set) var diskFree: Double = 0
    private(set) var diskTotal: Double = 0
    /// Bytes per second.
    private(set) var down: Double = 0
    private(set) var up: Double = 0
    private(set) var downHistory: [Double] = []
    private(set) var upHistory: [Double] = []
    private(set) var localIP: String?

    var memoryFraction: Double { memoryTotal > 0 ? memoryUsed / memoryTotal : 0 }
    var diskFraction: Double { diskTotal > 0 ? 1 - diskFree / diskTotal : 0 }

    @ObservationIgnored private var users = 0
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastTicks: [UInt64]?
    @ObservationIgnored private var lastBytes: (down: UInt64, up: UInt64, at: Date)?
    @ObservationIgnored private var tick = 0
    private static let historyLength = 30

    func retain() {
        users += 1
        guard users == 1 else { return }
        sample()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func release() {
        users = max(0, users - 1)
        guard users == 0 else { return }
        timer?.invalidate()
        timer = nil
        lastBytes = nil
    }

    private func sample() {
        sampleCPU()
        sampleMemory()
        sampleNetwork()
        if tick % 15 == 0 {
            sampleDisk()
            localIP = Self.localIPv4()
        }
        tick += 1
    }

    private func sampleCPU() {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let ticks = [UInt64(info.cpu_ticks.0), UInt64(info.cpu_ticks.1), UInt64(info.cpu_ticks.2), UInt64(info.cpu_ticks.3)]
        if let last = lastTicks {
            let d = zip(ticks, last).map { $0 &- $1 }
            let total = d.reduce(0, +)
            if total > 0 {
                cpu = Double(total - d[Int(CPU_STATE_IDLE)]) / Double(total)
                cpuHistory = Array((cpuHistory + [cpu]).suffix(Self.historyLength))
            }
        }
        lastTicks = ticks
    }

    private func sampleMemory() {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let page = Double(getpagesize())
        // Like Activity Monitor's "Memory Used": app memory + wired + compressed.
        let app = Double(stats.internal_page_count) - Double(stats.purgeable_count)
        memoryUsed = (app + Double(stats.wire_count) + Double(stats.compressor_page_count)) * page
    }

    private func sampleDisk() {
        let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        diskFree = Double(values?.volumeAvailableCapacityForImportantUsage ?? 0)
        diskTotal = Double(values?.volumeTotalCapacity ?? 0)
    }

    private func sampleNetwork() {
        let now = Date()
        let (inBytes, outBytes) = Self.interfaceBytes()
        if let last = lastBytes {
            let seconds = max(0.5, now.timeIntervalSince(last.at))
            down = Double(Self.delta(inBytes, last.down)) / seconds
            up = Double(Self.delta(outBytes, last.up)) / seconds
            downHistory = Array((downHistory + [down]).suffix(Self.historyLength))
            upHistory = Array((upHistory + [up]).suffix(Self.historyLength))
        }
        lastBytes = (inBytes, outBytes, now)
    }

    /// The interface counters are 32-bit and wrap around.
    private static func delta(_ new: UInt64, _ old: UInt64) -> UInt64 {
        new >= old ? new - old : new + (1 << 32) - old
    }

    private static func interfaceBytes() -> (UInt64, UInt64) {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return (0, 0) }
        defer { freeifaddrs(addresses) }
        var down: UInt64 = 0, up: UInt64 = 0
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            let name = String(cString: entry.pointee.ifa_name)
            if entry.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), name.hasPrefix("en"),
               let data = entry.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) {
                down += UInt64(data.pointee.ifi_ibytes)
                up += UInt64(data.pointee.ifi_obytes)
            }
            cursor = entry.pointee.ifa_next
        }
        return (down, up)
    }

    static func localIPv4() -> String? {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return nil }
        defer { freeifaddrs(addresses) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            let name = String(cString: entry.pointee.ifa_name)
            if let addr = entry.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET), name.hasPrefix("en") {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    return String(cString: host)
                }
            }
            cursor = entry.pointee.ifa_next
        }
        return nil
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        let kb = bytesPerSecond / 1024
        if kb < 1 { return "0 KB/s" }
        if kb < 1000 { return "\(Int(kb)) KB/s" }
        return String(format: "%.1f MB/s", kb / 1024)
    }

    static func size(_ bytes: Double) -> String {
        let gb = bytes / 1_073_741_824
        return gb >= 100 ? "\(Int(gb)) GB" : String(format: "%.1f GB", gb)
    }
}

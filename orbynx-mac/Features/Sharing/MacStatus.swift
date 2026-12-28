import Foundation
import IOKit.ps
import OrbynxProtocol
import Synchronization

/// Reads how this Mac is doing: battery, storage, memory and processor.
/// Whatever the system doesn't say is left out.
nonisolated final class MacStatus: Sendable {
    private struct Ticks {
        var busy: UInt64 = 0
        var total: UInt64 = 0
    }

    /// The system counts from its start, so the load is what came since the last time.
    private let last = Mutex<(ticks: Ticks, load: Int32?)>((Ticks(), nil))
    private let processor: String
    private let product: String

    init() {
        processor = Self.text(Self.systemText("machdep.cpu.brand_string"))
        product = Self.text(Self.productName())
    }

    func read() -> ComputerState {
        var state = ComputerState()
        if let battery = Self.battery() { state.battery = battery }
        if let (size, free) = Self.storage() { (state.storageSize, state.storageFree) = (size, free) }
        if let (size, used) = Self.memory() { (state.memorySize, state.memoryUsed) = (size, used) }
        if let load = processorLoad() { state.processorLoad = load }
        (state.uptime, state.processor, state.product) = (Self.uptime(), processor, product)
        return state
    }

    // MARK: - Battery

    /// `nil` for a Mac without one.
    private static func battery() -> BatteryStatus? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let level = details[kIOPSCurrentCapacityKey] as? Int, let full = details[kIOPSMaxCapacityKey] as? Int, full > 0
            else { continue }
            return battery(
                level: min(100, max(0, level * 100 / full)), isPluggedIn: details[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                isCharging: details[kIOPSIsChargingKey] as? Bool == true, isCharged: details[kIOPSIsChargedKey] as? Bool == true
            )
        }
        return nil
    }

    static func battery(level: Int, isPluggedIn: Bool, isCharging: Bool, isCharged: Bool) -> BatteryStatus {
        guard isPluggedIn else { return BatteryStatus(level: Int32(level), state: .discharging) }
        // A Mac that holds its battery at 80% says neither.
        let state: BatteryStatus.State = isCharging ? .charging : isCharged || level == 100 ? .full : .notCharging
        return BatteryStatus(level: Int32(level), state: state, source: .ac)
    }

    // MARK: - Storage and memory

    /// Of the disk with the user's files. What macOS can free by itself counts as free, as in Finder.
    private static func storage() -> (size: Int64, free: Int64)? {
        let home = URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory)
        guard let values = try? home.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]),
              let size = values.volumeTotalCapacity.map(Int64.init), size > 0 else { return nil }
        let free = max(values.volumeAvailableCapacityForImportantUsage ?? 0, Int64(values.volumeAvailableCapacity ?? 0))
        return (size, min(size, max(0, free)))
    }

    /// Used as Activity Monitor counts it: without files that are only kept in case they are needed again.
    private static func memory() -> (size: Int64, used: Int64)? {
        var statistics = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &statistics) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let size = Int64(ProcessInfo.processInfo.physicalMemory)
        let app = Int64(statistics.internal_page_count) - Int64(statistics.purgeable_count)
        let pages = max(0, app) + Int64(statistics.wire_count) + Int64(statistics.compressor_page_count)
        return (size, min(size, pages * Int64(getpagesize())))
    }

    // MARK: - Processor

    /// `nil` the first time.
    private func processorLoad() -> Int32? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        // In the order of CPU_STATE_USER, _SYSTEM, _IDLE and _NICE.
        let (user, system, idle, nice) = info.cpu_ticks
        let busy = UInt64(user) + UInt64(system) + UInt64(nice)
        let now = Ticks(busy: busy, total: busy + UInt64(idle))
        return last.withLock { last in
            let isFirst = last.ticks.total == 0
            // Too soon after the last time says nothing, and the counters start over at some point.
            guard now.total >= last.ticks.total + 50, now.busy >= last.ticks.busy else {
                if now.total < last.ticks.total || now.busy < last.ticks.busy { last.ticks = now }
                return last.load
            }
            if !isFirst { last.load = Int32((now.busy - last.ticks.busy) * 100 / (now.total - last.ticks.total)) }
            last.ticks = now
            return last.load
        }
    }

    /// Also counts the time asleep.
    private static func uptime() -> Int64 {
        var start = timeval()
        var size = MemoryLayout<timeval>.stride
        guard sysctlbyname("kern.boottime", &start, &size, nil, 0) == 0, start.tv_sec > 0 else { return 0 }
        return max(0, Int64(Date.now.timeIntervalSince1970) - Int64(start.tv_sec))
    }

    // MARK: - Names

    /// Such as "MacBook Pro (14-inch, 2024)". Macs with an Intel processor don't have it.
    private static func productName() -> String {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        guard entry != 0 else { return "" }
        defer { IOObjectRelease(entry) }
        let value = IORegistryEntryCreateCFProperty(entry, "product-name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        return (value as? Data).map { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } ?? ""
    }

    private static func systemText(_ name: String) -> String {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "" }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return "" }
        return String(cString: bytes)
    }

    /// Within the rule that the phone checks.
    private static func text(_ text: String) -> String {
        let printable = String(String.UnicodeScalarView(text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
        return String(printable.trimmingCharacters(in: .whitespacesAndNewlines).prefix(ComputerState.maxTextLength))
    }
}

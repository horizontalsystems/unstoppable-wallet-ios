import Foundation

enum ProcessClock {
    /// Wall-clock start of this process, from the kernel; falls back to the first access when unavailable
    static let startDate: Date = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]

        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0 else {
            return Date()
        }

        let startTime = info.kp_proc.p_starttime
        return Date(timeIntervalSince1970: TimeInterval(startTime.tv_sec) + TimeInterval(startTime.tv_usec) / 1_000_000)
    }()

    static var secondsSinceStart: TimeInterval {
        Date().timeIntervalSince(startDate)
    }

    /// Monotonic clock (`systemUptime`) for measuring intervals; it does not jump when the wall clock is changed
    static var uptime: TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }
}

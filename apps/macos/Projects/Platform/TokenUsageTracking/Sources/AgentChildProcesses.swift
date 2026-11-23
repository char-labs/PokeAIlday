import Foundation

/// A live process and the process that launched it. Only parent, name and start time are read.
struct ChildProcess: Equatable, Sendable {
    let parentPID: Int
    let parentName: String
    let startedAt: Date
}

extension AgentActivityReader {
    /// Every live process whose parent is also live, with that parent's executable name.
    static func runningChildProcesses() -> [ChildProcess] {
        let capacity = proc_listallpids(nil, 0)
        guard capacity > 0 else { return [] }
        // Room for processes started between the two calls.
        var pids = [pid_t](repeating: 0, count: Int(capacity) + 64)
        let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        guard count > 0 else { return [] }
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        let processes = pids.prefix(Int(count)).compactMap { pid -> proc_bsdinfo? in
            var info = proc_bsdinfo()
            return pid > 0 && proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? info : nil
        }
        let names = Dictionary(processes.map { info in
            (info.pbi_pid, withUnsafeBytes(of: info.pbi_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) })
        }, uniquingKeysWith: { first, _ in first })
        return processes.compactMap { info in
            names[info.pbi_ppid].map {
                ChildProcess(parentPID: Int(info.pbi_ppid), parentName: $0,
                             startedAt: Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec)))
            }
        }
    }
}

import Foundation

/// A live process and the process that launched it. Only parent, name and start time are listed.
struct ChildProcess: Equatable, Sendable {
    let parentPID: Int
    let parentName: String
    let startedAt: Date
    var pid = 0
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
                             startedAt: Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec)), pid: Int(info.pbi_pid))
            }
        }
    }

    /// Whether a process holds the file open: `nil` when its open files cannot be listed.
    static func hasOpenFile(_ path: String, pid: Int) -> Bool? {
        let infoSize = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
        return openDescriptors(pid)?.contains { fd in
            guard fd.proc_fdtype == PROX_FDTYPE_VNODE else { return false }
            var info = vnode_fdinfowithpath()
            guard proc_pidfdinfo(Int32(pid), fd.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, infoSize) == infoSize else { return false }
            let open = withUnsafeBytes(of: info.pvip.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            return canonicalPath(open) == canonicalPath(path)
        }
    }

    /// The process's open file descriptors: `nil` when they cannot be listed.
    static func openDescriptors(_ pid: Int) -> [proc_fdinfo]? {
        guard pid > 0 else { return nil }
        let bufferSize = proc_pidinfo(Int32(pid), PROC_PIDLISTFDS, 0, nil, 0)
        guard bufferSize > 0 else { return nil }
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bufferSize) / MemoryLayout<proc_fdinfo>.stride)
        let used = fds.withUnsafeMutableBytes { proc_pidinfo(Int32(pid), PROC_PIDLISTFDS, 0, $0.baseAddress, bufferSize) }
        guard used > 0 else { return nil }
        return Array(fds.prefix(Int(used) / MemoryLayout<proc_fdinfo>.stride))
    }

    /// The kernel reports `/private/tmp/…` where Foundation shortens to `/tmp/…`; compare without the prefix.
    static func canonicalPath(_ path: String) -> String {
        path.hasPrefix("/private/") ? String(path.dropFirst("/private".count)) : path
    }
}

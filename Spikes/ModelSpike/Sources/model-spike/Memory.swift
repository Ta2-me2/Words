import Darwin
import Foundation
import MLX

enum Memory {
    /// The most the process has had in use, by the system's own count
    /// (physical footprint, which includes the GPU buffers MLX maps).
    static func processPeakBytes() -> Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return 0 }
        return Int64(max(info.phys_footprint, UInt64(bitPattern: info.ledger_phys_footprint_peak)))
    }

    /// The larger of the MLX pool's peak and the process peak.
    static func peakBytes() -> Int64 {
        max(Int64(MLX.Memory.peakMemory), processPeakBytes())
    }
}

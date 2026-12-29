import Foundation
import IOKit

struct GPUStats {
    var deviceUtilization: Double = 0
    var rendererUtilization: Double = 0
    var tilerUtilization: Double = 0
    var inUseMemoryGB: Double = 0
}

struct FanReading: Identifiable {
    let id: Int
    let currentRPM: Int
    let maxRPM: Int
}

final class HardwareSensors {
    // MARK: - Apple Silicon GPU via IOAccelerator
    static func readGPU() -> GPUStats {
        var stats = GPUStats()
        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching("IOAccelerator"),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return stats
        }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            var propsRef: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let props = propsRef?.takeRetainedValue() as? [String: Any],
               let perf = props["PerformanceStatistics"] as? [String: Any] {
                if let dev = perf["Device Utilization %"] as? NSNumber {
                    stats.deviceUtilization = dev.doubleValue
                }
                if let ren = perf["Renderer Utilization %"] as? NSNumber {
                    stats.rendererUtilization = ren.doubleValue
                }
                if let til = perf["Tiler Utilization %"] as? NSNumber {
                    stats.tilerUtilization = til.doubleValue
                }
                if let mem = perf["In use system memory"] as? NSNumber {
                    stats.inUseMemoryGB = mem.doubleValue / 1_073_741_824.0
                }
                break
            }
        }
        return stats
    }

    // MARK: - AppleSMC Fan RPM Reader
    private struct SMCKeyDataVers {
        var major: UInt8 = 0
        var minor: UInt8 = 0
        var build: UInt8 = 0
        var reserved: UInt8 = 0
        var release: UInt16 = 0
    }

    private struct SMCKeyDataPLimit {
        var version: UInt16 = 0
        var length: UInt16 = 0
        var cpuPLimit: UInt32 = 0
        var gpuPLimit: UInt32 = 0
        var memPLimit: UInt32 = 0
    }

    private struct SMCKeyDataKeyInfo {
        var dataSize: UInt32 = 0
        var dataType: UInt32 = 0
        var dataAttributes: UInt8 = 0
    }

    private struct SMCKeyData {
        var key: UInt32 = 0
        var vers = SMCKeyDataVers()
        var pLimitData = SMCKeyDataPLimit()
        var keyInfo = SMCKeyDataKeyInfo()
        // Swift drops the nested struct's tail padding that the kernel's C layout has (total must be 80 bytes).
        var padding: UInt16 = 0
        var result: UInt8 = 0
        var status: UInt8 = 0
        var data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: (
            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
        ) = (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0)
    }

    private static func fourCC(_ s: String) -> UInt32 {
        var res: UInt32 = 0
        for b in s.utf8.prefix(4) {
            res = (res << 8) | UInt32(b)
        }
        return res
    }

    private static func readSMCValue(conn: io_connect_t, key: String) -> Double? {
        var input = SMCKeyData()
        var output = SMCKeyData()
        input.key = fourCC(key)
        input.data8 = 9 // kSMCGetKeyInfo

        var outSize = MemoryLayout<SMCKeyData>.stride
        let kr1 = IOConnectCallStructMethod(conn, 2, &input, MemoryLayout<SMCKeyData>.stride, &output, &outSize)
        guard kr1 == KERN_SUCCESS, output.result == 0 else { return nil }

        let dataSize = output.keyInfo.dataSize
        let dataType = output.keyInfo.dataType

        input.keyInfo.dataSize = dataSize
        input.data8 = 5 // kSMCReadKey
        outSize = MemoryLayout<SMCKeyData>.stride
        let kr2 = IOConnectCallStructMethod(conn, 2, &input, MemoryLayout<SMCKeyData>.stride, &output, &outSize)
        guard kr2 == KERN_SUCCESS, output.result == 0 else { return nil }

        let b0 = output.bytes.0
        let b1 = output.bytes.1
        let b2 = output.bytes.2
        let b3 = output.bytes.3

        // 'flt ' (Apple Silicon IEEE 754 little-endian float)
        if dataType == fourCC("flt ") && dataSize == 4 {
            let bits = UInt32(b0) | (UInt32(b1) << 8) | (UInt32(b2) << 16) | (UInt32(b3) << 24)
            return Double(Float(bitPattern: bits))
        }
        // 'fpe2' (big-endian 14.2 fixed point)
        if dataType == fourCC("fpe2") && dataSize == 2 {
            let raw = (UInt16(b0) << 8) | UInt16(b1)
            return Double(raw) / 4.0
        }
        // 'ui8 '
        if dataType == fourCC("ui8 ") && dataSize == 1 {
            return Double(b0)
        }
        return nil
    }

    static func readFans() -> [FanReading] {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return [] }
        defer { IOObjectRelease(service) }

        var conn: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &conn) == KERN_SUCCESS else { return [] }
        defer { IOServiceClose(conn) }

        let fanCount = Int(readSMCValue(conn: conn, key: "FNum") ?? 0)
        guard fanCount > 0 else { return [] }

        var fans: [FanReading] = []
        for i in 0..<min(fanCount, 4) {
            let cur = Int((readSMCValue(conn: conn, key: "F\(i)Ac") ?? 0).rounded())
            let maxRpm = Int((readSMCValue(conn: conn, key: "F\(i)Mx") ?? 6000).rounded())
            fans.append(FanReading(id: i, currentRPM: max(0, cur), maxRPM: max(1, maxRpm)))
        }
        return fans
    }
}

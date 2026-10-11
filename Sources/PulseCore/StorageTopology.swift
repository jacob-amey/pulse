import Foundation
import Darwin

public struct APFSContainerReading: Identifiable, Codable, Sendable {
    public let id: String, device: String, physicalStores: [String], capacity: Double, free: Double,
        volumes: [APFSVolumeReading]
}
public struct APFSVolumeReading: Identifiable, Codable, Sendable {
    public let id: String, name: String, used: Double, roles: [String]
}
public enum StorageTopology {
    public static func parse(_ data: Data) -> [APFSContainerReading]? {
        guard
            let plist = try? PropertyListSerialization.propertyList(from: data, format: nil)
                as? [String: Any], let containers = plist["Containers"] as? [[String: Any]]
        else { return nil }
        return containers.compactMap { c in
            guard let device = c["ContainerReference"] as? String,
                let capacity = (c["CapacityCeiling"] as? NSNumber)?.doubleValue,
                let free = (c["CapacityFree"] as? NSNumber)?.doubleValue, capacity >= 0, free >= 0,
                free <= capacity
            else { return nil }
            let physical = (c["PhysicalStores"] as? [[String: Any]] ?? []).compactMap {
                $0["DeviceIdentifier"] as? String
            }
            let volumes = (c["Volumes"] as? [[String: Any]] ?? []).compactMap {
                v -> APFSVolumeReading? in
                guard let id = v["DeviceIdentifier"] as? String, let name = v["Name"] as? String,
                    let used = (v["CapacityInUse"] as? NSNumber)?.doubleValue
                else { return nil }
                return APFSVolumeReading(
                    id: id, name: name, used: used, roles: v["Roles"] as? [String] ?? [])
            }
            return APFSContainerReading(
                id: c["APFSContainerUUID"] as? String ?? device, device: device,
                physicalStores: physical, capacity: capacity, free: free, volumes: volumes)
        }
    }
    public static func read() -> [APFSContainerReading]? {
        // Apple's installed system utility, fixed read-only operation, bounded runtime/output.
        // No shell, external script, developer tool, privilege, or network request.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(
            "Pulse-APFS-" + UUID().uuidString)
        guard FileManager.default.createFile(atPath: file.path, contents: nil),
            let output = try? FileHandle(forWritingTo: file)
        else { return nil }
        defer {
            try? output.close()
            try? FileManager.default.removeItem(at: file)
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        process.arguments = ["apfs", "list", "-plist"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do { try process.run() } catch { return nil }
        if finished.wait(timeout: .now() + 3) == .timedOut {
            if process.isRunning { process.terminate() }
            if finished.wait(timeout: .now() + 0.5) == .timedOut, process.isRunning {
                kill(process.processIdentifier, SIGKILL)
                _ = finished.wait(timeout: .now() + 0.5)
            }
            return nil
        }
        guard process.terminationStatus == 0,
            let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
            let size = attributes[.size] as? NSNumber, size.intValue < 8 * 1024 * 1024,
            let data = try? Data(contentsOf: file)
        else { return nil }
        return parse(data)
    }
}

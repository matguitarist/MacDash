// Minimal reader for the System Management Controller (AppleSMC), through the
// public IOKit user-client calls. Only float keys are read. No admin rights
// are needed to read.
//
// Keys used by MacDash:
//   PSTR  whole-system power in watts (DC in), on Apple silicon Macs

import Foundation
import IOKit

nonisolated final class SMC {
    /// The kernel's SMCParamStruct, 80 bytes. Offsets match the struct the
    /// AppleSMC driver expects; only the fields MacDash uses are named.
    private enum Layout {
        static let size = 80
        static let key = 0
        static let dataSize = 28
        static let dataType = 32
        static let result = 40
        static let command = 42
        static let bytes = 48
    }

    private enum Command: UInt8 {
        case readBytes = 5
        case readKeyInfo = 9
    }

    private static let structMethodSelector: UInt32 = 2
    private static let floatType = fourCharCode("flt ")

    private var connection: io_connect_t = 0

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else { return nil }
    }

    deinit {
        IOServiceClose(connection)
    }

    /// The key's value if it exists and is a 4-byte float, else nil.
    func readFloat(_ key: String) -> Float? {
        var input = [UInt8](repeating: 0, count: Layout.size)
        store(Self.fourCharCode(key), in: &input, at: Layout.key)
        input[Layout.command] = Command.readKeyInfo.rawValue

        guard let info = call(input), info[Layout.result] == 0 else { return nil }
        let dataSize: UInt32 = load(from: info, at: Layout.dataSize)
        let dataType: UInt32 = load(from: info, at: Layout.dataType)
        guard dataSize == 4, dataType == Self.floatType else { return nil }

        store(dataSize, in: &input, at: Layout.dataSize)
        input[Layout.command] = Command.readBytes.rawValue
        guard let output = call(input), output[Layout.result] == 0 else { return nil }
        let value: Float = load(from: output, at: Layout.bytes)
        return value.isFinite ? value : nil
    }

    private func call(_ input: [UInt8]) -> [UInt8]? {
        var input = input
        var output = [UInt8](repeating: 0, count: Layout.size)
        var outputSize = Layout.size
        let result = IOConnectCallStructMethod(connection, Self.structMethodSelector,
                                               &input, Layout.size, &output, &outputSize)
        return result == KERN_SUCCESS ? output : nil
    }

    private func store(_ value: UInt32, in buffer: inout [UInt8], at offset: Int) {
        withUnsafeBytes(of: value) { bytes in
            for index in 0..<4 { buffer[offset + index] = bytes[index] }
        }
    }

    private func load<T>(from buffer: [UInt8], at offset: Int) -> T {
        buffer[offset..<(offset + MemoryLayout<T>.size)].withUnsafeBytes { $0.loadUnaligned(as: T.self) }
    }

    private static func fourCharCode(_ text: String) -> UInt32 {
        text.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }
}

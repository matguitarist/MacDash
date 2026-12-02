// Looks up IOKit functions that macOS exports but doesn't declare in a header
// (HID temperature sensors, IOReport energy counters). They are resolved with
// dlsym and called as C functions, so a macOS that drops one makes that
// reading disappear instead of failing to launch.

import Darwin

enum PrivateSymbols {
    private static let ioKit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)
    private static let ioReport = dlopen("/usr/lib/libIOReport.dylib", RTLD_LAZY)

    static func ioKitFunction<T>(_ name: String, as type: T.Type) -> T? {
        lookUp(name, in: ioKit, as: type)
    }

    static func ioReportFunction<T>(_ name: String, as type: T.Type) -> T? {
        lookUp(name, in: ioReport, as: type)
    }

    private static func lookUp<T>(_ name: String, in handle: UnsafeMutableRawPointer?, as type: T.Type) -> T? {
        guard let handle, let symbol = dlsym(handle, name) else { return nil }
        return unsafeBitCast(symbol, to: type)
    }
}

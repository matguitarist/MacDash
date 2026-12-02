// Looks up IOKit functions that macOS exports but doesn't declare in a header
// (HID temperature sensors, IOReport energy counters). They are resolved with
// dlsym and called as C functions, so a macOS that drops one makes that
// reading disappear instead of failing to launch.

import Darwin

nonisolated enum PrivateSymbols {
    private static let ioKitPath = "/System/Library/Frameworks/IOKit.framework/IOKit"
    private static let ioReportPath = "/usr/lib/libIOReport.dylib"

    static func ioKitFunction<T>(_ name: String, as type: T.Type) -> T? {
        lookUp(name, in: ioKitPath, as: type)
    }

    static func ioReportFunction<T>(_ name: String, as type: T.Type) -> T? {
        lookUp(name, in: ioReportPath, as: type)
    }

    /// dlopen is reference-counted and returns the same handle each time, and
    /// lookups only happen when samplers are created, so no handle is kept.
    private static func lookUp<T>(_ name: String, in path: String, as type: T.Type) -> T? {
        guard let handle = dlopen(path, RTLD_LAZY), let symbol = dlsym(handle, name) else { return nil }
        return unsafeBitCast(symbol, to: type)
    }
}

import AppKit

/// Built-in display brightness via the private DisplayServices framework (best effort).
final class BrightnessService {
    private typealias GetFn = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (UInt32, Float) -> Int32

    private let getFn: GetFn?
    private let setFn: SetFn?

    init() {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        if let handle = dlopen(path, RTLD_NOW) {
            getFn = dlsym(handle, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: GetFn.self) }
            setFn = dlsym(handle, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: SetFn.self) }
        } else {
            getFn = nil
            setFn = nil
        }
    }

    @MainActor
    private var displayID: CGDirectDisplayID {
        NSScreen.screens.first(where: \.isBuiltIn)?.displayID ?? CGMainDisplayID()
    }

    @MainActor
    var brightness: Float? {
        guard let getFn else { return nil }
        var value: Float = 0
        return getFn(displayID, &value) == 0 ? value : nil
    }

    @MainActor
    func setBrightness(_ value: Float) {
        _ = setFn?(displayID, max(0, min(1, value)))
    }
}

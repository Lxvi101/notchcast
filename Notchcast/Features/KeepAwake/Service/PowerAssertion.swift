import Foundation
import IOKit.pwr_mgt

/// One held IOKit power assertion: dropping the last reference releases it, and so does exiting.
final class PowerAssertion: Sendable {
    private let id: IOPMAssertionID

    /// `timeout` lets the kernel release a timed session itself, should the app's own timer slip.
    init?(_ type: KeepAwakeOptions.Assertion, name: String, timeout: TimeInterval?) {
        // The CFSTR key macros never reach Swift, so the spelled-out keys stand in for them.
        var properties: [String: Any] = [
            "AssertType": type.rawValue,
            "AssertLevel": kIOPMAssertionLevelOn,
            "AssertName": name
        ]
        if let timeout {
            properties["TimeoutSeconds"] = max(1, timeout.rounded(.up))
            properties["TimeoutAction"] = "TimeoutActionRelease"
        }
        var id = IOPMAssertionID(0)
        guard IOPMAssertionCreateWithProperties(properties as CFDictionary, &id) == kIOReturnSuccess
        else { return nil }
        self.id = id
    }

    deinit {
        IOPMAssertionRelease(id)
    }
}

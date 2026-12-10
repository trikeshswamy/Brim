import Foundation
import IOKit.ps
import BrimCore

@_silgen_name("IOPSCopyPowerSourcesByType")
private func copyPowerSources(_ type: Int32) -> Unmanaged<CFTypeRef>?

/// Bluetooth headphones' battery as macOS itself lists it among its power sources (the "Accessory Source" entries,
/// the same list behind the battery widget). Your OnePlus Nord Buds 3r are there ("Current Capacity" 100) though
/// they report nothing the AirPods way (found 2026-11-27 by looking at how Droppy reads them: it calls this too).
///
/// `IOPSCopyPowerSourcesByType` isn't public API (like the AirPods `batteryPercent…` values Brim already reads); the
/// public `IOPSCopyPowerSourcesInfo` lists only the Mac's own battery. If a later macOS removes it, this returns nil.
enum AccessoryPowerSources {
    /// The level 0–100 of the Bluetooth accessory named `name` ("OnePlus Nord Buds 3r"), or nil.
    static func level(named name: String) -> Int? {
        guard !name.isEmpty, let blob = copyPowerSources(0)?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        let descriptions = list.compactMap { IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? [String: Any] }
        return AccessoryPowerSourceRules.level(named: name, in: descriptions)
    }
}

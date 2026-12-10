import Foundation

/// Picks a Bluetooth accessory's level out of macOS's power-source list (`AccessoryPowerSources`): only an
/// "Accessory Source" over Bluetooth whose name matches, as current ÷ max capacity in percent.
public enum AccessoryPowerSourceRules {
    public static func level(named name: String, in sources: [[String: Any]]) -> Int? {
        let wanted = name.lowercased()
        for source in sources {
            guard source["Type"] as? String == "Accessory Source",
                  source["Transport Type"] as? String == "Bluetooth",
                  let sourceName = (source["Name"] as? String)?.lowercased(),
                  sourceName == wanted || sourceName.contains(wanted) || wanted.contains(sourceName),
                  let current = (source["Current Capacity"] as? NSNumber)?.doubleValue,
                  let max = (source["Max Capacity"] as? NSNumber)?.doubleValue, max > 0 else { continue }
            let percent = Int((current / max * 100).rounded())
            return (0...100).contains(percent) ? percent : nil
        }
        return nil
    }
}

#if os(macOS)
    import AppKit
    import IOKit.ps

    struct DeviceState: Tool {
        let name = "device_state"

        func run(_: [String: Any]) -> [String: Any] {
            let workspace = NSWorkspace.shared
            // The session only has this key while the screen is locked.
            let session = CGSessionCopyCurrentDictionary() as? [String: Any]
            let locked = session?["CGSSessionScreenIsLocked"] as? Bool ?? false
            var state: [String: Any] = [
                "locked": locked,
                "screensaver": workspace.runningApplications.contains { $0.bundleIdentifier == "com.apple.ScreenSaver.Engine" },
            ]
            if let app = workspace.frontmostApplication, let url = app.bundleURL {
                let version = Bundle(url: url)?.infoDictionary?["CFBundleShortVersionString"] as? String
                state["in_front"] = [shownName(of: url), version].compactMap { $0 }.joined(separator: " ")
            }
            state.merge(frontWindow(locked: locked)) { _, new in new }
            let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
            let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
            let battery = sources.lazy
                .compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
                .first { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }
            if let battery {
                state["battery"] = battery[kIOPSCurrentCapacityKey]
                state["charging"] = battery[kIOPSIsChargingKey]
            }
            return state
        }

        // shownName is the app's name as the person sees it in Finder, which
        // follows a renamed copy, without ".app".
        private func shownName(of app: URL) -> String {
            let name = FileManager.default.displayName(atPath: app.path)
            return name.hasSuffix(".app") ? String(name.dropLast(".app".count)) : name
        }

        // frontWindow tells the window in front and whether xenon can operate it,
        // or why not, so the model knows before it tries a screen tool.
        @MainActor
        private func frontWindow(locked: Bool) -> [String: Any] {
            if locked {
                return ["can_operate": false, "why_not": "The Mac is locked."]
            }
            guard AXIsProcessTrusted() else {
                return ["can_operate": false, "why_not": "xenon needs Accessibility."]
            }
            do {
                return ["window": try FrontWindow().title, "can_operate": true]
            } catch {
                return ["can_operate": false, "why_not": error.localizedDescription]
            }
        }
    }
#else
    import UIKit

    struct DeviceState: Tool {
        let name = "device_state"

        func run(_: [String: Any]) -> [String: Any] {
            let device = UIDevice.current
            device.isBatteryMonitoringEnabled = true
            return [
                "model": device.model,
                "system": "\(device.systemName) \(device.systemVersion)",
                "battery": Int(device.batteryLevel * 100),
                "charging": [.charging, .full].contains(device.batteryState),
                "low_power": ProcessInfo.processInfo.isLowPowerModeEnabled,
            ]
        }
    }
#endif

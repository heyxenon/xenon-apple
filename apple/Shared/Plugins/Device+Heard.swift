import CoreLocation

#if os(macOS)
    import IOKit.ps
#else
    import UIKit
#endif

// What this device hears for its plugins: the power, the screen on a Mac,
// and places. iOS tells an app of the power only while it runs, and of the
// screen never, since it suspends apps.
extension Device: CLLocationManagerDelegate {
    // Once, as the device starts.
    func listen() {
        locations.delegate = self
        #if os(macOS)
            let source = IOPSNotificationCreateRunLoopSource(
                { device in
                    Unmanaged<Device>.fromOpaque(device!).takeUnretainedValue().powerChanged()
                }, Unmanaged.passUnretained(self).toOpaque()
            ).takeRetainedValue()
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            for (name, state) in ["com.apple.screenIsLocked": "locked", "com.apple.screenIsUnlocked": "unlocked"] {
                DistributedNotificationCenter.default().addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] _ in
                    self?.heard(["kind": "screen", "state": state])
                }
            }
        #else
            UIDevice.current.isBatteryMonitoringEnabled = true
            for name in [UIDevice.batteryStateDidChangeNotification, UIDevice.batteryLevelDidChangeNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(powerChanged), name: name, object: nil)
            }
        #endif
    }

    // Go works out the change from each, and skips one that changed nothing.
    @objc func powerChanged() {
        let now = power()
        heard(["kind": "power", "plugged": now.plugged, "percent": now.percent])
    }

    // Watches the circle of each place plugin that's on. Only new or moved
    // circles start, so the list changing after each run leaves the rest be.
    // A circle can't start without Always, so none does until it's on.
    func watchPlaces() {
        #if !STORE  // the store build has no plugins, so it never asks for Always
            guard locations.authorizationStatus == .authorizedAlways else { return }
            let circles = placeCircles
            let watched = locations.monitoredRegions.compactMap { $0 as? CLCircularRegion }
            for region in locations.monitoredRegions where !circles.contains(where: { $0.identifier == region.identifier }) {
                locations.stopMonitoring(for: region)
            }
            for circle in circles where !watched.contains(where: { same($0, circle) }) {
                locations.startMonitoring(for: circle)
            }
        #endif
    }

    // A plugin has one place at most.
    private var placeCircles: [CLCircularRegion] {
        plugins.filter(\.on).compactMap { plugin in
            guard let place = plugin.when.first(where: { $0.on == "place" }) else { return nil }
            let middle = CLLocationCoordinate2D(latitude: place.lat ?? 0, longitude: place.lon ?? 0)
            return CLCircularRegion(center: middle, radius: place.metres ?? 0, identifier: plugin.name)
        }
    }

    func locationManager(_: CLLocationManager, didEnterRegion region: CLRegion) {
        heard(["kind": "place", "plugin": region.identifier, "state": "enter"])
    }

    func locationManager(_: CLLocationManager, didExitRegion region: CLRegion) {
        heard(["kind": "place", "plugin": region.identifier, "state": "exit"])
    }

    func locationManagerDidChangeAuthorization(_: CLLocationManager) {
        watchPlaces()
    }
}

// The events Go may wait for here, told to it as it starts.
#if os(macOS)
    let hears = ["power", "screen", "place"]  // macOS lets no app read another's notices
#elseif STORE
    let hears: [String] = []  // the store build has no plugins
#else
    let hears = ["power", "place"]  // iOS lets no app read another's notices, nor tells a suspended one of the screen
#endif

// The one location manager, which watches places and outlives its dialogs.
let locations = CLLocationManager()

struct Power {
    let plugged: Bool
    let percent: Int
}

// CLRegion's own equality is undocumented.
private func same(_ a: CLCircularRegion, _ b: CLCircularRegion) -> Bool {
    a.identifier == b.identifier && a.radius == b.radius && a.center.latitude == b.center.latitude
        && a.center.longitude == b.center.longitude
}

#if os(macOS)
    // A Mac without a battery counts as full.
    private func power() -> Power {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let plugged = IOPSGetProvidingPowerSourceType(info).takeUnretainedValue() as String == kIOPSACPowerValue
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as Array
        let battery = sources.compactMap { IOPSGetPowerSourceDescription(info, $0).takeUnretainedValue() as? [String: Any] }
            .first { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }
        guard let now = battery?[kIOPSCurrentCapacityKey] as? Int, let most = battery?[kIOPSMaxCapacityKey] as? Int, most > 0 else {
            return Power(plugged: plugged, percent: 100)
        }
        return Power(plugged: plugged, percent: now * 100 / most)
    }
#else
    private func power() -> Power {
        let battery = UIDevice.current
        return Power(plugged: [.charging, .full].contains(battery.batteryState), percent: Int((battery.batteryLevel * 100).rounded()))
    }
#endif

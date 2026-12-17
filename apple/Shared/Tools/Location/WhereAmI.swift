#if os(iOS)
    import CoreLocation

    // where_am_i takes the first location the phone finds, with its place name
    // when the geocoder knows it.
    struct WhereAmI: Tool {
        let name = "where_am_i"
        let needs = [Access.location]
        private let limitSeconds = 15

        func run(_: [String: Any]) async throws -> [String: Any] {
            // With Location Services off, no location would ever come.
            guard CLLocationManager.locationServicesEnabled() else {
                throw ToolError(word: "tools.location_off")
            }
            let finding = Task { () -> CLLocation? in
                for try await update in CLLocationUpdate.liveUpdates() {
                    if let location = update.location {
                        return location
                    }
                }
                return nil
            }
            let timeout = Task {
                try await Task.sleep(for: .seconds(limitSeconds))
                finding.cancel()
            }
            defer { timeout.cancel() }
            guard let location = try? await finding.value else {
                throw ToolError(word: "tools.location_timeout", ["seconds": String(limitSeconds)])
            }
            var result: [String: Any] = [
                "latitude": location.coordinate.latitude,
                "longitude": location.coordinate.longitude,
                "accuracy_meters": Int(location.horizontalAccuracy),
            ]
            if let place = try? await CLGeocoder().reverseGeocodeLocation(location).first {
                result["place"] = [place.name, place.locality, place.country].compactMap { $0 }.joined(separator: ", ")
            }
            return result
        }
    }
#endif

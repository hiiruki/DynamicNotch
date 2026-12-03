import CoreLocation
import Foundation

/// The part of Open-Meteo's `current` block the lock screen uses.
private struct OpenMeteoCurrent: Decodable {
    let temperature: Double
    let weatherCode: Int
    let isDay: Int

    // Spelled out: convertFromSnakeCase turns "temperature_2m" into "temperature2M".
    enum CodingKeys: String, CodingKey {
        case temperature = "temperature_2m", weatherCode = "weather_code", isDay = "is_day"
    }
}

private struct OpenMeteoResponse: Decodable {
    let current: OpenMeteoCurrent
}

/// Current weather at the Mac's location for the lock screen, from Open-Meteo (free, no API key;
/// WeatherKit needs a paid developer team, which ad-hoc builds don't have).
@Observable final class WeatherMonitor: NSObject, CLLocationManagerDelegate {
    struct Current: Equatable {
        var symbol: String
        var temperature: String
    }

    private(set) var current: Current?
    @ObservationIgnored private let location = CLLocationManager()
    @ObservationIgnored private var fetchedAt = Date.distantPast

    override init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    /// At most every 15 minutes. The first call asks for location access, so make it while the screen is unlocked.
    func refresh() {
        guard Date().timeIntervalSince(fetchedAt) > 15 * 60 else { return }
        if location.authorizationStatus == .notDetermined { return location.requestWhenInUseAuthorization() }
        location.requestLocation()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        // Granted access reads as "always" or "when in use" depending on the macOS version.
        if ![.notDetermined, .denied, .restricted].contains(manager.authorizationStatus) { refresh() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coordinate = locations.last?.coordinate else { return }
        Task { await fetch(at: coordinate) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        NSLog("DynamicNotch: location failed: \(error)")
    }

    private func fetch(at coordinate: CLLocationCoordinate2D) async {
        // Two decimals (~1 km) is all the weather needs; the exact position stays on the Mac.
        let (latitude, longitude) = (String(format: "%.2f", coordinate.latitude), String(format: "%.2f", coordinate.longitude))
        let query = "latitude=\(latitude)&longitude=\(longitude)&current=temperature_2m,weather_code,is_day"
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?\(query)") else { return }
        do {
            let (data, _) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 10))
            let current = try Self.current(fromForecast: data)
            await MainActor.run {
                self.current = current
                fetchedAt = Date()
            }
        } catch {
            NSLog("DynamicNotch: weather failed: \(error)")
        }
    }

    static func current(fromForecast data: Data) throws -> Current {
        let now = try JSONDecoder().decode(OpenMeteoResponse.self, from: data).current
        // Narrow weather style: "17°", in °F where the locale uses it.
        let temperature = Measurement(value: now.temperature, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .narrow, usage: .weather, numberFormatStyle: .number.precision(.fractionLength(0))))
        return Current(symbol: symbol(code: now.weatherCode, isDay: now.isDay == 1), temperature: temperature)
    }

    /// SF Symbol for a WMO weather code, as Open-Meteo reports them.
    static func symbol(code: Int, isDay: Bool) -> String {
        switch code {
        case 0: return isDay ? "sun.max" : "moon.stars"
        case 1, 2: return isDay ? "cloud.sun" : "cloud.moon"
        case 45, 48: return "cloud.fog"
        case 51...57: return "cloud.drizzle"
        case 61...67, 80...82: return "cloud.rain"
        case 71...77, 85, 86: return "cloud.snow"
        case 95...99: return "cloud.bolt.rain"
        default: return "cloud"
        }
    }
}

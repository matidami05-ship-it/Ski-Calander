import CoreLocation
import Observation
import SwiftUI

struct DayWeather {
    let high: Double
    let low: Double
    let rain: Int
    let code: Int
    let sunrise: String
    let sunset: String

    var icon: String {
        switch code {
        case 0: return "sun.max.fill"
        case 1, 2: return "cloud.sun.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    var summary: String {
        switch code {
        case 0: return "Clear"
        case 1, 2: return "Partly cloudy"
        case 3: return "Cloudy"
        case 45, 48: return "Fog"
        case 51...57: return "Drizzle"
        case 61...67, 80...82: return "Rain"
        case 71...77, 85, 86: return "Snow"
        case 95...99: return "Thunderstorms"
        default: return "Cloudy"
        }
    }

    var highText: String { "\(Int(high.rounded()))°" }
    var lowText: String { "\(Int(low.rounded()))°" }
}

/// Up to 16 days of forecast from Open-Meteo for the iPhone's location.
@MainActor
@Observable
final class WeatherModel {
    private(set) var days: [Date: DayWeather] = [:]

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var updated = Date.distantPast
    @ObservationIgnored private var isBusy = false

    func refresh() async {
        guard !isBusy, Date().timeIntervalSince(updated) > 1800 else { return }
        isBusy = true
        defer { isBusy = false }
        guard let place = await locate() else { return }
        if let forecast = try? await Self.fetch(place) {
            days = forecast
            updated = Date()
        }
    }

    func clear() {
        days = [:]
        updated = .distantPast
    }

    private func locate() async -> CLLocationCoordinate2D? {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        do {
            for try await update in CLLocationUpdate.liveUpdates() {
                if let location = update.location { return location.coordinate }
                if update.authorizationDenied || update.authorizationDeniedGlobally { return nil }
            }
        } catch {}
        return nil
    }

    private struct Response: Decodable {
        let daily: Daily

        struct Daily: Decodable {
            let time: [String]
            let weather_code: [Int?]
            let temperature_2m_max: [Double?]
            let temperature_2m_min: [Double?]
            let precipitation_probability_max: [Int?]
            let sunrise: [String?]
            let sunset: [String?]
        }
    }

    private static func fetch(_ place: CLLocationCoordinate2D) async throws -> [Date: DayWeather] {
        let usesFahrenheit = Locale.current.measurementSystem == .us
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            // Two decimals is about a kilometer: enough for weather, and doesn't give away an address.
            URLQueryItem(name: "latitude", value: String(format: "%.2f", place.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", place.longitude)),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset"),
            URLQueryItem(name: "temperature_unit", value: usesFahrenheit ? "fahrenheit" : "celsius"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "16")
        ]
        let (data, _) = try await URLSession.shared.data(from: components.url!)
        let daily = try JSONDecoder().decode(Response.self, from: data).daily

        let dayFormat = DateFormatter()
        dayFormat.locale = Locale(identifier: "en_US_POSIX")
        dayFormat.dateFormat = "yyyy-MM-dd"

        var result: [Date: DayWeather] = [:]
        for index in daily.time.indices {
            guard let date = dayFormat.date(from: daily.time[index]),
                  index < daily.temperature_2m_max.count, let high = daily.temperature_2m_max[index],
                  index < daily.temperature_2m_min.count, let low = daily.temperature_2m_min[index]
            else { continue }
            func at<T>(_ list: [T?]) -> T? { index < list.count ? list[index] : nil }
            result[Cal.day(date)] = DayWeather(
                high: high,
                low: low,
                rain: at(daily.precipitation_probability_max) ?? 0,
                code: at(daily.weather_code) ?? 3,
                sunrise: clock(at(daily.sunrise)),
                sunset: clock(at(daily.sunset))
            )
        }
        return result
    }

    /// "2026-12-29T07:24" → "7:24 AM"
    private static func clock(_ text: String?) -> String {
        guard let text else { return "" }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return format.date(from: text)?.formatted(date: .omitted, time: .shortened) ?? ""
    }
}

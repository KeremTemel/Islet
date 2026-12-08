import Foundation
import Observation
import SwiftUI

/// Today's weather from Open-Meteo (free, no account). Only the chosen city's coordinates
/// (rounded to ~1 km) are sent; nothing is fetched until weather is turned on.
@MainActor @Observable
final class WeatherService {
    struct Current: Equatable {
        var temperature: Double
        var apparent: Double
        var humidity: Double
        var wind: Double
        var code: Int
        var isDay: Bool
    }

    struct Hour: Identifiable, Equatable {
        var id: Date { date }
        var date: Date
        var temperature: Double
        var code: Int
        var precipitation: Int
    }

    struct Day: Identifiable, Equatable {
        var id: Date { date }
        var date: Date
        var high: Double
        var low: Double
        var code: Int
    }

    struct Place: Identifiable, Hashable {
        var id: String { "\(latitude),\(longitude)" }
        var name: String
        var detail: String
        var latitude: Double
        var longitude: Double
    }

    private(set) var current: Current?
    private(set) var hours: [Hour] = []
    private(set) var days: [Day] = []
    private(set) var updatedAt: Date?
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var settings: AppSettings { .shared }

    func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    var hasPlace: Bool { !settings.weatherCity.isEmpty }
    var unit: String { settings.weatherFahrenheit ? "°F" : "°" }

    func refresh() {
        guard settings.weatherEnabled, hasPlace, !isLoading else { return }
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", settings.weatherLatitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", settings.weatherLongitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "4"),
        ]
        if settings.weatherFahrenheit { components.queryItems?.append(URLQueryItem(name: "temperature_unit", value: "fahrenheit")) }
        guard let url = components.url else { return }
        isLoading = true
        Task {
            defer { isLoading = false }
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                try parse(data)
                errorMessage = nil
                updatedAt = Date()
            } catch {
                errorMessage = "Hava durumu alınamadı."
            }
        }
    }

    private func parse(_ data: Data) throws {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw URLError(.cannotParseResponse) }
        let offset = root["utc_offset_seconds"] as? Int ?? 0
        let zone = TimeZone(secondsFromGMT: offset) ?? .current
        if let c = root["current"] as? [String: Any] {
            current = Current(temperature: c["temperature_2m"] as? Double ?? 0,
                              apparent: c["apparent_temperature"] as? Double ?? 0,
                              humidity: c["relative_humidity_2m"] as? Double ?? 0,
                              wind: c["wind_speed_10m"] as? Double ?? 0,
                              code: c["weather_code"] as? Int ?? 0,
                              isDay: (c["is_day"] as? Int ?? 1) == 1)
        }
        let hourFormat = DateFormatter()
        hourFormat.dateFormat = "yyyy-MM-dd'T'HH:mm"
        hourFormat.timeZone = zone
        if let h = root["hourly"] as? [String: Any], let times = h["time"] as? [String] {
            let temps = h["temperature_2m"] as? [Double] ?? []
            let codes = h["weather_code"] as? [Int] ?? []
            let rain = h["precipitation_probability"] as? [Int?] ?? []
            let now = Date().addingTimeInterval(-3600)
            hours = times.enumerated().compactMap { i, t -> Hour? in
                guard let date = hourFormat.date(from: t), date > now, i < temps.count, i < codes.count else { return nil }
                return Hour(date: date, temperature: temps[i], code: codes[i], precipitation: (i < rain.count ? rain[i] : nil) ?? 0)
            }
            .prefix(7).map { $0 }
        }
        let dayFormat = DateFormatter()
        dayFormat.dateFormat = "yyyy-MM-dd"
        dayFormat.timeZone = zone
        if let d = root["daily"] as? [String: Any], let times = d["time"] as? [String] {
            let highs = d["temperature_2m_max"] as? [Double] ?? []
            let lows = d["temperature_2m_min"] as? [Double] ?? []
            let codes = d["weather_code"] as? [Int] ?? []
            days = times.enumerated().compactMap { i, t -> Day? in
                guard let date = dayFormat.date(from: t), i < highs.count, i < lows.count, i < codes.count else { return nil }
                return Day(date: date, high: highs[i], low: lows[i], code: codes[i])
            }
        }
    }

    func choose(_ place: Place) {
        settings.weatherCity = place.name
        settings.weatherLatitude = place.latitude
        settings.weatherLongitude = place.longitude
        current = nil
        refresh()
    }

    static func search(_ name: String) async -> [Place] {
        let query = name.trimmingCharacters(in: .whitespaces)
        guard query.count >= 2 else { return [] }
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [URLQueryItem(name: "name", value: query), URLQueryItem(name: "count", value: "6"),
                                 URLQueryItem(name: "language", value: "tr"), URLQueryItem(name: "format", value: "json")]
        guard let url = components.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = root["results"] as? [[String: Any]] else { return [] }
        return results.compactMap { r in
            guard let name = r["name"] as? String, let lat = r["latitude"] as? Double, let lon = r["longitude"] as? Double else { return nil }
            let detail = [r["admin1"] as? String, r["country"] as? String].compactMap { $0 }.joined(separator: ", ")
            return Place(name: name, detail: detail, latitude: lat, longitude: lon)
        }
    }

    // MARK: WMO weather codes

    static func symbol(_ code: Int, isDay: Bool = true) -> String {
        switch code {
        case 0: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51, 53, 55: "cloud.drizzle.fill"
        case 56, 57, 66, 67: "cloud.sleet.fill"
        case 61, 63: "cloud.rain.fill"
        case 65: "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: "cloud.snow.fill"
        case 80, 81: isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case 82: "cloud.heavyrain.fill"
        case 95: "cloud.bolt.rain.fill"
        case 96, 99: "cloud.hail.fill"
        default: "cloud.fill"
        }
    }

    static func title(_ code: Int) -> String {
        switch code {
        case 0: "Açık"
        case 1: "Az bulutlu"
        case 2: "Parçalı bulutlu"
        case 3: "Kapalı"
        case 45, 48: "Sisli"
        case 51, 53, 55: "Çiseliyor"
        case 56, 57: "Dondurucu çisenti"
        case 61, 63: "Yağmurlu"
        case 65: "Kuvvetli yağmur"
        case 66, 67: "Dondurucu yağmur"
        case 71, 73: "Karlı"
        case 75: "Yoğun kar"
        case 77: "Kar taneleri"
        case 80, 81: "Sağanak"
        case 82: "Şiddetli sağanak"
        case 85, 86: "Kar sağanağı"
        case 95: "Gök gürültülü"
        case 96, 99: "Dolu"
        default: "—"
        }
    }
}

// MARK: - Views

/// The small "☀︎ 23°" in the expanded island's header; tap for the forecast.
struct WeatherHeaderButton: View {
    let vm: NotchViewModel
    var weather: WeatherService { vm.app.weather }
    var settings: AppSettings { vm.settings }

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { vm.showWeather.toggle() }
        } label: {
            HStack(spacing: 4) {
                if let c = weather.current {
                    Image(systemName: WeatherService.symbol(c.code, isDay: c.isDay))
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 12))
                    Text("\(Int(c.temperature.rounded()))°")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                } else {
                    Image(systemName: "cloud.sun")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 26)
            .background(Capsule().fill(Color.white.opacity(vm.showWeather ? 0.18 : 0)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(weather.current.map { "\(settings.weatherCity): \(WeatherService.title($0.code))" } ?? "Hava durumu")
    }
}

/// Forecast shown in place of the tab content.
struct WeatherCard: View {
    let weather: WeatherService
    let settings: AppSettings
    var openSettings: () -> Void

    var body: some View {
        if let c = weather.current {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(settings.weatherCity.uppercased())
                        .font(.system(size: 10, weight: .bold, design: .rounded)).tracking(0.8)
                        .foregroundStyle(Color.notchSecondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(Int(c.temperature.rounded()))\(weather.unit)")
                            .font(.system(size: 38, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                        Image(systemName: WeatherService.symbol(c.code, isDay: c.isDay))
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 22))
                    }
                    Text(WeatherService.title(c.code)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    Text("Hissedilen \(Int(c.apparent.rounded()))° · %\(Int(c.humidity)) nem · \(Int(c.wind.rounded())) km/s rüzgâr")
                        .font(.system(size: 11)).foregroundStyle(Color.notchSecondary)
                }
                .frame(width: 210, alignment: .leading)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 0) {
                        ForEach(weather.hours.prefix(6)) { hour in
                            VStack(spacing: 4) {
                                Text(hour.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted))))
                                    .font(.system(size: 10, weight: .medium)).foregroundStyle(Color.notchSecondary)
                                Image(systemName: WeatherService.symbol(hour.code))
                                    .symbolRenderingMode(.multicolor).font(.system(size: 14)).frame(height: 18)
                                Text("\(Int(hour.temperature.rounded()))°")
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                                Text(hour.precipitation >= 10 ? "%\(hour.precipitation)" : " ")
                                    .font(.system(size: 9, weight: .medium)).foregroundStyle(Color.portalCyan)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                    HStack(spacing: 0) {
                        ForEach(weather.days.dropFirst().prefix(3)) { day in
                            HStack(spacing: 6) {
                                Text(day.date.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                                    .font(.system(size: 10, weight: .bold)).foregroundStyle(Color.notchSecondary)
                                Image(systemName: WeatherService.symbol(day.code)).symbolRenderingMode(.multicolor).font(.system(size: 12))
                                Text("\(Int(day.high.rounded()))° / \(Int(day.low.rounded()))°")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .environment(\.locale, Locale(identifier: "tr_TR"))
        } else {
            VStack(spacing: 8) {
                Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor).font(.system(size: 26))
                Text(weather.hasPlace ? (weather.errorMessage ?? "Hava durumu yükleniyor…") : "Hava durumu için bir şehir seç")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                if !weather.hasPlace || weather.errorMessage != nil {
                    CapsuleButton(title: weather.hasPlace ? "Tekrar dene" : "Şehir seç", symbol: weather.hasPlace ? "arrow.clockwise" : "magnifyingglass") {
                        weather.hasPlace ? weather.refresh() : openSettings()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

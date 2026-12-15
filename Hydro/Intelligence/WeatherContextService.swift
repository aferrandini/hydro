import Foundation
#if canImport(WeatherKit) && canImport(CoreLocation) && !HYDRO_WIDGET_EXTENSION && !os(watchOS)
import WeatherKit
import CoreLocation
#endif

/// Authorization status for Location + WeatherKit ambient hydration adjustments.
enum WeatherPermissionStatus: String, Codable, Equatable, Sendable {
    case unavailable
    case notDetermined
    case authorized
    case denied

    var localizedLabel: String {
        localizedLabel(locale: nil)
    }

    func localizedLabel(locale: Locale?) -> String {
        switch self {
        case .unavailable:
            return L10n.string("Unavailable", locale: locale)
        case .notDetermined:
            return L10n.string("Not Requested", locale: locale)
        case .authorized:
            return L10n.string("Authorized", locale: locale)
        case .denied:
            return L10n.string("Denied", locale: locale)
        }
    }
}

/// Abstraction over WeatherKit + CoreLocation enabling deterministic testing without live sensors/network.
protocol WeatherClientProtocol: Sendable {
    func currentPermissionStatus() async -> WeatherPermissionStatus
    func requestAuthorizationAndFetchWeather() async throws -> DailyWeatherSnapshot?
    func fetchWeatherIfAuthorized() async throws -> DailyWeatherSnapshot?
}

/// Fallback weather client when WeatherKit/CoreLocation are unavailable on the current target.
struct NoopWeatherClient: WeatherClientProtocol {
    func currentPermissionStatus() async -> WeatherPermissionStatus {
        .unavailable
    }

    func requestAuthorizationAndFetchWeather() async throws -> DailyWeatherSnapshot? {
        nil
    }

    func fetchWeatherIfAuthorized() async throws -> DailyWeatherSnapshot? {
        nil
    }
}

#if canImport(WeatherKit) && canImport(CoreLocation) && !HYDRO_WIDGET_EXTENSION && !os(watchOS)
/// Production `WeatherClientProtocol` backed by `CoreLocation` (`kCLLocationAccuracyKilometer`) and `WeatherKit.WeatherService`.
final class SystemWeatherClient: WeatherClientProtocol, @unchecked Sendable {
    func currentPermissionStatus() async -> WeatherPermissionStatus {
        await MainActor.run {
            LocationPermissionBridge.currentStatus()
        }
    }

    func requestAuthorizationAndFetchWeather() async throws -> DailyWeatherSnapshot? {
        let status = await MainActor.run {
            LocationPermissionBridge.currentStatus()
        }
        if status == .denied || status == .unavailable {
            return nil
        }

        let location = await OneShotLocationFetcher().requestLocation(allowPrompt: true)
        guard let location else { return nil }
        return try await fetchWeather(for: location)
    }

    func fetchWeatherIfAuthorized() async throws -> DailyWeatherSnapshot? {
        let status = await currentPermissionStatus()
        guard status == .authorized else { return nil }

        let location = await OneShotLocationFetcher().requestLocation(allowPrompt: false)
        guard let location else { return nil }
        return try await fetchWeather(for: location)
    }

    private func fetchWeather(for location: CLLocation) async throws -> DailyWeatherSnapshot {
        let weather = try await WeatherService.shared.weather(for: location)
        let currentCelsius = weather.currentWeather.temperature.converted(to: .celsius).value
        let highCelsius = weather.dailyForecast.first?.highTemperature.converted(to: .celsius).value
        let humidityPercent = min(max(weather.currentWeather.humidity * 100.0, 0.0), 100.0)
        let now = Date.now

        return DailyWeatherSnapshot(
            date: now,
            temperatureCelsius: currentCelsius,
            highTemperatureCelsius: highCelsius,
            humidityPercent: humidityPercent,
            conditionSymbolName: weather.currentWeather.symbolName,
            fetchedAt: now
        )
    }
}

@MainActor
private enum LocationPermissionBridge {
    static func currentStatus() -> WeatherPermissionStatus {
        let manager = CLLocationManager()
        return map(manager.authorizationStatus)
    }

    static func map(_ status: CLAuthorizationStatus) -> WeatherPermissionStatus {
        switch status {
        case .authorizedAlways, .authorizedWhenInUse:
            return .authorized
        case .denied, .restricted:
            return .denied
        case .notDetermined:
            return .notDetermined
        @unknown default:
            return .notDetermined
        }
    }
}

@MainActor
private final class OneShotLocationFetcher: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?
    private var hasResumed = false
    private var allowPrompt = false

    func requestLocation(allowPrompt: Bool) async -> CLLocation? {
        self.allowPrompt = allowPrompt
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer

        let status = LocationPermissionBridge.map(manager.authorizationStatus)
        if status == .denied || status == .unavailable {
            return nil
        }

        if status == .authorized,
           let cached = manager.location,
           Date.now.timeIntervalSince(cached.timestamp) < 1800 {
            return cached
        }

        return await withCheckedContinuation { continuation in
            self.continuation = continuation

            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(8))
                self?.finish(with: self?.manager.location)
            }

            if status == .notDetermined {
                if allowPrompt {
                    manager.requestWhenInUseAuthorization()
                } else {
                    finish(with: nil)
                }
            } else {
                manager.requestLocation()
            }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let authStatus = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self, !self.hasResumed else { return }
            let mapped = LocationPermissionBridge.map(authStatus)
            switch mapped {
            case .authorized:
                self.manager.requestLocation()
            case .denied, .unavailable:
                self.finish(with: nil)
            case .notDetermined:
                break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let latest = locations.last
        Task { @MainActor [weak self] in
            self?.finish(with: latest)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let fallbackLocation = manager.location
        Task { @MainActor [weak self] in
            self?.finish(with: fallbackLocation)
        }
    }

    private func finish(with location: CLLocation?) {
        guard !hasResumed else { return }
        hasResumed = true
        manager.delegate = nil
        continuation?.resume(returning: location)
        continuation = nil
    }
}
#endif

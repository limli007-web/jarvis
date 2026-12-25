import CoreLocation
import Foundation

/// 天氣地點：預設用目前定位，也可以固定某個縣市。
enum WeatherPlace {
    static let key = "weatherPlace"
    static let current = "目前位置"
    private static let lastKey = "lastWeatherPlace"

    static var usesLocation: Bool {
        (UserDefaults.standard.string(forKey: key) ?? current) == current
    }

    static var isUndecided: Bool { CLLocationManager().authorizationStatus == .notDetermined }

    static var lastKnown: City {
        usesLocation ? last ?? City.all[0] : City.named(UserDefaults.standard.string(forKey: key) ?? "")
    }

    static var isDenied: Bool {
        [.denied, .restricted].contains(CLLocationManager().authorizationStatus)
    }

    /// 定位失敗時用上一次的地點，再不行才用台北；名稱會一起唸出來，所以聽得出是哪裡。
    static func resolve() async -> City {
        guard usesLocation else {
            return City.named(UserDefaults.standard.string(forKey: key) ?? "")
        }
        guard let location = await locate() else { return last ?? City.all[0] }
        return await remember(location)
    }

    /// 三小時內的上次位置；再舊就不能說是「附近」。
    static var recentLocation: CLLocation? {
        guard let last, let time = UserDefaults.standard.object(forKey: lastKey + "Time") as? Date, time.timeIntervalSinceNow > -3 * 3600 else { return nil }
        return CLLocation(latitude: last.latitude, longitude: last.longitude)
    }

    static func remember(_ location: CLLocation) async -> City {
        // 只保留約 1 公里的精度，天氣夠用，也不把精確位置送出去。
        func coarse(_ value: Double) -> Double { (value * 100).rounded() / 100 }
        let latitude = coarse(location.coordinate.latitude), longitude = coarse(location.coordinate.longitude)
        // 還在同一格就沿用上次的縣市，不用再連網查一次。
        if let last, last.latitude == latitude, last.longitude == longitude, last.name != "你這裡" {
            UserDefaults.standard.set(Date(), forKey: lastKey + "Time")
            return last
        }
        let place = City(name: await name(latitude: latitude, longitude: longitude) ?? "你這裡",
                         latitude: latitude, longitude: longitude)
        UserDefaults.standard.set([place.name, "\(latitude)", "\(longitude)"], forKey: lastKey)
        UserDefaults.standard.set(Date(), forKey: lastKey + "Time")
        return place
    }

    /// 首次開啟時先詢問權限，不要等到早上播報才跳出來。
    static func askPermissionIfNeeded() async {
        guard usesLocation, CLLocationManager().authorizationStatus == .notDetermined else { return }
        _ = await locate(timeout: 30)
    }

    private static var last: City? {
        guard let saved = UserDefaults.standard.stringArray(forKey: lastKey), saved.count == 3,
              let latitude = Double(saved[1]), let longitude = Double(saved[2]) else { return nil }
        return City(name: saved[0], latitude: latitude, longitude: longitude)
    }

    static func locate(timeout: Double = 6) async -> CLLocation? {
        await withTaskGroup(of: CLLocation?.self) { group in
            group.addTask {
                let session = CLServiceSession(authorization: .whenInUse)
                defer { session.invalidate() }
                do {
                    for try await update in CLLocationUpdate.liveUpdates() {
                        if let location = update.location { return location }
                        if update.authorizationDenied || update.authorizationDeniedGlobally
                            || update.authorizationRestricted { return nil }
                    }
                } catch {}
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(timeout))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private static func name(latitude: Double, longitude: Double) async -> String? {
        let marks = try? await CLGeocoder().reverseGeocodeLocation(
            CLLocation(latitude: latitude, longitude: longitude), preferredLocale: Locale(identifier: "zh_TW"))
        guard let mark = marks?.first else { return nil }
        return mark.subAdministrativeArea ?? mark.locality ?? mark.administrativeArea
    }
}

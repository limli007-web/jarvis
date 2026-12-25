import CoreLocation
import Foundation
import Observation
import UIKit
import UserNotifications

/// 檢查附近有沒有重大事故；同一起只提醒一次。
@MainActor
@Observable
final class HazardService: NSObject {
    static let shared = HazardService()
    static let enabledKey = "nearbyHazardAlertsOn"
    private static let sentKey = "sentHazards"

    static var isOn: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    private static let lastKey = "lastHazardCheck"
    private static let fence = "travel"

    /// 存起來，被 iOS 重新喚醒後才知道離上次檢查多遠、多久。
    static var lastCheck: (time: Date, location: CLLocation)? {
        guard let saved = UserDefaults.standard.array(forKey: lastKey) as? [Double], saved.count == 3 else { return nil }
        return (Date(timeIntervalSince1970: saved[0]), CLLocation(latitude: saved[1], longitude: saved[2]))
    }

    private(set) var canFollow = false
    /// 最近兩次檢查之間移動了多遠，用來決定下次多久再查。
    @ObservationIgnored private(set) var lastMove: Double?

    private(set) var hazards: [Hazard] = []
    private(set) var checkedAt: Date?
    private(set) var here: CLLocation?
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var isChecking = false
    @ObservationIgnored private var addresses: [String: CLLocation] = [:]

    private override init() {
        super.init()
        manager.delegate = self
        updateMonitoring()
    }

    /// 省電：離開 1.5 公里的圍欄才喚醒。積極：移動約 500 公尺就喚醒。兩者都不持續開 GPS。
    func updateMonitoring() {
        canFollow = manager.authorizationStatus == .authorizedAlways
        trace("mode \(BackgroundMode.current.rawValue) follow \(canFollow) regions \(CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self))")
        let mode = Self.isOn && canFollow ? BackgroundMode.current : .off
        if mode == .active { manager.startMonitoringSignificantLocationChanges() } else { manager.stopMonitoringSignificantLocationChanges() }
        if mode == .saver {
            if !manager.monitoredRegions.contains(where: { $0.identifier == Self.fence }),
               let center = freshLocation ?? Self.lastCheck?.location { placeFence(around: center) }
        } else {
            for region in manager.monitoredRegions { manager.stopMonitoring(for: region) }
        }
    }

    private func placeFence(around location: CLLocation) {
        guard Self.isOn, canFollow, BackgroundMode.current == .saver else { return }
        let region = CLCircularRegion(center: location.coordinate, radius: 1500, identifier: Self.fence)
        region.notifyOnEntry = false
        manager.startMonitoring(for: region)
        trace("place \(location.coordinate.latitude),\(location.coordinate.longitude) count \(manager.monitoredRegions.count)")
    }

    /// 系統手上兩分鐘內的位置就直接用，不再啟動定位。
    private var freshLocation: CLLocation? {
        guard let location = manager.location, location.timestamp.timeIntervalSinceNow > -120,
              (0...1000).contains(location.horizontalAccuracy) else { return nil }
        return location
    }

    func askToFollow() { manager.requestAlwaysAuthorization() }

    /// app 開著時才能即時定位；背景只在授權「永遠」時定位，否則用三小時內的上次位置。
    func check(inBackground: Bool) async {
        guard Self.isOn else { hazards = []; return }
        var live = !inBackground || canFollow ? freshLocation : nil
        if live == nil, !inBackground || canFollow { live = await WeatherPlace.locate() }
        if let live {
            await check(at: live, isLive: true)
        } else if inBackground, let last = WeatherPlace.recentLocation {
            await check(at: last, isLive: false)
        }
    }

    func check(at location: CLLocation, isLive: Bool) async {
        guard Self.isOn, !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        let now = Date()
        lastMove = Self.lastCheck.map { location.distance(from: $0.location) }
        UserDefaults.standard.set([now.timeIntervalSince1970, location.coordinate.latitude, location.coordinate.longitude], forKey: Self.lastKey)
        placeFence(around: location)
        let county = County.find(in: await WeatherPlace.remember(location).name)
        async let roads = IncidentClient.roadEvents()
        let list = county == nil ? [] : await IncidentClient.dispatches(county!).0

        var found: [Hazard] = []
        var area: String?
        for item in list.filter({ HazardRule.isMajor($0, now: now) }).prefix(8) {
            let address = County.find(in: item.place) == nil ? (county ?? "") + item.place : item.place
            if addresses[address] == nil { addresses[address] = await NearbyClient.locate(address: address, near: location.coordinate) }
            var shared: String?
            if addresses[address] == nil {
                if area == nil { area = await NearbyClient.area(at: location) }
                guard let district = HazardRule.district(in: address), area!.contains(district) else { continue }
                shared = district
            }
            let spot = addresses[address] ?? location
            guard spot.distance(from: location) <= HazardRule.fireRadius else { continue }
            found.append(Hazard(id: item.id, what: item.detail.isEmpty ? item.type : "\(item.type)（\(item.detail)）", place: address, time: item.time,
                                latitude: spot.coordinate.latitude, longitude: spot.coordinate.longitude, source: "\(county ?? "")消防局", sharedDistrict: shared))
        }
        for event in (await roads ?? []) where HazardRule.isMajor(event, now: now) {
            guard let distance = event.distance(from: location.coordinate), distance <= HazardRule.roadRadius,
                  let x = event.x1.flatMap(Double.init), let y = event.y1.flatMap(Double.init), let time = event.time else { continue }
            let name = [event.areaNm, event.road].compactMap { $0 }.filter { !$0.isEmpty }.joined()
            found.append(Hazard(id: "road-\(event.UID)", what: "交通事故：\((event.comment ?? "").prefix(50))", place: name.isEmpty ? "附近道路" : name, time: time,
                                latitude: y, longitude: x, source: "警廣"))
        }
        here = location
        hazards = found.sorted { $0.location.distance(from: location) < $1.location.distance(from: location) }
        checkedAt = now
        await notify(from: location, isLive: isLive, now: now)
    }

    private func notify(from location: CLLocation, isLive: Bool, now: Date) async {
        var sent = (UserDefaults.standard.dictionary(forKey: Self.sentKey) as? [String: Double] ?? [:])
            .filter { now.timeIntervalSince1970 - $0.value < 86400 }
        let fresh = hazards.filter { sent[$0.id] == nil }.prefix(2)
        for hazard in fresh {
            sent[hazard.id] = now.timeIntervalSince1970
            let content = UNMutableNotificationContent()
            content.title = "附近有重大事故，請避開"
            content.body = hazard.message(from: location, isLive: isLive)
            content.sound = .default
            content.userInfo = ["incident": "\(hazard.place)\(hazard.what)"]
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "hazard-\(hazard.id)", content: content, trigger: nil))
        }
        UserDefaults.standard.set(sent, forKey: Self.sentKey)
        if let first = fresh.first, UIApplication.shared.applicationState == .active { Butler.shared.enqueue(first.message(from: location, isLive: isLive)) }
    }

    /// 目的地 800 公尺內有事故時，導航前先說。
    func warning(near spot: CLLocationCoordinate2D) -> Hazard? {
        let target = CLLocation(latitude: spot.latitude, longitude: spot.longitude)
        return hazards.first { $0.sharedDistrict == nil && $0.location.distance(from: target) < 800 }
    }

    #if DEBUG
    func showSample() {
        here = CLLocation(latitude: 24.1477, longitude: 120.6736)
        hazards = [Hazard(id: "sample", what: "火災（工廠）", place: "台中市中區自由路", time: Date(), latitude: 24.1440, longitude: 120.6830, source: "台中市消防局")]
    }
    #endif
}

extension HazardService: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last, abs(location.timestamp.timeIntervalSinceNow) < 600 else { return }
        Task { @MainActor in await self.wake(at: location) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        Task { @MainActor in
            self.trace("exit fresh \(self.freshLocation != nil) state \(UIApplication.shared.applicationState.rawValue)")
            if let here = self.freshLocation {
                await self.wake(at: here)
            } else {
                // 只要一次、百米精度就好；結果會回到上面的 didUpdateLocations。
                let task = UIApplication.shared.beginBackgroundTask()
                self.manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
                self.manager.requestLocation()
                try? await Task.sleep(for: .seconds(15))
                UIApplication.shared.endBackgroundTask(task)
            }
        }
    }

    /// 被喚醒後時間很短，先跟系統要一點時間查完。app 開著時由畫面自己定時檢查。
    private func wake(at location: CLLocation) async {
        placeFence(around: location)
        guard UIApplication.shared.applicationState != .active else { return }
        let task = UIApplication.shared.beginBackgroundTask()
        await BackgroundRunner.shared.run("移動", at: location)
        UIApplication.shared.endBackgroundTask(task)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.trace("location error \(error)") }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {
        Task { @MainActor in self.trace("fence error \(error)") }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didStartMonitoringFor region: CLRegion) {
        manager.requestState(for: region)
        Task { @MainActor in self.trace("fence started") }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didDetermineState state: CLRegionState, for region: CLRegion) {
        Task { @MainActor in self.trace("fence state \(state.rawValue)") }
    }

    /// 只在測試版留下圍欄的細節。
    private func trace(_ text: String) {
        #if DEBUG
        let file = URL.applicationSupportDirectory.appending(path: "trace.txt")
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try? (old + "\(Int(Date().timeIntervalSince1970) % 100000) \(text); ").write(to: file, atomically: true, encoding: .utf8)
        #endif
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.updateMonitoring() }
    }
}

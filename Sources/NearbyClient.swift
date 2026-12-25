import CoreLocation
import Foundation
import MapKit

/// 用 iPhone 內建的 Apple 地圖資料搜尋，不需要帳號或金鑰。
enum NearbyClient {
    static func search(_ words: String, around center: CLLocationCoordinate2D) async -> [Place]? {
        let kind = PlaceKind.all.first { $0.name == words }
        var items: [MKMapItem] = []
        var worked = false
        if let kind, !kind.categories.isEmpty || kind == .buildings {
            let request = MKLocalPointsOfInterestRequest(center: center, radius: kind == .buildings ? 800 : 1500)
            if !kind.categories.isEmpty { request.pointOfInterestFilter = MKPointOfInterestFilter(including: kind.categories) }
            if let found = try? await MKLocalSearch(request: request).start() { items = found.mapItems; worked = true }
        }
        if items.isEmpty {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = kind == .buildings ? "大樓" : words
            request.region = MKCoordinateRegion(center: center, latitudinalMeters: 3000, longitudinalMeters: 3000)
            request.regionPriority = .required
            do { items = try await MKLocalSearch(request: request).start().mapItems; worked = true } catch let error as MKError where error.code == .placemarkNotFound {
                worked = true
            } catch {}
        }
        guard worked else { return nil }
        let here = CLLocation(latitude: center.latitude, longitude: center.longitude)
        return Array(items.map { item in
            Place(name: item.name ?? "未命名地點", address: item.address?.shortAddress ?? item.address?.fullAddress ?? "",
                  latitude: item.location.coordinate.latitude, longitude: item.location.coordinate.longitude,
                  distance: item.location.distance(from: here), phone: item.phoneNumber)
        }.filter { $0.distance <= 5000 && !County.names.contains(County.normalize($0.name)) }.sorted { $0.distance < $1.distance }.prefix(15))
    }

    /// 消防局只公開到路名，用使用者附近的範圍搜尋；路名和行政區都對上才算。
    static func locate(address: String, near center: CLLocationCoordinate2D) async -> CLLocation? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = address
        request.resultTypes = [.address, .pointOfInterest]
        request.region = MKCoordinateRegion(center: center, latitudinalMeters: 12000, longitudinalMeters: 12000)
        guard let items = try? await MKLocalSearch(request: request).start().mapItems else { return nil }
        return items.first { HazardRule.isPrecise($0.address?.fullAddress ?? "", for: address) }?.location
    }

    /// 目前所在的行政區描述，用來判斷是否同一區。
    static func area(at location: CLLocation) async -> String {
        guard let request = MKReverseGeocodingRequest(location: location) else { return "" }
        request.preferredLocale = Locale(identifier: "zh_TW")
        guard let item = try? await request.mapItems.first else { return "" }
        return County.normalize(item.address?.fullAddress ?? "")
    }
}

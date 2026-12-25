import MapKit
import SwiftUI

struct NearbyRequest: Identifiable {
    let id = UUID()
    var words = "咖啡廳"
}

struct NearbyView: View {
    let request: NearbyRequest

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage(MapApp.key) private var app = MapApp.apple
    @State private var words = ""
    @State private var typed = ""
    @State private var places: [Place] = []
    @State private var here: CLLocationCoordinate2D?
    @State private var problem = ""
    @State private var isLoading = false
    @State private var camera = MapCameraPosition.automatic
    @State private var hazards = HazardService.shared

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(PlaceKind.all, id: \.name) { kind in
                                Button(kind.name) { search(kind.name) }
                                    .buttonStyle(.bordered)
                                    .tint(kind.name == words ? .accentColor : .secondary)
                            }
                        }
                    }
                    TextField("或輸入店名、類型", text: $typed).submitLabel(.search).onSubmit { if !typed.isEmpty { search(typed) } }
                    Picker("導航使用", selection: $app) { ForEach(MapApp.allCases) { Text($0.rawValue).tag($0) } }
                }

                if !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.secondary) }
                if isLoading { ProgressView("正在搜尋\(words)").frame(maxWidth: .infinity) }

                if !places.isEmpty {
                    Map(position: $camera) {
                        UserAnnotation()
                        ForEach(places) { Marker($0.name, coordinate: $0.coordinate).tint(.accentColor) }
                        ForEach(hazards.hazards) { Marker($0.what, systemImage: "exclamationmark.triangle.fill", coordinate: $0.location.coordinate).tint(.red) }
                    }
                    .frame(height: 230)
                    .listRowInsets(EdgeInsets())

                    Section {
                        ForEach(places) { row($0) }
                    } header: {
                        Text("由近到遠")
                    } footer: {
                        Text("直線距離，資料來自 Apple 地圖。這裡沒有評價、營業時間和剩餘車位，請按「Google 地圖」查看。")
                    }
                }
                if !words.isEmpty, !isLoading {
                    Button("在 Google 地圖搜尋「\(words)」", systemImage: "arrow.up.right.square") { openURL(MapApp.google.search(words + " 附近")) }
                }
            }
            .navigationTitle("找附近地點")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { dismiss() } }
        }
        .task { search(request.words, speak: true) }
    }

    private func row(_ place: Place) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(place.name).font(.headline)
                Spacer()
                Text(DistanceText.format(place.distance)).foregroundStyle(.secondary)
            }
            if !place.address.isEmpty { Text(place.address).font(.subheadline).foregroundStyle(.secondary) }
            if let hazard = hazards.warning(near: place.coordinate) {
                Label("旁邊有\(hazard.what)，建議避開", systemImage: "exclamationmark.triangle.fill").font(.subheadline).foregroundStyle(.red)
            }
            HStack(spacing: 18) {
                Button("導航") { openURL(app.directions(to: "\(place.latitude),\(place.longitude)")) }
                Button("Google 地圖") { openURL(MapApp.google.search("\(place.name) \(place.address)")) }
                if let phone = place.phone, let url = URL(string: "tel:\(phone.filter { "0123456789+".contains($0) })") { Button("電話") { openURL(url) } }
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 2)
    }

    private func search(_ query: String, speak: Bool = false) {
        guard !isLoading else { return }
        words = query
        problem = ""
        places = []
        isLoading = true
        Task {
            defer { isLoading = false }
            if here == nil { here = await WeatherPlace.locate()?.coordinate }
            guard let here else {
                problem = WeatherPlace.isDenied ? "定位沒有開啟，請到「設定 → 授權與連接」開啟。" : "現在抓不到位置，請稍後再試。"
                return
            }
            guard let found = await NearbyClient.search(query, around: here) else {
                problem = "暫時連不上地圖資料，可以改用下面的 Google 地圖搜尋。"
                return
            }
            places = found
            camera = .automatic
            if found.isEmpty { problem = "Apple 地圖在附近 5 公里內找不到\(query)，可以改用 Google 地圖搜尋。" }
            if speak, let first = found.first {
                Butler.shared.say("最近的是\(first.name)，直線距離約 \(DistanceText.format(first.distance))。")
            }
        }
    }
}

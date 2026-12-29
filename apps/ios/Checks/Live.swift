import Foundation

// Separately built macOS probe. Never use device location or a persistent ID.
@main struct LiveCheck {
    static func main() async {
        do {
            let file = URL(fileURLWithPath:"App/Channels.json")
            let configuration: Configuration
            if FileManager.default.fileExists(atPath:file.path) {
                configuration = try JSONDecoder().decode(Configuration.self, from:Data(contentsOf:file))
            } else {
                configuration = .standard
            }
            let id = "browser_" + String(UUID().uuidString.lowercased().prefix(8))
            let source = Source(config:configuration, point:nil, anonymous:id)
            let cities = try await source.cities()
            guard let city = cities.first(where: { ["天津","天津市"].contains($0.name) }) else {
                throw TransitError.service("未找到天津")
            }
            let lines = try await source.lines(city)
            guard let line = Line.search("38", in:lines).first ?? lines.first else {
                throw TransitError.service("天津线路表为空")
            }
            print("天津线路数 \(lines.count)，检查 \(line.name)")
            var trip = Trip(city:city, line:line)
            let route = try await source.route(trip)
            trip.stop = route.stops[route.stops.count / 2]
            print("站数 \(route.stops.count)")
            let vehicles = try await source.buses(trip)
            print("车辆接口响应成功，返回 \(vehicles.count) 辆")
            if vehicles.isEmpty { print("::warning::本次未返回车辆，无法验证实时位置") }
        } catch {
            print("::warning::天津在线检查失败，\(error.localizedDescription)")
            exit(1)
        }
    }
}

import Foundation

struct Point {
    let lat: Double
    let lng: Double
}

struct Profile: Codable {
    let s, v, vc, src: String
}
struct Configuration: Codable {
    let app, web, city, directory: Profile
    // Protocol profiles from the interoperability specification. No user data.
    static let standard = Configuration(
        app: Profile(s:"android", v:"7.6.8", vc:"436", src:"android"),
        web: Profile(s:"h5", v:"9.1.2", vc:"1", src:"wechat_shaoguan"),
        city: Profile(s:"android", v:"3.80.0", vc:"", src:"webapp_default"),
        directory: Profile(s:"android", v:"7.6.8", vc:"436", src:"webapp_default")
    )

    static var installed: Configuration? {
        #if TRANSIT_DEMO
        return nil
        #else
        if ProcessInfo.processInfo.arguments.contains("-TransitDemo") { return nil }
        guard let url = Bundle.main.url(forResource: "Channels", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return standard }
        return (try? JSONDecoder().decode(Configuration.self, from: data)) ?? standard
        #endif
    }
}

struct Source {
    let config: Configuration?
    let point: Point?
    let anonymous: String
    var demo: Bool { config == nil }
    var namespace: String { demo ? "sample" : "online" }
    static let example = City(id: "demo", name: "天津", spelling: "tianjin", hot: true)
    static let names = ["天津站","解放桥","和平路","滨江道","西开教堂","鞍山道","海光寺"]
    static let lines = ["38路","138路","38快","8路","600路"].enumerated().flatMap { index, name in
        [0,1].map { d in
            Line(code: "sample-\(index)-\(d)", name: name, from: names[d == 0 ? 0 : 6],
                 to: names[d == 0 ? 6 : 0], direction: d)
        }
    }

    private func request(_ path: String, _ channel: Profile?, _ extra: [String:String] = [:],
                         city: City? = nil, directory: Bool = false) async throws -> Record {
        guard let channel else { throw TransitError.unavailable }
        var params = ["s":channel.s, "v":channel.v, "vc":channel.vc, "src":channel.src]
        if let city {
            params["cityId"] = city.id
            params["sign"] = "1"
            params["userId"] = anonymous
            params["h5Id"] = anonymous
        }
        if let point {
            params["lat"] = String(point.lat)
            params["lng"] = String(point.lng)
            params["gpstype"] = "wgs"
            if city != nil {
                params["geo_lat"] = params["lat"]
                params["geo_lng"] = params["lng"]
            }
        }
        params.merge(extra) { _, new in new }
        let base = directory ? "https://api.chelaile.net.cn" : "https://web.chelaile.net.cn"
        var components = URLComponents(string: base + path)
        components?.queryItems = params.filter { !$0.value.isEmpty }.map { URLQueryItem(name: $0.key, value: $0.value) }
        if let query = components?.percentEncodedQuery {
            components?.percentEncodedQuery = query.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = components?.url else { throw TransitError.format }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue(base + "/", forHTTPHeaderField: "Referer")
        request.setValue("Transit/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw TransitError.format }
        guard http.statusCode == 200 else {
            if http.statusCode == 429 {
                throw Limited(seconds: max(60, Int(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60))
            }
            throw TransitError.service("HTTP \(http.statusCode)")
        }
        return try Record.unpack(data)
    }

    func cities() async throws -> [City] {
        if demo { return [Self.example] }
        var found = [String:City]()
        for primary in [true,false] {
            do {
                let data = try await request(primary ? "/goocity/city/moreCities" : "/cdatasource/citylist",
                                             primary ? config?.directory : config?.city,
                                             primary ? [:] : ["type":"all"], directory: primary)
                for row in data.rows(primary ? "cities" : "allRealtimeCity") {
                    let id = row.text("cityId"), name = row.text("cityName")
                    if !id.isEmpty && !name.isEmpty && found[id] == nil {
                        found[id] = City(id: id, name: name, spelling: row.text("pinyin"), hot: primary && row.number("hot") == 1)
                    }
                }
            } catch {
                try Task.checkCancellation()
                if !primary && found.isEmpty { throw error }
            }
        }
        guard !found.isEmpty else { throw TransitError.format }
        return found.values.sorted { $0.hot == $1.hot ? $0.name < $1.name : $0.hot }
    }

    func locate() async throws -> String {
        let data = try await request("/cdatasource/citylist", config?.city, ["type":"gpsRealtimeCity"])
        return data["gpsRealtimeCity"].text("cityName")
    }

    func lines(_ city: City) async throws -> [Line] {
        if demo { return Self.lines }
        let data = try await request("/api/bus/cityLineList", config?.app, city: city)
        if data.fields["noData"] != nil { return [] }
        return try data["allLines"].list("all", Line.read)
    }

    func nearby(_ city: City) async throws -> [Board] {
        if demo {
            return [1,4].map { n in
                let stop = Stop(id: n+1, name: Self.names[n])
                let rows = Self.lines.filter { $0.direction == 0 }.prefix(n == 1 ? 3 : 2).enumerated().map { index, line in
                    (Trip(city: city, line: line, stop: stop), ["即将到站","2 站 · 5 分钟","约 12 分钟/班"][index])
                }
                return Board(name: stop.name, metres: n*130, rows: rows)
            }
        }
        guard point != nil else { return [] }
        let data = try await request("/api/bus/stop!nearlines.action", config?.app, ["cityState":"2"], city: city)
        let boards: [Board] = try data.list("nearLines") { group in
            let rows = group.rows("lines").compactMap { row -> (Trip,String)? in
                guard let line = Line.read(row["line"]) else { return nil }
                let stop = Stop.read(row["targetStation"]) ?? Stop.read(group["targetStation"])
                return (Trip(city: city, line: line, stop: stop), row.prediction())
            }
            guard !rows.isEmpty else { return nil }
            return Board(name: group.text("sn"), metres: group.number("distance"), rows: rows)
        }
        return boards.sorted { ($0.metres ?? Int.max) < ($1.metres ?? Int.max) }
    }

    func route(_ trip: Trip) async throws -> Route {
        if demo {
            let names = trip.line.direction == 0 ? Self.names : Array(Self.names.reversed())
            return Route(stops: names.enumerated().map { Stop(id: $0.offset+1, name: $0.element) },
                         info: ["06:00 – 22:30","2 元"])
        }
        let data = try await request("/api/bus/line!lineRoute.action", config?.app,
                                     ["lineId":trip.line.code], city: trip.city)
        let line = data["line"]
        let stops = try data.list("stations", Stop.read).sorted { $0.id < $1.id }
        guard !stops.isEmpty, Set(stops.map(\.id)).count == stops.count else { throw TransitError.format }
        let times = [line.text("firstTime"), line.text("lastTime")].filter { !$0.isEmpty }.joined(separator: " – ")
        return Route(stops: stops, info: [times,line.text("price"),line.text("desc")].filter { !$0.isEmpty })
    }

    private func params(_ trip: Trip) -> [String:String] {
        ["lineId":trip.line.code, "lineName":trip.line.name, "direction":String(trip.line.direction),
         "targetOrder":String(trip.stop?.id ?? 0)]
    }
    func buses(_ trip: Trip) async throws -> [Int] {
        if demo { return [2,5] }
        let data = try await request("/api/bus/line!timeTable.action", config?.app, params(trip), city: trip.city)
        return try data.list("buses") { row -> Int? in
            guard let n = row.number("order"), n > 0 else { return nil }
            return n
        }
    }
    func schedule(_ trip: Trip) async throws -> [Schedule] {
        if demo {
            return [Schedule(title:"上午 · 示例", times:["06:00","06:15","06:30","06:45","07:00"]),
                    Schedule(title:"晚间 · 示例", times:["21:30","21:50","22:10","22:30"])]
        }
        let data = try await request("/api/bus/line!depTimeTable.action", config?.web, params(trip), city: trip.city)
        var groups: [Schedule] = try data.list("timetable") { row in
            let title = ["fTime","eTime","depIntervalTips","forecastDesc"].map { row.text($0) }.filter { !$0.isEmpty }
            return Schedule(title: title.joined(separator: "  "), times: row.fields["times"] as? [String] ?? [])
        }
        let tips = ["timeTip","tip","depTips"].map { data.text($0) }.filter { !$0.isEmpty }
        if !tips.isEmpty { groups.append(Schedule(title: tips.joined(separator: " · "), times: [])) }
        return groups
    }
}

struct Limited: LocalizedError {
    var seconds: Int
    var errorDescription: String? { "请求过于频繁，请稍后刷新" }
}

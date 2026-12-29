import SwiftUI
import SwiftData
import CoreLocation

@Model final class Saved {
    @Attribute(.unique) var key: String
    var value: Data
    init(_ trip: Trip, namespace: String) {
        key = namespace + ":" + trip.id
        value = (try? JSONEncoder().encode(trip)) ?? Data()
    }
    var trip: Trip? { try? JSONDecoder().decode(Trip.self, from: value) }
}

actor Catalog {
    static let shared = Catalog()
    private var pending = [String: Task<[Line], Error>]()
    private var folder: URL { URL.cachesDirectory.appending(path: "TransitCatalog") }
    private func file(_ key: String) -> URL {
        folder.appending(path: Data(key.utf8).map { String(format:"%02x", $0) }.joined())
    }
    func cached(_ key: String) -> ([Line],Bool)? {
        let url = file(key)
        guard let data = try? Data(contentsOf: url),
              let lines = try? JSONDecoder().decode([Line].self, from: data),
              let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return nil }
        return (lines, Date().timeIntervalSince(date) < 86400)
    }
    func load(_ source: Source, _ city: City) async throws -> [Line] {
        let key = source.namespace + city.id
        if let (lines, fresh) = cached(key), fresh { return lines }
        if let task = pending[key] { return try await task.value }
        let task = Task { try await source.lines(city) }
        pending[key] = task
        defer { pending[key] = nil }
        let result = try await task.value
        try Task.checkCancellation()
        if !result.isEmpty {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? JSONEncoder().encode(result).write(to: file(key), options: .atomic)
        }
        return result
    }
    func clear() {
        pending.values.forEach { $0.cancel() }
        try? FileManager.default.removeItem(at: folder)
    }
}

@MainActor final class Store: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    @Published var city: City?
    @Published var cities = [City]()
    @Published var point: Point?
    @Published var locating = false
    @Published var note = ""
    @Published var chooser = false
    @Published var approximate = false
    @Published var generation = UUID()
    let config = Configuration.installed
    private let manager = CLLocationManager()
    private var tracking: Task<Void,Never>?
    private var timeout: Task<Void,Never>?
    private let defaults = UserDefaults.standard
    private var anonymous: String {
        if let id = defaults.string(forKey: "anonymous") { return id }
        let id = "browser_" + String((0..<8).map { _ in "abcdefghijklmnopqrstuvwxyz0123456789".randomElement()! })
        defaults.set(id, forKey:"anonymous")
        return id
    }
    var source: Source { Source(config: config, point: nil, anonymous: anonymous) }
    var local: Source { Source(config: config, point: point, anonymous: anonymous) }
    override init() {
        super.init()
        if config == nil {
            city = Source.example
            cities = [Source.example]
        } else {
            if let data = defaults.data(forKey:"city") { city = try? JSONDecoder().decode(City.self, from:data) }
            if let data = defaults.data(forKey:"cities") { cities = (try? JSONDecoder().decode([City].self, from:data)) ?? [] }
            manager.delegate = self
        }
    }
    func reset() {
        stop()
        for key in ["anonymous","cities","city"] { defaults.removeObject(forKey:key) }
        city = config == nil ? Source.example : nil
        cities = config == nil ? [Source.example] : []
        point = nil
        note = ""
        generation = UUID()
    }
    func directory() async {
        do {
            let result = try await source.cities()
            try Task.checkCancellation()
            cities = result
            if config != nil { defaults.set(try? JSONEncoder().encode(result), forKey:"cities") }
        } catch { if !Task.isCancelled { note = error.localizedDescription } }
    }
    func select(_ selected: City, at location: Point? = nil) {
        stop()
        city = selected
        point = location
        note = ""
        generation = UUID()
        if config != nil { defaults.set(try? JSONEncoder().encode(selected), forKey:"city") }
        chooser = false
    }
    func stop() {
        tracking?.cancel()
        timeout?.cancel()
        locating = false
    }
    func locate() {
        guard config != nil else { return }
        stop()
        locating = true
        note = ""
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            manager.requestLocation()
            timeout = Task {
                try? await Task.sleep(for: .seconds(12))
                guard !Task.isCancelled else { return }
                stop()
                note = "定位超时，请重试或手动选城"
            }
        default: stop(); note = "无法定位，请在系统设置中允许访问位置"
        }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted {
            stop()
            point = nil
            generation = UUID()
            note = "位置访问受限，可手动选城"
        } else if locating && manager.authorizationStatus != .notDetermined { locate() }
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard locating else { return }
        stop()
        note = "无法获取位置，请重试"
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard locating, let fix = locations.last else { return }
        timeout?.cancel()
        approximate = manager.accuracyAuthorization == .reducedAccuracy
        let p = Point(lat: fix.coordinate.latitude, lng: fix.coordinate.longitude)
        tracking = Task {
            do {
                if cities.isEmpty { await directory() }
                try Task.checkCancellation()
                let name = try await Source(config: config, point: p, anonymous: anonymous).locate()
                try Task.checkCancellation()
                let exact = cities.filter { $0.name == name }
                let matches = exact.isEmpty ? cities.filter {
                    $0.name + "市" == name || $0.name == name + "市"
                } : exact
                guard matches.count == 1, let match = matches.first else {
                    locating = false
                    note = "无法匹配城市，请手动选择"
                    chooser = true
                    return
                }
                select(match, at: p)
            } catch {
                if !Task.isCancelled { locating = false; note = error.localizedDescription }
            }
        }
    }
}

@MainActor func poll(interval: Int, run: () async throws -> Void, fail: (String) -> Void) async {
    var failures = 0
    while !Task.isCancelled {
        var delay = interval
        do {
            try await run()
            failures = 0
        } catch {
            guard !Task.isCancelled else { return }
            fail(error.localizedDescription)
            if case TransitError.service = error { return }
            failures += 1
            delay = (error as? Limited)?.seconds ?? (failures == 1 ? 30 : 60)
        }
        do { try await Task.sleep(for: .seconds(min(delay, 86400))) } catch { return }
    }
}

import Foundation

enum TransitError: LocalizedError {
    case format, unavailable, service(String)
    var errorDescription: String? {
        switch self {
        case .format: return "无法识别公交数据"
        case .unavailable: return "数据源尚未配置"
        case .service(let reason): return reason
        }
    }
}

struct Record {
    let fields: [String: Any]
    init(_ value: Any?) { fields = value as? [String: Any] ?? [:] }
    subscript(key: String) -> Record { Record(fields[key]) }
    func rows(_ key: String) -> [Record] { (fields[key] as? [Any] ?? []).map { Record($0) } }
    func text(_ keys: String...) -> String {
        for key in keys {
            if let s = fields[key] as? String, !s.isEmpty { return s }
            if let number = fields[key] as? NSNumber { return number.stringValue }
        }
        return ""
    }
    func number(_ key: String) -> Int? { Int(text(key)) }
    static func unpack(_ data: Data) throws -> Record {
        var raw = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.hasPrefix("**YGKJ") { raw.removeFirst(6) }
        if raw.hasSuffix("YGKJ##") { raw.removeLast(6) }
        guard let json = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) else { throw TransitError.format }
        let root = Record(json)
        let body = root.fields["jsonr"] == nil ? root : root["jsonr"]
        if root.fields["jsonr"] != nil {
            switch body.text("status") {
            case "01": return Record(["noData": true])
            case "00": break
            case "12009": throw TransitError.service("数据源版本已过期")
            case "": throw TransitError.format
            default: throw TransitError.service("服务错误 " + body.text("status"))
            }
        }
        guard body.fields["data"] is [String: Any], body["data"].fields["encryptResult"] == nil else {
            throw TransitError.format
        }
        return body["data"]
    }

    func list<T>(_ key: String, _ decode: (Record) -> T?) throws -> [T] {
        if fields["noData"] as? Bool == true { return [] }
        guard let values = fields[key] as? [Any] else { throw TransitError.format }
        let result = values.compactMap { decode(Record($0)) }
        if !values.isEmpty && result.isEmpty { throw TransitError.format }
        return result
    }

    func prediction(now: Date = Date()) -> String {
        for item in rows("stnStates") {
            var parts: [String] = []
            if let stops = item.number("value"), stops > 0 { parts.append("\(stops) 站") }
            var minutes: Int?
            if let m = item.number("time"), m >= 0 { minutes = m }
            else if let seconds = [item.number("seconds"), item.number("travelTime")].compactMap({ $0 }).first(where: { $0 >= 0 }) {
                minutes = Int(ceil(Double(seconds) / 60))
            } else if let ms = item.number("arrivalTime") {
                let remaining = Double(ms) / 1000 - now.timeIntervalSince1970
                if remaining < 0 { continue }
                minutes = Int(ceil(remaining / 60))
            }
            if let minutes { parts.append(minutes == 0 ? "即将到站" : "\(minutes) 分钟") }
            if !parts.isEmpty { return parts.joined(separator: " · ") }
        }
        if let m = number("depIntervalM"), m > 0 { return "约 \(m) 分钟/班" }
        let note = self["line"].text("shortDesc")
        return note.isEmpty ? "暂无实时信息" : note
    }
}

struct City: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var spelling: String = ""
    var hot = false
}

struct Line: Codable, Hashable, Identifiable {
    var code: String
    var name: String
    var from: String
    var to: String
    var direction: Int
    var id: String { "\(code):\(direction)" }
    static func read(_ r: Record) -> Line? {
        let code = r.text("lineId"), name = r.text("name","lineName","lineNo")
        guard !code.isEmpty, !name.isEmpty else { return nil }
        return Line(code: code, name: name, from: r.text("startSn","startStopName"),
                    to: r.text("endSn","endStopName"), direction: r.number("direction") ?? 0)
    }
    func reverse(in lines: [Line]) -> [Line] {
        let others = lines.filter { $0.name == name && $0.code != code }
        let exact = others.filter { !$0.from.isEmpty && $0.from == to && $0.to == from }
        return exact.isEmpty ? others : exact
    }
    static func search(_ q: String, in lines: [Line]) -> [Line] {
        func fold(_ s: String) -> String {
            s.folding(options: [.widthInsensitive, .caseInsensitive], locale: Locale(identifier: "zh_CN"))
                .filter { !$0.isWhitespace }
        }
        func number(_ s: String) -> String {
            s.hasSuffix("路") && s.dropLast().allSatisfy({ $0.isNumber }) ? String(s.dropLast()) : s
        }
        let key = number(fold(q))
        guard !key.isEmpty else { return lines }
        var groups = [[Line]](repeating: [], count: 4)
        for line in lines {
            let name = number(fold(line.name))
            if name == key { groups[0].append(line) }
            else if name.hasPrefix(key) { groups[1].append(line) }
            else if name.contains(key) { groups[2].append(line) }
            else if fold(line.from + line.to).contains(key) { groups[3].append(line) }
        }
        return groups.flatMap { $0 }
    }
}

struct Stop: Codable, Hashable, Identifiable {
    var id: Int
    var name: String
    var stationID: String = ""
    static func read(_ r: Record) -> Stop? {
        guard let n = r.number("order"), n > 0, !r.text("sn").isEmpty else { return nil }
        return Stop(id: n, name: r.text("sn"), stationID: r.text("sId"))
    }
    func match(in stops: [Stop]) -> Stop? {
        if let same = stops.first(where: { $0.id == id && $0.name == name && (stationID.isEmpty || $0.stationID == stationID) }) { return same }
        let matches = stops.filter { $0.name == name }
        return matches.count == 1 ? matches.first : nil
    }
}

struct Trip: Codable, Hashable, Identifiable {
    var city: City
    var line: Line
    var stop: Stop?
    var id: String { "\(city.id):\(line.id):\(stop?.id ?? 0):\(stop?.stationID ?? "")" }
}
struct Route {
    var stops: [Stop]
    var info: [String]
    func arrival(_ buses: [Int], at target: Stop?) -> String {
        guard let target, let end = stops.firstIndex(of: target) else { return "请选择候车站" }
        let indices = stops.indices.filter { buses.contains(stops[$0].id) }
        guard !indices.isEmpty else { return "暂无车辆信息" }
        guard let next = indices.last(where: { $0 <= end }) else { return "等待下一班" }
        return next == end ? "即将到站" : "还有 \(end - next) 站"
    }
}
struct Board {
    var name: String
    var metres: Int?
    var rows: [(Trip, String)]
}
struct Schedule {
    var title: String
    var times: [String]
}

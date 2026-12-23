import Foundation
import SwiftUI

typealias J = [String: Any]

extension Dictionary where Key == String, Value == Any {
    func s(_ k: String) -> String { (self[k] as? String) ?? "" }
    /// Number readers never crash: missing, null, NaN, infinite or huge values become 0.
    func d(_ k: String) -> Double {
        let v: Double
        if let x = self[k] as? Double { v = x } else if let x = self[k] as? Int { v = Double(x) } else if let x = self[k] as? NSNumber { v = x.doubleValue } else { v = 0 }
        return v.isFinite ? v : 0
    }
    func i(_ k: String) -> Int {
        if let x = self[k] as? Int { return x }
        let v = d(k)
        return abs(v) < 9e15 ? Int(v) : 0
    }
    func b(_ k: String) -> Bool { (self[k] as? Bool) ?? false }
    func o(_ k: String) -> J? { self[k] as? J }
    func a(_ k: String) -> [J] { (self[k] as? [J]) ?? [] }
}

struct Box: Identifiable {
    let j: J
    var id: String { j.s("id") }
}

enum API {
    static let base = URL(string: "https://hitchat.fun")!
    /// every request goes through this session, so the proxy settings apply to the whole app
    static var session = URLSession(configuration: ProxyCfg.shared.configuration())

    struct Err: LocalizedError {
        let msg: String
        var status = 0
        var errorDescription: String? { msg }
    }

    static func url(_ p: String) -> URL? {
        if p.isEmpty { return nil }
        if p.hasPrefix("http") { return URL(string: p) }
        return URL(string: p, relativeTo: base)?.absoluteURL
    }

    static func call(_ method: String, _ path: String, _ body: J? = nil) async throws -> J {
        guard let u = url(path) else { throw Err(msg: "Неверный адрес") }
        var r = URLRequest(url: u)
        r.httpMethod = method
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        if let b = body {
            r.httpBody = try JSONSerialization.data(withJSONObject: b)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else if method != "GET" {
            r.httpBody = Data("{}".utf8)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        r.timeoutInterval = 30
        let (d, resp) = try await session.data(for: r)
        let j = (try? JSONSerialization.jsonObject(with: d)) as? J ?? [:]
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
            throw Err(msg: j.s("error").isEmpty ? "Ошибка \(h.statusCode)" : j.s("error"), status: h.statusCode)
        }
        return j
    }

    static func get(_ p: String) async throws -> J { try await call("GET", p) }
    static func post(_ p: String, _ b: J = [:]) async throws -> J { try await call("POST", p, b) }
    static func delete(_ p: String) async throws -> J { try await call("DELETE", p) }
    static func patch(_ p: String, _ b: J) async throws -> J { try await call("PATCH", p, b) }
    static func put(_ p: String, _ b: J) async throws -> J { try await call("PUT", p, b) }
    static func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s }

    /// Uploads a file (base64 JSON, up to 25 MB) and returns its /uploads/... url.
    static func upload(name: String, data: Data) async throws -> String {
        try await uploadAtt(name: name, data: data).s("url")
    }

    /// Same, but returns the whole attachment object (what a chat message needs).
    static func uploadAtt(name: String, data: Data, extra: J = [:]) async throws -> J {
        if data.count > 25 * 1024 * 1024 { throw Err(msg: "Файл больше 25 МБ") }
        var body: J = ["name": name, "data": data.base64EncodedString()]
        for (k, v) in extra { body[k] = v }
        let j = try await post("/api/uploads", body)
        guard let a = j.o("attachment"), !a.s("url").isEmpty else { throw Err(msg: "Не удалось загрузить файл") }
        return a
    }
}

extension Color {
    init(hex: String) {
        var h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        var v: UInt64 = 0
        Scanner(string: h).scanHexInt64(&v)
        if h.count != 6 { v = 0x65558F }
        self.init(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
    }
    static var brand: Color { Pal.primary }
}

func ago(_ iso: String) -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard let d = f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return "" }
    let s = Date().timeIntervalSince(d)
    if s < 60 { return "только что" }
    if s < 3600 { return "\(Int(s / 60)) мин назад" }
    if s < 86400 { return "\(Int(s / 3600)) ч назад" }
    let o = DateFormatter(); o.locale = Locale(identifier: "ru_RU"); o.dateFormat = "d MMM, HH:mm"
    return o.string(from: d)
}

func clock(_ iso: String) -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard let d = f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return "" }
    let o = DateFormatter(); o.dateFormat = "HH:mm"
    return o.string(from: d)
}

struct AvatarView: View {
    let url: String
    let initials: String
    let color: String
    var size: CGFloat = 46
    var body: some View {
        ZStack {
            Circle().fill(Color(hex: color))
            if let u = API.url(url), !url.isEmpty {
                CImage(url: u) { img in img.resizable().scaledToFill() } placeholder: { Color.clear }
                    .clipShape(Circle())
            } else {
                Text(initials).font(.system(size: size * 0.38, weight: .bold)).foregroundColor(.white)
            }
        }
        .frame(width: size, height: size)
    }
}

func initialsOf(_ n: String) -> String {
    let p = n.split(separator: " ").prefix(2).compactMap { $0.first }
    return p.isEmpty ? "?" : String(p).uppercased()
}

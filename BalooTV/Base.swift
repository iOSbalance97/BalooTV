import Foundation
import Security

/// Un JSON cualquiera, para leerlo sin definir cada respuesta.
struct J {
    let v: Any?

    init(_ v: Any?) {
        if let x = v, !(x is NSNull) { self.v = x } else { self.v = nil }
    }
    init(datos: Data) { self.init(try? JSONSerialization.jsonObject(with: datos, options: [.fragmentsAllowed])) }

    subscript(_ clave: String) -> J { J((v as? [String: Any])?[clave]) }
    var lista: [J] { ((v as? [Any]) ?? []).map { J($0) } }
    var objeto: [String: Any]? { v as? [String: Any] }
    var hay: Bool { v != nil }
    var texto: String? {
        guard let s = v as? String, !s.isEmpty else { return nil }
        return s
    }
    var entero: Int? {
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String { return Int(s) }
        return nil
    }
    var doble: Double? {
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) }
        return nil
    }
    var si: Bool { (v as? NSNumber)?.boolValue ?? false }
}

/// Una expresión regular ya compilada.
struct Rx {
    private let r: NSRegularExpression

    init(_ patron: String) {
        r = (try? NSRegularExpression(pattern: patron)) ?? (try! NSRegularExpression(pattern: "(?!)"))
    }

    private func todo(_ s: String) -> NSRange { NSRange(s.startIndex..., in: s) }

    func casa(_ s: String) -> Bool { r.firstMatch(in: s, range: todo(s)) != nil }

    private func grupos(_ m: NSTextCheckingResult, _ s: String) -> [String] {
        (0..<m.numberOfRanges).map { i in
            guard let rango = Range(m.range(at: i), in: s) else { return "" }
            return String(s[rango])
        }
    }
    func primero(_ s: String) -> [String]? { r.firstMatch(in: s, range: todo(s)).map { grupos($0, s) } }
    func todos(_ s: String) -> [[String]] { r.matches(in: s, range: todo(s)).map { grupos($0, s) } }
    func posicion(_ s: String) -> Int? { r.firstMatch(in: s, range: todo(s))?.range.location }
    func quitar(_ s: String) -> String { r.stringByReplacingMatches(in: s, range: todo(s), withTemplate: " ") }
}

extension String {
    /// Minúsculas y sin acentos.
    var normalizado: String { folding(options: .diacriticInsensitive, locale: nil).lowercased() }

    /// Normalizado y con todo lo que no es letra o número convertido en espacios simples.
    var enPalabras: String {
        normalizado.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.joined(separator: " ")
    }
    var limpio: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Claves y sesiones, en el llavero. Firmada por fuera, a veces iOS no lo deja: entonces, en los ajustes de la app.
enum Llavero {
    private static func base(_ clave: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.balootv.ios", kSecAttrAccount as String: clave]
    }

    static func leer(_ clave: String) -> String? {
        var q = base(clave)
        q[kSecReturnData as String] = true
        var r: CFTypeRef?
        if SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data { return String(data: d, encoding: .utf8) }
        return UserDefaults.standard.string(forKey: "llavero." + clave)
    }

    static func guardar(_ clave: String, _ valor: String?) {
        SecItemDelete(base(clave) as CFDictionary)
        UserDefaults.standard.removeObject(forKey: "llavero." + clave)
        guard let valor, !valor.isEmpty else { return }
        var q = base(clave)
        q[kSecValueData as String] = Data(valor.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        if SecItemAdd(q as CFDictionary, nil) != errSecSuccess { UserDefaults.standard.set(valor, forKey: "llavero." + clave) }
    }
}

enum Red {
    static let agente = "BalooTV"

    /// Pide un JSON. nil si no responde bien.
    static func json(_ direccion: String, segundos: TimeInterval = 12, cabeceras: [String: String] = [:]) async -> (J, Int)? {
        guard let url = URL(string: direccion) else { return nil }
        var p = URLRequest(url: url)
        p.timeoutInterval = segundos
        p.setValue(agente, forHTTPHeaderField: "User-Agent")
        for (k, v) in cabeceras { p.setValue(v, forHTTPHeaderField: k) }
        guard let (d, r) = try? await URLSession.shared.data(for: p) else { return nil }
        return (J(datos: d), (r as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

enum Fechas {
    private static func iso(_ opciones: ISO8601DateFormatter.Options) -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = opciones
        return f
    }
    static func leer(_ s: String?) -> Date? {
        guard let s else { return nil }
        if let d = iso([.withInternetDateTime, .withFractionalSeconds]).date(from: s) { return d }
        if let d = iso([.withInternetDateTime]).date(from: s) { return d }
        return dia(s)
    }
    static func escribir(_ d: Date) -> String { iso([.withInternetDateTime]).string(from: d) }

    private static func formato(_ patron: String, _ local: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: local)
        f.dateFormat = patron
        return f
    }
    static func dia(_ s: String) -> Date? { formato("yyyy-MM-dd", "en_US_POSIX").date(from: String(s.prefix(10))) }
    static func dia(_ d: Date) -> String { formato("yyyy-MM-dd", "en_US_POSIX").string(from: d) }
    static func corta(_ d: Date) -> String { formato("EEE d MMM", "es_ES").string(from: d) }
    static func mes(_ d: Date) -> String { formato("LLLL yyyy", "es_ES").string(from: d).capitalized }
    static func hora(_ d: Date) -> String { formato("H:mm", "es_ES").string(from: d) }
}

enum Textos {
    static func duracion(_ min: Int) -> String {
        let h = min / 60, m = min % 60
        if h == 0 { return "\(m) min" }
        return m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }
    static func queda(_ min: Int) -> String {
        if min < 1 { return "Queda menos de un minuto" }
        return min == 1 ? "Queda 1 min" : "Quedan \(duracion(min))"
    }
    static func tamano(_ b: Int64) -> String {
        b >= 1_000_000_000 ? String(format: "%.1f GB", locale: Locale(identifier: "es_ES"), Double(b) / 1e9) : "\(b / 1_000_000) MB"
    }
    static func tiempo(_ s: Double) -> String {
        let n = Int(max(0, s))
        return n >= 3600 ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) : String(format: "%d:%02d", n / 60, n % 60)
    }
}

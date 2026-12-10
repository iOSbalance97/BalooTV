import Foundation

enum ErrorAddon: LocalizedError {
    case direccion, manifiesto
    var errorDescription: String? {
        switch self {
        case .direccion: return "Eso no parece la dirección de un addon."
        case .manifiesto: return "Esa dirección no responde como un addon de Stremio."
        }
    }
}

/// Lo que se encontró al preguntar a los addons.
struct Hallazgo {
    var enlaces: [Enlace] = []
    var fallos: [String] = []
    /// Enlaces que no traen dirección directa (torrents): iOS no los reproduce.
    var sinDireccion = 0
}

enum Addons {
    private static func json(_ url: URL, segundos: TimeInterval = 25) async throws -> [String: Any] {
        var p = URLRequest(url: url)
        p.timeoutInterval = segundos
        p.setValue("BalooTV", forHTTPHeaderField: "User-Agent")
        let (datos, r) = try await URLSession.shared.data(for: p)
        guard let h = r as? HTTPURLResponse, (200..<300).contains(h.statusCode) else { throw ErrorAddon.manifiesto }
        guard let o = try JSONSerialization.jsonObject(with: datos) as? [String: Any] else { throw ErrorAddon.manifiesto }
        return o
    }

    /// La dirección base a partir de lo pegado (admite `stremio://` y con o sin `/manifest.json`).
    static func base(_ pegado: String) -> String? {
        var s = pegado.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.lowercased().hasPrefix("stremio://") { s = "https://" + s.dropFirst("stremio://".count) }
        if let q = s.firstIndex(of: "?") { s = String(s[..<q]) }
        while s.hasSuffix("/") { s.removeLast() }
        if s.hasSuffix("/manifest.json") { s.removeLast("/manifest.json".count) }
        if s.hasSuffix("/configure") { s.removeLast("/configure".count) }
        guard let u = URL(string: s), let e = u.scheme?.lowercased(), e == "http" || e == "https", u.host != nil else { return nil }
        return s
    }

    static func instalar(_ pegado: String) async throws -> Addon {
        guard let b = base(pegado), let url = URL(string: b + "/manifest.json") else { throw ErrorAddon.direccion }
        let m = try await json(url)
        guard let nombre = m["name"] as? String, let recursos = m["resources"] as? [Any] else { throw ErrorAddon.manifiesto }
        let nombres = recursos.compactMap { r -> String? in
            if let s = r as? String { return s }
            return (r as? [String: Any])?["name"] as? String
        }
        return Addon(base: b, nombre: nombre, daEnlaces: nombres.contains("stream"), daSubtitulos: nombres.contains("subtitles"))
    }

    private static func direccion(_ a: Addon, _ recurso: String, _ p: Pedido) -> URL? {
        return URL(string: "\(a.base)/\(recurso)/\(p.titulo.tipo.stremio)/\(p.idStremio).json")
    }

    /// Pregunta a todos los addons a la vez y ordena: castellano primero y, dentro, más resolución.
    static func buscar(_ p: Pedido, _ addons: [Addon]) async -> Hallazgo {
        var h = Hallazgo()
        await withTaskGroup(of: Hallazgo.self) { grupo in
            for a in addons where a.daEnlaces {
                grupo.addTask { await preguntar(a, p) }
            }
            for await r in grupo {
                h.enlaces += r.enlaces
                h.fallos += r.fallos
                h.sinDireccion += r.sinDireccion
            }
        }
        let puntuados = h.enlaces.map { (e: $0, i: Clasificador.idioma($0.texto), a: Clasificador.alto($0.texto)) }
        h.enlaces = puntuados.sorted { x, y in
            if x.i != y.i { return x.i < y.i }
            if x.a != y.a { return x.a > y.a }
            return (x.e.bytes ?? 0) > (y.e.bytes ?? 0)
        }.map { $0.e }
        return h
    }

    private static func preguntar(_ a: Addon, _ p: Pedido) async -> Hallazgo {
        var h = Hallazgo()
        guard let url = direccion(a, "stream", p), let o = try? await json(url) else {
            h.fallos = [a.nombre]
            return h
        }
        for s in (o["streams"] as? [[String: Any]]) ?? [] {
            guard let texto = s["url"] as? String, let u = URL(string: texto), ["http", "https"].contains(u.scheme?.lowercased() ?? "") else {
                h.sinDireccion += 1
                continue
            }
            let pistas = s["behaviorHints"] as? [String: Any]
            let cabeceras = (pistas?["proxyHeaders"] as? [String: Any])?["request"] as? [String: String]
            let detalle = [s["title"] as? String, s["description"] as? String, pistas?["filename"] as? String]
                .compactMap { $0 }.joined(separator: "\n")
            h.enlaces.append(Enlace(addon: a.nombre, nombre: (s["name"] as? String) ?? a.nombre, detalle: detalle, url: u,
                                    agente: cabeceras?["User-Agent"], referer: cabeceras?["Referer"],
                                    bytes: (pistas?["videoSize"] as? NSNumber)?.int64Value))
        }
        return h
    }

    /// Subtítulos en español de los addons que los den.
    static func subtitulos(_ p: Pedido, _ addons: [Addon]) async -> [SubtituloExterno] {
        var lista: [SubtituloExterno] = []
        for a in addons where a.daSubtitulos {
            guard let url = direccion(a, "subtitles", p), let o = try? await json(url, segundos: 10) else { continue }
            for s in (o["subtitles"] as? [[String: Any]]) ?? [] {
                guard let lang = s["lang"] as? String, let d = s["url"] as? String, let u = URL(string: d) else { continue }
                if lang.normalizado.casa(#"^(es|spa|esp|es-es)$|spanish|espanol|castellano"#) {
                    lista.append(SubtituloExterno(idioma: lang, url: u))
                }
            }
        }
        return Array(lista.prefix(12))
    }
}

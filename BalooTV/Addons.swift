import Foundation

enum ErrorAddon: LocalizedError {
    case direccion, manifiesto, servicio(Servicio)
    var errorDescription: String? {
        switch self {
        case .direccion: return "Eso no parece la dirección de una fuente."
        case .manifiesto: return "Esa dirección no responde como un addon de Stremio."
        case .servicio(let s): return "Esta fuente necesita tu clave de \(s.nombre). Ponla antes en Servicios."
        }
    }
}

/// Una fuente lista para preguntar, con la clave ya en su sitio.
struct Origen {
    let base: String
    let nombre: String
    let servicio: Servicio?
    let daEnlaces: Bool
    let daSubtitulos: Bool
}

struct Hallazgo {
    var enlaces: [Enlace] = []
    var fallos: [String] = []
    /// Torrents sin enlace directo: iOS no los reproduce.
    var sinDireccion = 0
}

enum Addons {
    private static let marca = Rx(#"\[(TB|RD|PM|AD)(?=[+\s⚡\]])|^\s*(TB|RD|PM|AD)(?=[+\s⚡])"#)

    static func base(_ pegado: String) -> String? {
        var s = pegado.limpio
        if s.lowercased().hasPrefix("stremio://") { s = "https://" + String(s.dropFirst(10)) }
        if let q = s.firstIndex(of: "?") { s = String(s[..<q]) }
        while s.hasSuffix("/") { s.removeLast() }
        for fin in ["/manifest.json", "/configure"] where s.hasSuffix(fin) { s.removeLast(fin.count) }
        guard s.lowercased().hasPrefix("http://") || s.lowercased().hasPrefix("https://"), s.count > 10 else { return nil }
        return s
    }

    static func instalar(_ pegado: String) async throws -> Addon {
        guard let plantilla = base(pegado) else { throw ErrorAddon.direccion }
        var b = plantilla
        if let s = Plantilla.pide(plantilla) {
            let lista = Servicios.activos.compactMap { c in Plantilla.variante(plantilla, c.servicio).map { Plantilla.rellenar($0, c) } }
            guard let primera = lista.first else { throw ErrorAddon.servicio(s) }
            b = primera
        }
        guard let (m, codigo) = await Red.json(b + "/manifest.json", segundos: 20), codigo == 200, let nombre = m["name"].texto else {
            throw ErrorAddon.manifiesto
        }
        let recursos = m["resources"].lista.compactMap { $0.texto ?? $0["name"].texto }
        return Addon(plantilla: plantilla, nombre: nombre, daEnlaces: recursos.contains("stream"), daSubtitulos: recursos.contains("subtitles"))
    }

    /// Las fuentes del usuario: una vez por cada servicio activo al que se adapten.
    static func origenes(_ addons: [Addon]) -> [Origen] {
        var lista: [Origen] = []
        for a in addons {
            if Plantilla.pide(a.plantilla) == nil {
                lista.append(Origen(base: a.plantilla, nombre: a.nombre, servicio: nil, daEnlaces: a.daEnlaces, daSubtitulos: a.daSubtitulos))
            } else {
                for c in Servicios.activos {
                    guard let v = Plantilla.variante(a.plantilla, c.servicio) else { continue }
                    lista.append(Origen(base: Plantilla.rellenar(v, c), nombre: a.nombre, servicio: c.servicio, daEnlaces: a.daEnlaces, daSubtitulos: a.daSubtitulos))
                }
            }
        }
        return lista
    }

    private static func ruta(_ p: Pedido) -> String? {
        guard let imdb = p.imdb else { return nil }
        if let t = p.temporada, let e = p.episodio { return "series/\(imdb):\(t):\(e).json" }
        return "movie/\(imdb).json"
    }

    static func buscar(_ p: Pedido, _ addons: [Addon]) async -> Hallazgo {
        guard let ruta = ruta(p) else { return Hallazgo() }
        let lista = origenes(addons).filter { $0.daEnlaces }
        var h = Hallazgo()
        await withTaskGroup(of: Hallazgo.self) { grupo in
            for o in lista { grupo.addTask { await preguntar(o, ruta) } }
            for await r in grupo {
                h.enlaces += r.enlaces
                h.fallos += r.fallos
                h.sinDireccion += r.sinDireccion
            }
        }
        // Los enlaces de servicios que el usuario no tiene no compiten con los suyos.
        let puestos = Servicios.activos.map { $0.servicio }
        if !puestos.isEmpty {
            let suyos = h.enlaces.filter { e in e.servicio.map { puestos.contains($0) } ?? true }
            if !suyos.isEmpty { h.enlaces = suyos }
        }
        // El mismo archivo que dan dos fuentes del mismo servicio, una vez.
        var vistos = Set<String>()
        h.enlaces = h.enlaces.filter { vistos.insert("\($0.servicio?.rawValue ?? "")|\($0.hash ?? $0.url.absoluteString)").inserted }
        return h
    }

    private static func preguntar(_ o: Origen, _ ruta: String) async -> Hallazgo {
        var h = Hallazgo()
        guard let (j, codigo) = await Red.json("\(o.base)/stream/\(ruta)", segundos: 25), codigo == 200 else {
            h.fallos = [o.nombre]
            return h
        }
        for s in j["streams"].lista {
            guard let d = s["url"].texto, let u = URL(string: d), ["http", "https"].contains(u.scheme?.lowercased() ?? "") else {
                h.sinDireccion += 1
                continue
            }
            let pistas = s["behaviorHints"], cabeceras = pistas["proxyHeaders"]["request"]
            let detalle = [s["title"].texto, s["description"].texto, pistas["filename"].texto].compactMap { $0 }.joined(separator: "\n")
            var e = Enlace(addon: o.nombre, nombre: s["name"].texto ?? o.nombre, detalle: detalle, url: u)
            e.agente = cabeceras["User-Agent"].texto
            e.referer = cabeceras["Referer"].texto
            e.bytes = pistas["videoSize"].doble.map { Int64($0) }
            e.hash = s["infoHash"].texto.map { "\($0.lowercased())#\(s["fileIdx"].entero ?? -1)" }
            e.grupo = pistas["bingeGroup"].texto
            if pistas["cached"].hay { e.cache = pistas["cached"].si }
            e.servicio = o.servicio ?? marca.primero(e.nombre).flatMap { g in
                let siglas = g[1].isEmpty ? g[2] : g[1]
                return Servicio.allCases.first { $0.siglas == siglas }
            }
            h.enlaces.append(e)
        }
        return h
    }

    private static let espanol = Rx("^(es|spa|spn|esp|es-es)$")

    /// Subtítulos en español: los de tus addons y OpenSubtitles.
    static func subtitulos(_ p: Pedido, _ addons: [Addon]) async -> [SubtituloExterno] {
        guard let ruta = ruta(p) else { return [] }
        let bases = origenes(addons).filter { $0.daSubtitulos }.map { $0.base } + ["https://opensubtitles-v3.strem.io"]
        var lista: [SubtituloExterno] = []
        for b in bases {
            guard let (j, codigo) = await Red.json("\(b)/subtitles/\(ruta)", segundos: 10), codigo == 200 else { continue }
            for s in j["subtitles"].lista {
                guard let lang = s["lang"].texto, espanol.casa(lang.lowercased()), let d = s["url"].texto, let u = URL(string: d) else { continue }
                if !lista.contains(where: { $0.url == u }) { lista.append(SubtituloExterno(idioma: lang, url: u)) }
            }
        }
        return Array(lista.prefix(12))
    }

    /// Del título al mejor enlace: lo que hace «Reproducir».
    static func elegir(_ p: Pedido, _ addons: [Addon], _ pref: Preferencias, excepto: Set<URL> = []) async -> (Eleccion, Hallazgo, Peticion) {
        async let hallado = buscar(p, addons)
        async let peticion = Datos.peticion(p)
        let (h, q) = await (hallado, peticion)
        let e = Selector.elegir(h.enlaces.filter { !excepto.contains($0.url) }, q, pref, orden: Servicios.activos.map { $0.servicio })
        return (e, h, q)
    }
}

/// Saltar intro y créditos, de IntroDB.
struct Saltos {
    var intro: ClosedRange<Double>?
    var resumen: ClosedRange<Double>?
    var creditos: Double?

    static func buscar(_ p: Pedido) async -> Saltos {
        guard let imdb = p.imdb else { return Saltos() }
        var d = "https://api.introdb.app/segments?imdb_id=\(imdb)"
        if let t = p.temporada, let e = p.episodio { d += "&season=\(t)&episode=\(e)" } else { d += "&is_movie=true" }
        guard let (j, codigo) = await Red.json(d, segundos: 8), codigo == 200 else { return Saltos() }
        func tramo(_ clave: String) -> ClosedRange<Double>? {
            let o = j[clave]
            let desde = o["start_ms"].doble.map { $0 / 1000 } ?? o["start_sec"].doble
            let hasta = o["end_ms"].doble.map { $0 / 1000 } ?? o["end_sec"].doble
            guard let desde, let hasta, hasta > desde else { return nil }
            return desde...hasta
        }
        return Saltos(intro: tramo("intro"), resumen: tramo("recap"), creditos: tramo("outro")?.lowerBound)
    }
}

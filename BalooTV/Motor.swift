import Foundation

enum Idioma: Int {
    case seguro, probable, dudoso, latino, otro, japones
    var esCastellano: Bool { self == .seguro || self == .probable }
}

enum Hdr: String { case dv = "Dolby Vision", hdr10mas = "HDR10+", hdr10 = "HDR10", sdr = "" }

struct Calidad {
    var alto: Int?
    var hdr: Hdr = .sdr
    var audio: String?
    var tipo: String?
    var bytes: Int64?
    var camara = false

    var resolucion: String? {
        guard let alto else { return nil }
        return alto == 2160 ? "4K" : "\(alto)p"
    }
}

/// Un enlace ya clasificado y puntuado.
struct Fuente: Identifiable {
    let enlace: Enlace
    let idioma: Idioma
    let calidad: Calidad
    let puntos: Int
    let confirmada: Bool
    let lista: Bool
    var id: UUID { enlace.id }

    var linea: String {
        let voz: String
        switch idioma {
        case .seguro, .probable: voz = "Castellano"
        case .japones: voz = "Japonés"
        case .otro: voz = "Versión original"
        case .latino: voz = "Latino"
        case .dudoso: voz = "Idioma por confirmar"
        }
        let imagen = [calidad.resolucion, calidad.hdr == .sdr ? nil : calidad.hdr.rawValue].compactMap { $0 }.joined(separator: " ")
        let sonido = idioma.esCastellano || idioma == .japones ? [voz, calidad.audio].compactMap { $0 }.joined(separator: " ") : voz
        return [imagen.isEmpty ? nil : imagen, sonido, calidad.tipo].compactMap { $0 }.joined(separator: " · ")
    }
    var pie: String {
        let estado: String?
        if let s = enlace.servicio { estado = lista ? "En \(s.nombre)" : "Aún no está en \(s.nombre)" } else { estado = enlace.addon }
        return [enlace.servicio?.siglas, calidad.bytes.map { Textos.tamano($0) }, estado].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Lo que se pide, con lo que sabe TMDB para no confundirlo con otra cosa.
struct Peticion {
    var es: String?
    var mx: String?
    var original: String?
    var en: String?
    var anio: Int?
    var temporada: Int?
    var episodio: Int?
    var minutos: Int?
    var anime = false
    var homonimos = false
    var enCasa: Bool?

    var titulos: [String] { [es, mx, original, en].compactMap { $0 } }
}

struct Preferencias {
    var altoMinimo = 1080
    var altoMaximo = 2160
    var mbpsMaximo = 60.0
}

struct Eleccion {
    var mejor: Fuente?
    var lista: [Fuente] = []
    var vose: [Fuente] = []
    var motivo = ""
}

// MARK: - idioma

/// `ClasificadorIdioma.kt` de BalooTV.
enum ClasificadorIdioma {
    private static let latino = Rx(#"\b(lat|latino|latam|latinoamerica|es-419)\b|🇲🇽"#)
    private static let castellano = Rx(#"castellano|(?<!dream )\bcast\b|\[esp\]|\besp\b"#)
    private static let espanol = Rx(#"\bspanish\b|\bespanol\b|\bspa\b"#)
    private static let explicito = Rx(#"castellano|\bcast\b"#)
    private static let lenguas = Rx(#"\b(english|french|german|italian|portuguese|russian|japanese|hindi|polish|czech|hungarian|turkish|ukrainian)\b"#)
    private static let otras = Rx(#"\b(english|eng|french|fre|fra|german|ger|deu|italian|ita|portuguese|por|russian|rus|japanese|jpn|hindi|multi|dubs?)\b"#)
    private static let plataforma = Rx(#"\bweb\b|web-?dl|webrip|webmux|dlmux|\b(amzn|nf|dsnp|hmax|atvp|cr)\b"#)
    private static let subs = Rx(#"\b(multi ?)?(subs?|subtitles|subtitulos|subtitulado)\b[)\]]?\s*[(\[][^)\]]*[)\]]|💬[^/\n|]*|\bsubs?\b(?:[ ,/+]+(?:rus|eng|spa|esp|fra|fre|ger|deu|ita|por|ukr|pol|chi|jpn|kor|ara|heb|tur|dut|nld|cze|hun|swe|nor|dan|fin|gre|rum|bul|hrv|srp|tha|vie|ind|hin)\b)+"#)
    private static let subCastellano = Rx(#"\b(subs?|subtitulos|subtitulado|subtitulada)\b[^a-z0-9]{0,3}(?:(?:en|al|in)\s+)?(?:castellano|cast)\b"#)
    private static let dual = Rx(#"\bdual\b"#)
    private static let pistas = Rx(#"🎙([^/\n💬]*)"#)
    private static let altavoz = Rx(#"🔊([^\n]*)"#)
    private static let espanolEnAudio = Rx(#"\bespanol\b(?!\s*\(?\s*(mexic|latin))|castellano"#)

    static func audioCastellano(_ texto: String) -> Bool {
        let t = subCastellano.quitar(subs.quitar(texto.normalizado))
        if latino.casa(t) && !explicito.casa(t) { return false }
        if let g = pistas.primero(t) { return g[1].contains("🇪🇸") }
        if let g = altavoz.primero(t), espanolEnAudio.casa(g[1].components(separatedBy: " sub").first ?? "") { return true }
        return explicito.casa(t)
    }

    private static func contiene(_ palabras: String, _ titulo: String) -> Bool { " \(palabras) ".contains(" \(titulo) ") }

    static func clasificar(_ texto: String, _ p: Peticion) -> Idioma {
        let t = subs.quitar(texto.normalizado)
        let cast = castellano.casa(t), spa = espanol.casa(t)
        if latino.casa(t) {
            if explicito.casa(t) { return .probable }
            return cast || spa ? .dudoso : .latino
        }
        let palabras = texto.enPalabras
        var es = (p.es ?? p.original)?.enPalabras
        var mx = p.mx?.enPalabras
        if es == mx { es = nil; mx = nil }
        if let m = mx, !m.isEmpty, contiene(palabras, m), es.map({ !contiene(palabras, $0) }) ?? true { return .latino }
        if let g = altavoz.primero(t), espanolEnAudio.casa(g[1].components(separatedBy: " sub").first ?? "") { return .seguro }
        if let g = pistas.primero(t) {
            if !g[1].contains("🇪🇸") { return .otro }
            return .probable
        }
        let conTitulo = es.map { !$0.isEmpty && contiene(palabras, $0) } ?? false
        if cast { return conTitulo ? .seguro : .probable }
        if spa {
            if otras.casa(t) && plataforma.casa(t) { return .dudoso }
            if Set(lenguas.todos(t).map { $0[0] }).count >= 2 { return .dudoso }
            return conTitulo ? .seguro : .probable
        }
        return dual.casa(t) ? .dudoso : .otro
    }
}

// MARK: - calidad

enum ClasificadorCalidad {
    private static let altos: [(Int, Rx)] = [
        (2160, Rx(#"\b(2160p|4k|uhd)"#)), (1080, Rx(#"\b1080[pi]\b"#)), (720, Rx(#"\b720p\b"#)), (576, Rx(#"\b576p\b"#)), (480, Rx(#"\b480p\b"#)),
    ]
    private static let hdrs: [(Hdr, Rx)] = [
        (.dv, Rx(#"\b(dv|dovi|dolby ?vision)\b"#)), (.hdr10mas, Rx(#"hdr10(\+|plus)"#)), (.hdr10, Rx(#"\bhdr(10)?\b"#)),
    ]
    private static let audios: [(String, Rx)] = [
        ("DTS-HD", Rx(#"dts[- ]?(hd|x)|dts[- ]?ma\b"#)), ("TrueHD", Rx("truehd|atmos")), ("E-AC-3", Rx(#"e-?ac-?3|\bddp|\bdd\+"#)),
        ("AC-3", Rx(#"(?<![a-z-])ac-?3|\bdd5|\bdd 5"#)), ("DTS", Rx(#"\bdts\b"#)), ("AAC", Rx(#"\baac\b"#)),
    ]
    private static let tipos: [(String, Rx)] = [
        ("Remux", Rx("remux")), ("Micro", Rx("micro")), ("WEB", Rx("web[- ]?dl")), ("HDTV", Rx(#"\bhdtv\b"#)), ("Rip", Rx(#"rip\b"#)), ("Blu-ray", Rx("blu-?ray")),
    ]
    private static let camaras = Rx(#"\b(cam|hdcam|ts|telesync|hdts|tc|telecine)\b"#)
    private static let peso = Rx(#"(\d+(?:[.,]\d+)?)\s*(tb|gb|mb)\b"#)

    static func clasificar(_ e: Enlace) -> Calidad {
        let t = e.texto.normalizado
        var q = Calidad()
        q.alto = altos.first { $0.1.casa(t) }?.0
        q.hdr = hdrs.first { $0.1.casa(t) }?.0 ?? .sdr
        q.audio = audio(t)
        q.tipo = tipos.first { $0.1.casa(t) }?.0
        q.camara = camaras.casa(t)
        q.bytes = e.bytes
        if q.bytes == nil, let g = peso.todos(t).last, let n = Double(g[1].replacingOccurrences(of: ",", with: ".")) {
            q.bytes = Int64(n * (g[2] == "tb" ? 1e12 : g[2] == "gb" ? 1e9 : 1e6))
        }
        return q
    }

    /// El primer formato tras «castellano»; si no se nombra, el primero del texto.
    private static func audio(_ t: String) -> String? {
        func primero(_ s: String) -> String? {
            let hallados: [(String, Int)] = audios.compactMap { a in a.1.posicion(s).map { (a.0, $0) } }
            return hallados.min { $0.1 < $1.1 }?.0
        }
        if let r = t.range(of: "castellano"), let a = primero(String(t[r.lowerBound...].prefix(30))) { return a }
        return primero(t)
    }

    private static let puntosAudio: [String: Int] = ["AC-3": 40, "DTS": 40, "E-AC-3": 25, "TrueHD": 10, "DTS-HD": 10, "AAC": 5]
    private static let puntosTipo: [String: Int] = ["WEB": 25, "Remux": 20, "Blu-ray": 20, "Micro": 10, "Rip": 5, "HDTV": 0]

    static func puntos(_ q: Calidad) -> Int {
        var n = q.alto == 2160 ? 400 : q.alto == 1080 ? 200 : 0
        // El Dolby Vision no suma: el reproductor lo enseña como HDR o SDR.
        n += q.hdr == .hdr10mas ? 55 : q.hdr == .hdr10 ? 50 : 0
        n += q.audio.map { puntosAudio[$0] ?? 5 } ?? 15
        n += q.tipo.map { puntosTipo[$0] ?? 5 } ?? 5
        return n
    }
}

// MARK: - ¿es lo que se ha pedido?

enum Confirmacion { case si, quiza, no }

/// `ValidadorTitulo.kt` de BalooTV.
enum Validador {
    private static let extra = Rx(#"\b(making of|featurettes?|trailer|behind the scenes|detras de las camaras|deleted scenes|escenas eliminadas)\b"#)
    private static let comprimido = Rx(#"\.(rar|zip|7z)\b"#)
    private static let anio = Rx(#"\b(?:19|20)\d{2}\b"#)
    private static let sxxeyy = Rx(#"\bs(\d{1,2})[ .]?e(\d{1,3})(?:[- ]?e?(\d{1,3}))?\b"#)
    private static let nxnn = Rx(#"\b(\d{1,2})x(\d{2,3})\b"#)
    private static let cap = Rx(#"\bcap\.?\s?(\d{3,4})\b"#)
    private static let temporada = Rx(#"\bs(\d{1,2})\b|\b(?:temporada|season)\s(\d{1,2})\b"#)
    private static let romanos = ["ii": 2, "iii": 3, "iv": 4, "v": 5, "vi": 6, "vii": 7, "viii": 8, "ix": 9]

    private enum Nombre { case nombrado, ausente, otro }
    private enum Marca { case coincide, ninguna, otra }

    static func comprobar(_ texto: String, _ p: Peticion) -> Confirmacion {
        let palabras = texto.enPalabras, t = texto.normalizado
        if extra.casa(palabras) || comprimido.casa(t) { return .no }
        let nombre = titulo(palabras, p)
        if nombre == .otro { return .no }
        if let temp = p.temporada {
            switch episodio(t, temp, p.episodio) {
            case .otra: return .no
            case .coincide: return nombre == .nombrado ? .si : .quiza
            case .ninguna: return .quiza
            }
        }
        if sxxeyy.casa(t) || nxnn.casa(t) || cap.casa(t) { return .no }
        let a = delAnio(palabras, p)
        if a == .otra { return .no }
        if p.enCasa == false || nombre != .nombrado { return .quiza }
        return a == .coincide || !p.homonimos ? .si : .quiza
    }

    private static func delAnio(_ palabras: String, _ p: Peticion) -> Marca {
        guard let pedido = p.anio else { return .ninguna }
        let suyos = Set(p.titulos.flatMap { anio.todos($0.enPalabras).map { $0[0] } })
        let anios = anio.todos(palabras).map { $0[0] }.filter { !suyos.contains($0) }.compactMap { Int($0) }
        if anios.isEmpty { return .ninguna }
        return anios.contains { abs($0 - pedido) <= 1 } ? .coincide : .otra
    }

    private static func entrega(_ s: String) -> Int? {
        if let n = romanos[s] { return n }
        if s.count == 1, let n = Int(s), n >= 2 { return n }
        return nil
    }

    private static func titulo(_ palabras: String, _ p: Peticion) -> Nombre {
        var conocidos: [String] = []
        for t in p.titulos {
            for v in [t, t.components(separatedBy: "(")[0], t.components(separatedBy: ":")[0]] {
                let x = v.enPalabras
                if x.count >= 2 && !conocidos.contains(x) { conocidos.append(x) }
            }
        }
        if conocidos.isEmpty { return .ausente }
        var variantes = conocidos
        var bases: [String] = []
        for t in conocidos {
            let partes = t.components(separatedBy: " ")
            guard partes.count > 1, let ultima = partes.last, let n = entrega(ultima) else { continue }
            let base = partes.dropLast().joined(separator: " ")
            let otra = Int(ultima) != nil ? (romanos.first { $0.value == n }?.key ?? ultima) : String(n)
            variantes.append(base + " " + otra)
            bases.append(base)
        }
        let dentro = " \(palabras) "
        if variantes.contains(where: { aparece(dentro, $0) }) { return .nombrado }
        if bases.contains(where: { dentro.contains(" \($0) ") }) { return .otro }
        if variantes.contains(where: { dentro.contains(" \($0) ") }) { return .otro }
        return anio.casa(palabras) ? .otro : .ausente
    }

    /// El título, sin un número de entrega detrás que no sea el suyo.
    private static func aparece(_ dentro: String, _ t: String) -> Bool {
        let numerado = t.components(separatedBy: " ").last.flatMap { entrega($0) } != nil
        var desde = dentro.startIndex
        while let r = dentro.range(of: " \(t) ", range: desde..<dentro.endIndex) {
            let siguiente = dentro[r.upperBound...].split(separator: " ").first.map(String.init) ?? ""
            if numerado || entrega(siguiente) == nil { return true }
            desde = dentro.index(after: r.lowerBound)
        }
        return false
    }

    private static func episodio(_ t: String, _ temp: Int, _ ep: Int?) -> Marca {
        var refs: [(Int, ClosedRange<Int>)] = []
        for g in sxxeyy.todos(t) {
            guard let s = Int(g[1]), let a = Int(g[2]) else { continue }
            refs.append((s, a...max(a, Int(g[3]) ?? a)))
        }
        for g in nxnn.todos(t) {
            guard let s = Int(g[1]), let a = Int(g[2]) else { continue }
            refs.append((s, a...a))
        }
        for g in cap.todos(t) {
            guard let s = Int(g[1].dropLast(2)), let a = Int(g[1].suffix(2)) else { continue }
            refs.append((s, a...a))
        }
        if !refs.isEmpty {
            let vale = refs.contains { r in r.0 == temp && (ep.map { r.1.contains($0) } ?? true) }
            return vale ? .coincide : .otra
        }
        let temporadas = temporada.todos(t).compactMap { Int($0[1].isEmpty ? $0[2] : $0[1]) }
        if temporadas.isEmpty { return .ninguna }
        return temporadas.contains(temp) ? .coincide : .otra
    }
}

// MARK: - anime

enum ClasificadorAnime {
    private static let pistas = Rx(#"🎙([^/\n💬]*)"#)
    private static let origen = Rx(#"🌐([^/\n💬⚙]*)"#)
    private static let subs = Rx(#"💬([^\n]*)"#)
    private static let dual = Rx(#"\b(dual|multi audio|multi|dublado)\b"#)
    private static let japones = Rx(#"\b(multiple subtitles?|multi subs?|multisubs?|vose|vos|subtitulado|subbed|sub|subs|japanese|japones|jap|jpn|japonais|raw|raws|subsplease|erai raws|horriblesubs|judas|ember|asw|yameii|varyg)\b"#)
    private static let doblaje = Rx(#"\b(castellano|espanol|spanish|latino|lat|esp|spa|cast)\b"#)
    private static let subsEspanol = Rx(#"\b(vose|subtitulado|subs? esp(anol)?|sub spa|subs? castellano)\b"#)
    private static let latina = Rx(#"\b(lat|latino|latam)\b"#)
    private static let chino = Rx("[\\u4E00-\\u9FFF]")
    private static let kana = Rx("[\\u3040-\\u30FF]")

    private static func banderas(_ s: String) -> [String] { s.filter { $0.unicodeScalars.contains { (0x1F1E6...0x1F1FF).contains($0.value) } }.map(String.init) }

    static func vale(_ texto: String) -> Bool {
        if texto.contains("中配") || (chino.casa(texto) && !kana.casa(texto)) { return false }
        if let g = pistas.primero(texto) {
            let b = banderas(g[1])
            return b.isEmpty || b.contains("🇯🇵")
        }
        if let g = origen.primero(texto) {
            let b = banderas(g[1])
            if !b.isEmpty && !b.contains("🇯🇵") { return false }
        }
        let t = texto.enPalabras
        if dual.casa(t) || japones.casa(t) { return true }
        return !doblaje.casa(t)
    }

    static func subtitulosEspanol(_ texto: String) -> Bool {
        let t = texto.enPalabras
        if latina.casa(t) { return false }
        if let g = subs.primero(texto) { return g[1].contains("🇪🇸") }
        return subsEspanol.casa(t)
    }
}

// MARK: - elegir

/// `SelectorBalooTV.kt` y `PrioridadServicios.kt`: castellano, de lo pedido, listo y con la mejor calidad.
enum Selector {
    private static let marcaCache = Rx(#"\[(TB|RD|PM|AD)\+\]|⚡"#)

    private static func fuente(_ e: Enlace, _ p: Peticion, anime: Bool) -> Fuente? {
        let confirmacion = Validador.comprobar(e.texto, p)
        if confirmacion == .no { return nil }
        let q = ClasificadorCalidad.clasificar(e)
        if q.camara { return nil }
        // Sin servicio de por medio, el enlace es directo: está listo.
        let lista = e.cache == true || marcaCache.casa(e.texto) || e.servicio == nil
        var puntos = ClasificadorCalidad.puntos(q)
        if anime {
            guard ClasificadorAnime.vale(e.texto), confirmacion == .si || p.enCasa != false else { return nil }
            if ClasificadorAnime.subtitulosEspanol(e.texto) { puntos += 10_000 }
            return Fuente(enlace: e, idioma: .japones, calidad: q, puntos: puntos, confirmada: true, lista: lista)
        }
        let idioma = ClasificadorIdioma.clasificar(e.texto, p)
        if idioma == .seguro { puntos += 150 }
        return Fuente(enlace: e, idioma: idioma, calidad: q, puntos: puntos, confirmada: confirmacion == .si, lista: lista)
    }

    private static func excesos(_ f: Fuente, _ p: Peticion, _ pref: Preferencias) -> Int {
        var n = (f.calidad.alto ?? 0) > pref.altoMaximo ? 1 : 0
        if f.calidad.hdr == .dv { n += 1 }
        if !p.anime, let b = f.calidad.bytes, let m = p.minutos, m > 0, Double(b) * 8 / Double(m * 60) / 1e6 > pref.mbpsMaximo { n += 1 }
        return n
    }

    static func elegir(_ enlaces: [Enlace], _ p: Peticion, _ pref: Preferencias, orden: [Servicio], grupo: String? = nil) -> Eleccion {
        if orden.count <= 1 { return elegirUno(enlaces, p, pref, grupo) }
        let partes = orden.enumerated().map { i, s in
            elegirUno(enlaces.filter { $0.servicio == s || (i == 0 && ($0.servicio.map { !orden.contains($0) } ?? true)) }, p, pref, grupo)
        }
        var r = partes.first { $0.mejor != nil } ?? elegirUno(enlaces, p, pref, grupo)
        r.lista = partes.flatMap { $0.lista }
        return r
    }

    private static func elegirUno(_ enlaces: [Enlace], _ p: Peticion, _ pref: Preferencias, _ grupo: String?) -> Eleccion {
        let todas = enlaces.compactMap { fuente($0, p, anime: p.anime) }
        let minimo: (Fuente) -> Bool = { ($0.calidad.alto ?? 0) >= pref.altoMinimo }
        let mejorAntes: (Fuente, Fuente) -> Bool = { $0.puntos > $1.puntos }
        let menosExceso: (Fuente, Fuente) -> Bool = { a, b in
            let x = excesos(a, p, pref), y = excesos(b, p, pref)
            return x != y ? x < y : a.puntos > b.puntos
        }
        var r = Eleccion()
        func delGrupo(_ l: [Fuente]) -> Fuente? { l.first { grupo != nil && $0.enlace.grupo == grupo && excesos($0, p, pref) == 0 } ?? l.first }

        if p.anime {
            let vale = todas.filter(minimo)
            let listas = vale.filter { $0.lista }.sorted(by: menosExceso)
            r.lista = listas + vale.filter { !$0.lista }.sorted(by: mejorAntes) + todas.filter { !minimo($0) }.sorted(by: mejorAntes)
            let bajas = todas.filter { $0.lista && !minimo($0) }.sorted { ($0.calidad.alto ?? 0) > ($1.calidad.alto ?? 0) }
            r.mejor = delGrupo(listas) ?? bajas.first
            if r.mejor == nil { r.motivo = todas.isEmpty ? "Ninguna de tus fuentes tiene esto." : "Las fuentes que hay aún no están listas. Puedes elegir una en «Cambiar fuente»." }
            return r
        }

        let castellano = todas.filter { $0.idioma.esCastellano }
        let buenas = castellano.filter { minimo($0) && $0.lista }.sorted(by: menosExceso)
        let elegibles = buenas.filter { $0.confirmada }
        let sinConfirmar = buenas.filter { !$0.confirmada }
        let dudosas = todas.filter { $0.idioma == .dudoso && minimo($0) }.sorted { $0.lista != $1.lista ? $0.lista : $0.puntos > $1.puntos }
        let sinPreparar = castellano.filter { minimo($0) && !$0.lista }.sorted(by: mejorAntes)
        let bajas = castellano.filter { !minimo($0) }.sorted { ($0.calidad.alto ?? 0, $0.puntos) > ($1.calidad.alto ?? 0, $1.puntos) }
        let vose = todas.filter { $0.idioma == .otro }.sorted { $0.lista != $1.lista ? $0.lista : $0.puntos > $1.puntos }
        let latinas = todas.filter { $0.idioma == .latino }.sorted(by: mejorAntes)
        r.lista = elegibles + sinConfirmar + bajas + dudosas + sinPreparar + vose + latinas
        r.vose = vose.filter { $0.lista }
        if let f = delGrupo(elegibles) { r.mejor = f; return r }
        if castellano.allSatisfy({ !minimo($0) }), p.enCasa != false, let f = delGrupo(bajas.filter { $0.lista && $0.confirmada }) {
            r.mejor = f
            return r
        }
        if p.enCasa == false && !(castellano.isEmpty && dudosas.isEmpty) {
            r.motivo = "Aún está en los cines: lo que hay no se puede confirmar."
        } else if !sinConfirmar.isEmpty {
            r.motivo = "Hay fuentes en castellano, pero no es seguro que sean de esto. Elige tú en «Cambiar fuente»."
        } else if !sinPreparar.isEmpty {
            r.motivo = "Está en castellano, pero tu servicio aún no lo tiene listo."
        } else if !dudosas.isEmpty {
            r.motivo = "Puede que alguna fuente esté en castellano. Elige tú en «Cambiar fuente»."
        } else if !castellano.isEmpty {
            r.motivo = "Lo que hay en castellano es de poca calidad. Elige tú en «Cambiar fuente»."
        } else if vose.isEmpty && !latinas.isEmpty {
            r.motivo = "Solo está en latino."
        } else {
            r.motivo = todas.isEmpty ? "Ninguna de tus fuentes tiene esto." : "No está en castellano."
        }
        return r
    }
}

// MARK: - abrir el enlace

enum Resolucion {
    case lista(URL, Int64?)
    /// `cuenta`: falla el servicio entero, no solo este enlace.
    case fallo(String, cuenta: Bool)
}

enum Resolutor {
    private static let aviso = Rx(#"^(failed|error)[_-][^/]*\.mp4$"#)

    /// Sigue las redirecciones hasta el vídeo y reconoce los vídeos de aviso de los servicios.
    static func resolver(_ e: Enlace) async -> Resolucion {
        let quien = e.servicio?.nombre ?? "La fuente"
        var p = URLRequest(url: e.url)
        p.timeoutInterval = 25
        p.setValue(e.agente ?? Red.agente, forHTTPHeaderField: "User-Agent")
        if let r = e.referer { p.setValue(r, forHTTPHeaderField: "Referer") }
        p.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        do {
            let (flujo, r) = try await URLSession.shared.bytes(for: p)
            flujo.task.cancel()
            guard let h = r as? HTTPURLResponse else { return .lista(e.url, nil) }
            let final = h.url ?? e.url
            let ruta = final.path.lowercased(), nombre = final.lastPathComponent.lowercased()
            if ((ruta.contains("/videos/") || ruta.contains("/static/")) && nombre.hasSuffix(".mp4") && final != e.url) || aviso.casa(nombre) {
                if nombre.contains("limit") || nombre.contains("access") { return .fallo("\(quien) no deja reproducir ahora (límite o cuenta).", cuenta: true) }
                return .fallo("\(quien) aún no tiene listo este archivo.", cuenta: false)
            }
            switch h.statusCode {
            case 200, 206:
                var total: Int64?
                if let rango = h.value(forHTTPHeaderField: "Content-Range"), let n = rango.components(separatedBy: "/").last { total = Int64(n) }
                else if h.statusCode == 200, h.expectedContentLength > 0 { total = h.expectedContentLength }
                let hls = ruta.hasSuffix(".m3u8") || (h.value(forHTTPHeaderField: "Content-Type") ?? "").contains("mpegurl")
                if let t = total, t < 20_000_000, !hls, e.servicio != nil { return .fallo("\(quien) aún no tiene listo este archivo.", cuenta: false) }
                return .lista(final, total)
            case 401, 403: return .fallo("\(quien) no acepta la clave.", cuenta: e.servicio != nil)
            case 404, 410: return .fallo("La fuente ya no tiene este archivo.", cuenta: false)
            case 429: return .fallo("Demasiadas peticiones: prueba en un minuto.", cuenta: true)
            // Algún servidor no admite pedir un solo byte: que lo intente el reproductor.
            case 405, 416: return .lista(e.url, nil)
            default: return .fallo("La fuente respondió \(h.statusCode).", cuenta: false)
            }
        } catch {
            return .fallo("No se pudo conectar con la fuente.", cuenta: false)
        }
    }
}

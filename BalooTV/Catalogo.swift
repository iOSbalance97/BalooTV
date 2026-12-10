import Foundation

struct Plataforma: Identifiable, Hashable {
    let id: Int
    let nombre: String
}

enum Portada: String, CaseIterable, Identifiable {
    case peliculas = "Películas", series = "Series", anime = "Anime"
    var id: String { rawValue }
}

struct Fila: Identifiable, Hashable {
    let id: String
    let nombre: String
    let tipo: Tipo
    var orden = "popularity.desc"
    var extra: [String: String] = [:]
    var estrenoDias: Int?
    var temporadaAnime = false
    var tendencia = false
    var anime = false
    /// La lista de AniList de la que sale; lo demás es su respaldo.
    var aniList: String?
}

/// Las filas de BalooTV (`ConfigCatalogo.kt`), con los mismos filtros y mínimos de votos.
enum Catalogo {
    static let plataformas = [
        Plataforma(id: 8, nombre: "Netflix"), Plataforma(id: 119, nombre: "Prime Video"),
        Plataforma(id: 337, nombre: "Disney+"), Plataforma(id: 1899, nombre: "HBO Max"),
        Plataforma(id: 350, nombre: "Apple TV+"), Plataforma(id: 2241, nombre: "Movistar Plus+"),
        Plataforma(id: 1773, nombre: "SkyShowtime"), Plataforma(id: 63, nombre: "Filmin"),
    ]

    private static func genero(_ id: String, _ nombre: String, _ tipo: Tipo, _ tmdb: Int) -> Fila {
        Fila(id: id, nombre: nombre, tipo: tipo, extra: ["vote_count.gte": "200", "with_genres": String(tmdb)])
    }

    private static let japones = ["with_genres": "16", "with_original_language": "ja"]
    private static func anime(_ mas: [String: String]) -> [String: String] { japones.merging(mas) { $1 } }

    static let peliculas: [Fila] = [
        Fila(id: "p-estrenos", nombre: "Estrenos", tipo: .pelicula, extra: ["vote_count.gte": "20"], estrenoDias: 90),
        Fila(id: "p-visto", nombre: "Lo más visto", tipo: .pelicula, tendencia: true),
        Fila(id: "p-espanol", nombre: "Cine español", tipo: .pelicula, extra: ["with_origin_country": "ES", "vote_count.gte": "50"]),
        Fila(id: "p-top", nombre: "Imprescindibles", tipo: .pelicula, orden: "vote_average.desc", extra: ["vote_count.gte": "5000"]),
    ]
    static let series: [Fila] = [
        Fila(id: "s-estrenos", nombre: "Estrenos", tipo: .serie,
             extra: ["vote_count.gte": "50", "without_genres": "10763,10764,10766,10767"], estrenoDias: 120),
        Fila(id: "s-visto", nombre: "Lo más visto", tipo: .serie, tendencia: true),
        Fila(id: "s-espanol", nombre: "Series españolas", tipo: .serie, extra: ["with_origin_country": "ES", "vote_count.gte": "50"]),
        Fila(id: "s-top", nombre: "Imprescindibles", tipo: .serie, orden: "vote_average.desc", extra: ["vote_count.gte": "2000"]),
    ]
    static let filasAnime: [Fila] = [
        Fila(id: "a-temporada", nombre: "De esta temporada", tipo: .serie, extra: anime(["without_genres": "10762"]), temporadaAnime: true, anime: true, aniList: "temporada"),
        Fila(id: "a-visto", nombre: "Lo más visto ahora", tipo: .serie, extra: anime(["without_genres": "10762", "vote_count.gte": "200"]), anime: true, aniList: "tendencias"),
        Fila(id: "a-top", nombre: "Imprescindibles", tipo: .serie, orden: "vote_average.desc", extra: anime(["without_genres": "10762", "vote_count.gte": "1000"]), anime: true, aniList: "mejores"),
        Fila(id: "a-peliculas", nombre: "Películas de anime", tipo: .pelicula, orden: "vote_average.desc", extra: anime(["vote_count.gte": "500", "with_runtime.gte": "40"]), anime: true, aniList: "peliculas"),
    ]

    static func filas(_ p: Portada, plataforma: Int?) -> [Fila] {
        switch p {
        case .peliculas: return peliculas.filter { plataforma == nil || !$0.tendencia } + filasGenero(.pelicula)
        case .series: return series.filter { plataforma == nil || !$0.tendencia } + filasGenero(.serie)
        case .anime: return filasAnime
        }
    }

    struct Genero: Identifiable {
        let id: String, nombre: String, pelicula: Int?, serie: Int?
    }

    /// Los géneros que se pueden elegir en el modo avanzado.
    static let generos: [Genero] = [
        Genero(id: "accion", nombre: "Acción", pelicula: 28, serie: 10759), Genero(id: "animacion", nombre: "Animación", pelicula: 16, serie: 16),
        Genero(id: "aventura", nombre: "Aventura", pelicula: 12, serie: nil), Genero(id: "belica", nombre: "Bélica", pelicula: 10752, serie: 10768),
        Genero(id: "ciencia-ficcion", nombre: "Ciencia ficción", pelicula: 878, serie: 10765), Genero(id: "comedia", nombre: "Comedia", pelicula: 35, serie: 35),
        Genero(id: "crimen", nombre: "Crimen", pelicula: 80, serie: 80), Genero(id: "documental", nombre: "Documentales", pelicula: 99, serie: 99),
        Genero(id: "drama", nombre: "Drama", pelicula: 18, serie: 18), Genero(id: "familia", nombre: "Familia", pelicula: 10751, serie: 10751),
        Genero(id: "fantasia", nombre: "Fantasía", pelicula: 14, serie: nil), Genero(id: "historia", nombre: "Historia", pelicula: 36, serie: nil),
        Genero(id: "infantil", nombre: "Infantil", pelicula: nil, serie: 10762), Genero(id: "misterio", nombre: "Misterio", pelicula: 9648, serie: 9648),
        Genero(id: "musica", nombre: "Música", pelicula: 10402, serie: nil), Genero(id: "romance", nombre: "Romance", pelicula: 10749, serie: nil),
        Genero(id: "terror", nombre: "Terror", pelicula: 27, serie: nil), Genero(id: "thriller", nombre: "Thriller", pelicula: 53, serie: nil),
        Genero(id: "western", nombre: "Western", pelicula: 37, serie: 37),
    ]

    static var avanzado: Bool { UserDefaults.standard.bool(forKey: "modoAvanzado") }

    static func generosElegidos(_ tipo: Tipo) -> Set<String> {
        let deSiempre: Set<String> = tipo == .pelicula ? ["thriller", "comedia", "animacion", "ciencia-ficcion"] : ["comedia", "crimen"]
        guard avanzado, let s = UserDefaults.standard.string(forKey: "generos-" + tipo.rawValue) else { return deSiempre }
        return Set(s.split(separator: ",").map(String.init))
    }

    static func alternarGenero(_ id: String, _ tipo: Tipo) {
        var s = generosElegidos(tipo)
        if s.remove(id) == nil { s.insert(id) }
        UserDefaults.standard.set(s.joined(separator: ","), forKey: "generos-" + tipo.rawValue)
    }

    private static func filasGenero(_ tipo: Tipo) -> [Fila] {
        let elegidos = generosElegidos(tipo)
        return generos.compactMap { g in
            guard elegidos.contains(g.id), let n = tipo == .pelicula ? g.pelicula : g.serie else { return nil }
            return genero("\(tipo.rawValue)-\(g.id)", g.nombre, tipo, n)
        }
    }

    private static func dia(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    static func cargar(_ fila: Fila, plataforma: Int? = nil, pagina: Int = 1) async throws -> [Titulo] {
        let crudos: [Titulo]
        if let lista = fila.aniList {
            let hallados = await AniList.lista(lista, fila.tipo)
            if hallados.count >= 5 { return pagina == 1 ? hallados : [] }
        }
        if fila.tendencia {
            if pagina == 1, let delMes = await Trakt.masVistoMes(fila.tipo), delMes.count >= 8 { return delMes }
            crudos = try await TMDB.tendencias(fila.tipo, pagina: pagina)
        } else {
            crudos = try await TMDB.descubrir(fila.tipo, parametros(fila, plataforma, pagina))
        }
        return crudos.filter { t in
            guard t.poster != nil, t.sinopsis != nil else { return false }
            // En Series no sale el anime: va en su apartado.
            if fila.tipo == .serie && !fila.anime { return !t.esAnime && !t.generos.contains { [10763, 10764, 10767].contains($0) } }
            return true
        }
    }

    private static func parametros(_ fila: Fila, _ plataforma: Int?, _ pagina: Int) -> [String: String] {
        let pelicula = fila.tipo == .pelicula
        let hoy = Date()
        let cal = Calendar(identifier: .gregorian)
        var p: [String: String] = ["page": String(pagina), "sort_by": fila.orden, "include_adult": "false"]
        if let plataforma, !fila.anime {
            p["watch_region"] = "ES"
            p["with_watch_monetization_types"] = "flatrate"
            p["with_watch_providers"] = String(plataforma)
        }
        if let dias = fila.estrenoDias {
            let campo = pelicula ? "primary_release_date" : "first_air_date"
            p[campo + ".gte"] = dia(cal.date(byAdding: .day, value: -dias, to: hoy) ?? hoy)
            p[campo + ".lte"] = dia(hoy)
        }
        if fila.temporadaAnime {
            // El trimestre en curso, y sin las series que llevan más de 15 años.
            let anio = cal.component(.year, from: hoy)
            let mes = (cal.component(.month, from: hoy) - 1) / 3 * 3 + 1
            let inicio = cal.date(from: DateComponents(year: anio, month: mes, day: 1)) ?? hoy
            p["air_date.gte"] = dia(inicio)
            p["air_date.lte"] = dia(cal.date(byAdding: DateComponents(month: 3, day: -1), to: inicio) ?? hoy)
            p["first_air_date.gte"] = dia(cal.date(byAdding: .year, value: -15, to: hoy) ?? hoy)
        }
        if pelicula && avanzado && UserDefaults.standard.bool(forKey: "soloDigital") {
            p["with_release_type"] = "4|5|6"
            p["release_date.lte"] = dia(hoy)
        }
        if !pelicula && !fila.anime { p["without_genres"] = "10763,10764,10767" }
        p.merge(fila.extra) { $1 }
        return p
    }
}

/// Las listas de anime de AniList, con su ficha en castellano de TMDB.
enum AniList {
    private static let consulta = "query($season:MediaSeason,$seasonYear:Int,$sort:[MediaSort],$format:[MediaFormat],$minPop:Int){Page(page:1,perPage:30){media(type:ANIME,isAdult:false,countryOfOrigin:\"JP\",season:$season,seasonYear:$seasonYear,sort:$sort,format_in:$format,popularity_greater:$minPop){id title{romaji english native}}}}"
    private static let marcaTemporada = Rx("(?i)\\s*(: .*|season \\d+.*|\\d+(st|nd|rd|th) season.*|part \\d+.*|cour \\d+.*|final season.*|\\s(ii|iii|iv|v)$|\\s\\d$)")

    private actor Memoria {
        private var listas: [String: [Titulo]] = [:]
        func leer(_ k: String) -> [Titulo]? { listas[k] }
        func guardar(_ k: String, _ v: [Titulo]) { listas[k] = v }
    }
    private static let memoria = Memoria()

    static func lista(_ nombre: String, _ tipo: Tipo) async -> [Titulo] {
        let clave = nombre + Fechas.dia(Date())
        if let x = await memoria.leer(clave) { return x }
        var v: [String: Any] = [:]
        let cal = Calendar(identifier: .gregorian)
        switch nombre {
        case "temporada":
            v = ["season": ["WINTER", "SPRING", "SUMMER", "FALL"][(cal.component(.month, from: Date()) - 1) / 3],
                 "seasonYear": cal.component(.year, from: Date()), "sort": ["POPULARITY_DESC"], "format": ["TV", "ONA"]]
        case "tendencias": v = ["sort": ["TRENDING_DESC"], "format": ["TV", "ONA"]]
        case "mejores": v = ["sort": ["SCORE_DESC"], "format": ["TV"], "minPop": 100_000]
        default: v = ["sort": ["SCORE_DESC"], "format": ["MOVIE"], "minPop": 50_000]
        }
        guard let url = URL(string: "https://graphql.anilist.co"),
              let cuerpo = try? JSONSerialization.data(withJSONObject: ["query": consulta, "variables": v]) else { return [] }
        var p = URLRequest(url: url)
        p.httpMethod = "POST"
        p.httpBody = cuerpo
        p.timeoutInterval = 8
        p.setValue("application/json", forHTTPHeaderField: "Content-Type")
        guard let (d, _) = try? await URLSession.shared.data(for: p) else { return [] }
        let obras = J(datos: d)["data"]["Page"]["media"].lista
        var hallados: [Int: Titulo] = [:]
        await withTaskGroup(of: (Int, Titulo?).self) { grupo in
            for (i, o) in obras.enumerated() {
                let nombres = [o["title"]["english"].texto, o["title"]["romaji"].texto, o["title"]["native"].texto].compactMap { $0 }
                grupo.addTask { (i, await enTMDB(nombres, tipo)) }
            }
            for await (i, t) in grupo { hallados[i] = t }
        }
        var vistos = Set<Int>()
        let orden = hallados.keys.sorted().compactMap { hallados[$0] }.filter { vistos.insert($0.tmdb).inserted }
        if orden.count >= 5 { await memoria.guardar(clave, orden) }
        return orden
    }

    private static func enTMDB(_ nombres: [String], _ tipo: Tipo) async -> Titulo? {
        for n in nombres {
            let corto = tipo == .serie ? marcaTemporada.quitar(n).limpio : n
            guard let r = try? await TMDB.buscar(corto, tipo) else { continue }
            if let t = r.first(where: { $0.esAnime && $0.sinopsis != nil }) { return t }
        }
        return nil
    }
}

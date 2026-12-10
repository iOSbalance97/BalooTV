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
        genero("p-thriller", "Thriller", .pelicula, 53), genero("p-comedia", "Comedia", .pelicula, 35),
        genero("p-animacion", "Animación", .pelicula, 16), genero("p-ficcion", "Ciencia ficción", .pelicula, 878),
        genero("p-terror", "Terror", .pelicula, 27),
    ]
    static let series: [Fila] = [
        Fila(id: "s-estrenos", nombre: "Estrenos", tipo: .serie,
             extra: ["vote_count.gte": "50", "without_genres": "10763,10764,10766,10767"], estrenoDias: 120),
        Fila(id: "s-visto", nombre: "Lo más visto", tipo: .serie, tendencia: true),
        Fila(id: "s-espanol", nombre: "Series españolas", tipo: .serie, extra: ["with_origin_country": "ES", "vote_count.gte": "50"]),
        Fila(id: "s-top", nombre: "Imprescindibles", tipo: .serie, orden: "vote_average.desc", extra: ["vote_count.gte": "2000"]),
        genero("s-comedia", "Comedia", .serie, 35), genero("s-crimen", "Crimen", .serie, 80),
    ]
    static let filasAnime: [Fila] = [
        Fila(id: "a-temporada", nombre: "De esta temporada", tipo: .serie, extra: anime(["without_genres": "10762"]), temporadaAnime: true, anime: true),
        Fila(id: "a-visto", nombre: "Populares", tipo: .serie, extra: anime(["without_genres": "10762", "vote_count.gte": "200"]), anime: true),
        Fila(id: "a-top", nombre: "Imprescindibles", tipo: .serie, orden: "vote_average.desc", extra: anime(["without_genres": "10762", "vote_count.gte": "1000"]), anime: true),
        Fila(id: "a-peliculas", nombre: "Películas de anime", tipo: .pelicula, orden: "vote_average.desc", extra: anime(["vote_count.gte": "500", "with_runtime.gte": "40"]), anime: true),
    ]

    static func filas(_ p: Portada, plataforma: Int?) -> [Fila] {
        switch p {
        case .peliculas: return peliculas.filter { plataforma == nil || !$0.tendencia }
        case .series: return series.filter { plataforma == nil || !$0.tendencia }
        case .anime: return filasAnime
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
        if fila.tendencia {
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
        if !pelicula && !fila.anime { p["without_genres"] = "10763,10764,10767" }
        p.merge(fila.extra) { $1 }
        return p
    }
}

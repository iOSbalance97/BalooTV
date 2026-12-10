import Foundation

enum ErrorTMDB: LocalizedError {
    case sinClave, claveMala, respuesta(Int)
    var errorDescription: String? {
        switch self {
        case .sinClave: return "Falta la clave de TMDB. Ponla en Ajustes."
        case .claveMala: return "TMDB no acepta la clave. Revísala en Ajustes."
        case .respuesta(let c): return "TMDB respondió con el error \(c)."
        }
    }
}

/// Cliente de TMDB en castellano de España.
enum TMDB {
    static func imagen(_ ruta: String?, _ ancho: String = "w342") -> URL? {
        guard let ruta else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/\(ancho)\(ruta)")
    }

    private static let decodificador: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    private static func datos(_ ruta: String, _ parametros: [String: String]) async throws -> Any {
        try JSONSerialization.jsonObject(with: try await bajar(ruta, parametros))
    }

    private static func pedir<T: Decodable>(_ ruta: String, _ parametros: [String: String] = [:]) async throws -> T {
        try decodificador.decode(T.self, from: try await bajar(ruta, parametros))
    }

    private static func bajar(_ ruta: String, _ parametros: [String: String]) async throws -> Data {
        let clave = Almacen.claveTMDB
        guard !clave.isEmpty else { throw ErrorTMDB.sinClave }
        var c = URLComponents(string: "https://api.themoviedb.org/3/\(ruta)")!
        var q = parametros
        if q["language"] == nil { q["language"] = "es-ES" }
        // La clave corta (v3) va en la dirección; el token largo (v4), en la cabecera.
        let token = clave.hasPrefix("eyJ")
        if !token { q["api_key"] = clave }
        c.queryItems = q.map { URLQueryItem(name: $0.key, value: $0.value) }
        var peticion = URLRequest(url: c.url!)
        peticion.timeoutInterval = 15
        if token { peticion.setValue("Bearer \(clave)", forHTTPHeaderField: "Authorization") }
        let (datos, r) = try await URLSession.shared.data(for: peticion)
        let codigo = (r as? HTTPURLResponse)?.statusCode ?? 0
        if codigo == 401 { throw ErrorTMDB.claveMala }
        guard (200..<300).contains(codigo) else { throw ErrorTMDB.respuesta(codigo) }
        return datos
    }

    // MARK: lo que responde TMDB

    private struct Pagina: Decodable { let results: [TituloDTO] }
    private struct TituloDTO: Decodable {
        let id: Int
        let title: String?
        let name: String?
        let posterPath: String?
        let backdropPath: String?
        let overview: String?
        let voteAverage: Double?
        let releaseDate: String?
        let firstAirDate: String?
        let genreIds: [Int]?
        let originalLanguage: String?
        let popularity: Double?

        func titulo(_ tipo: Tipo) -> Titulo {
            let fecha = releaseDate ?? firstAirDate ?? ""
            return Titulo(tmdb: id, tipo: tipo, nombre: title ?? name ?? "", poster: posterPath, fondo: backdropPath,
                          sinopsis: (overview ?? "").isEmpty ? nil : overview, nota: voteAverage,
                          anio: fecha.count >= 4 ? String(fecha.prefix(4)) : nil,
                          generos: genreIds ?? [], idioma: originalLanguage)
        }
    }
    private struct TemporadaDTO: Decodable {
        struct Ep: Decodable { let episodeNumber: Int; let name: String?; let overview: String?; let stillPath: String?; let airDate: String? }
        let episodes: [Ep]
    }

    // MARK: peticiones

    static func descubrir(_ tipo: Tipo, _ parametros: [String: String]) async throws -> [Titulo] {
        let p: Pagina = try await pedir("discover/\(tipo.rawValue)", parametros)
        return p.results.map { $0.titulo(tipo) }
    }

    static func tendencias(_ tipo: Tipo, pagina: Int) async throws -> [Titulo] {
        let p: Pagina = try await pedir("trending/\(tipo.rawValue)/week", ["page": String(pagina)])
        return p.results.map { $0.titulo(tipo) }
    }

    static func buscar(_ texto: String, _ tipo: Tipo) async throws -> [Titulo] {
        let p: Pagina = try await pedir("search/\(tipo.rawValue)", ["query": texto, "include_adult": "false"])
        return p.results.filter { $0.posterPath != nil }
            .sorted { ($0.popularity ?? 0) > ($1.popularity ?? 0) }
            .map { $0.titulo(tipo) }
    }

    /// Cualquier respuesta de TMDB, sin definirla.
    static func crudo(_ ruta: String, _ parametros: [String: String] = [:]) async throws -> J {
        J(try await datos(ruta, parametros))
    }

    static func titulo(_ j: J, _ tipo: Tipo) -> Titulo? {
        guard let id = j["id"].entero, let nombre = j["title"].texto ?? j["name"].texto else { return nil }
        let fecha = j["release_date"].texto ?? j["first_air_date"].texto ?? ""
        let generos = j["genre_ids"].hay ? j["genre_ids"].lista.compactMap { $0.entero } : j["genres"].lista.compactMap { $0["id"].entero }
        return Titulo(tmdb: id, tipo: tipo, nombre: nombre, poster: j["poster_path"].texto, fondo: j["backdrop_path"].texto,
                      sinopsis: j["overview"].texto, nota: j["vote_average"].doble,
                      anio: fecha.count >= 4 ? String(fecha.prefix(4)) : nil, generos: generos, idioma: j["original_language"].texto)
    }

    static func ficha(_ tipo: Tipo, _ id: Int) async throws -> Ficha {
        let anexos = "external_ids,credits,recommendations,videos,watch/providers" + (tipo == .pelicula ? ",keywords" : "")
        let j = try await crudo("\(tipo.rawValue)/\(id)", ["append_to_response": anexos, "include_video_language": "es,en"])
        guard let t = titulo(j, tipo) else { throw ErrorTMDB.respuesta(404) }
        let temporadas = j["seasons"].lista.compactMap { x -> Ficha.Temporada? in
            guard let n = x["season_number"].entero, n > 0 else { return nil }
            return Ficha.Temporada(numero: n, estreno: x["air_date"].texto.flatMap { Fechas.dia($0) })
        }
        let videos = j["videos"]["results"].lista.filter { $0["site"].texto == "YouTube" && $0["type"].texto == "Trailer" }
        let trailer = (videos.first { $0["iso_639_1"].texto == "es" } ?? videos.first)?["key"].texto
        let plataformas = j["watch/providers"]["results"]["ES"]["flatrate"].lista.compactMap { x -> (nombre: String, logo: String)? in
            guard let n = x["provider_name"].texto, let l = x["logo_path"].texto else { return nil }
            return (nombre: n, logo: l)
        }
        let claves = j["keywords"]["keywords"].lista.compactMap { $0["id"].entero }
        var escena: String?
        if claves.contains(179430) { escena = "Escena después de los créditos" } else if claves.contains(179431) { escena = "Escena durante los créditos" }
        return Ficha(titulo: t, imdb: j["external_ids"]["imdb_id"].texto, generos: j["genres"].lista.compactMap { $0["name"].texto },
                     minutos: j["runtime"].entero ?? j["episode_run_time"].lista.first?.entero, temporadas: temporadas,
                     reparto: j["credits"]["cast"].lista.prefix(6).compactMap { $0["name"].texto },
                     parecidos: j["recommendations"]["results"].lista.compactMap { titulo($0, tipo) }.filter { $0.poster != nil },
                     original: j["original_title"].texto ?? j["original_name"].texto,
                     coleccion: j["belongs_to_collection"]["id"].entero,
                     trailer: trailer.flatMap { URL(string: "https://www.youtube.com/watch?v=\($0)") },
                     plataformas: Array(plataformas.prefix(5)), poscreditos: escena)
    }

    /// Las películas de una saga, por orden de estreno.
    static func saga(_ id: Int) async -> [Titulo] {
        guard let j = try? await crudo("collection/\(id)") else { return [] }
        return j["parts"].lista.compactMap { titulo($0, .pelicula) }.filter { $0.poster != nil }.sorted { ($0.anio ?? "9999") < ($1.anio ?? "9999") }
    }

    static func temporada(_ id: Int, _ numero: Int) async throws -> [Episodio] {
        let t: TemporadaDTO = try await pedir("tv/\(id)/season/\(numero)")
        return t.episodes.map { x in
            Episodio(temporada: numero, numero: x.episodeNumber, nombre: x.name ?? "Episodio \(x.episodeNumber)",
                     sinopsis: x.overview, imagen: imagen(x.stillPath, "w300")?.absoluteString, fecha: x.airDate.flatMap { Fechas.dia($0) })
        }
    }
}

/// Lo que el motor de fuentes necesita saber de TMDB: los títulos, si ha salido en casa y si hay otra igual.
enum Datos {
    static func peticion(_ p: Pedido) async -> Peticion {
        let t = p.titulo, serie = t.tipo == .serie
        var q = Peticion(es: t.nombre, anio: t.anio.flatMap { Int($0) }, temporada: p.temporada, episodio: p.episodio,
                         minutos: p.minutos, anime: t.esAnime && !UserDefaults.standard.bool(forKey: "animeCastellano"))
        q.homonimos = !serie
        let anexos = serie ? "translations" : "translations,release_dates"
        guard let j = try? await TMDB.crudo("\(t.tipo.rawValue)/\(t.tmdb)", ["language": "en-US", "append_to_response": anexos]) else { return q }
        q.en = j["title"].texto ?? j["name"].texto
        q.original = j["original_title"].texto ?? j["original_name"].texto
        if q.minutos == nil { q.minutos = j["runtime"].entero }
        for x in j["translations"]["translations"].lista where x["iso_639_1"].texto == "es" && x["iso_3166_1"].texto == "MX" {
            q.mx = x["data"]["title"].texto ?? x["data"]["name"].texto
        }
        if serie { return q }
        let hoy = Date()
        var casa: [Date] = [], cines: [Date] = []
        for pais in j["release_dates"]["results"].lista {
            for f in pais["release_dates"].lista {
                guard let n = f["type"].entero, let d = f["release_date"].texto.flatMap({ Fechas.dia($0) }) else { continue }
                if n >= 4 { casa.append(d) } else if n >= 2 { cines.append(d) }
            }
        }
        if casa.contains(where: { $0 <= hoy }) {
            q.enCasa = true
        } else if let primero = cines.min() {
            q.enCasa = primero < hoy.addingTimeInterval(-120 * 86400)
        }
        if let b = try? await TMDB.crudo("search/movie", ["query": t.nombre]) {
            let mios = [t.nombre.enPalabras, q.original?.enPalabras ?? ""]
            q.homonimos = b["results"].lista.contains { x in
                guard x["id"].entero != t.tmdb, (x["vote_count"].entero ?? 0) >= 50 else { return false }
                return mios.contains((x["title"].texto ?? "").enPalabras)
            }
        }
        return q
    }
}

/// Cinemeta: la numeración de episodios que usan los addons (en anime no siempre es la de TMDB).
enum Cinemeta {
    private struct Respuesta: Decodable { let meta: Meta? }
    private struct Meta: Decodable { let videos: [Video]? }
    private struct Video: Decodable {
        let season: Int?
        let episode: Int?
        let number: Int?
        let name: String?
        let title: String?
        let overview: String?
        let thumbnail: String?
        let released: String?
    }

    /// La nota de IMDb.
    static func nota(_ imdb: String, _ tipo: Tipo) async -> Double? {
        guard let (j, _) = await Red.json("https://v3-cinemeta.strem.io/meta/\(tipo.stremio)/\(imdb).json") else { return nil }
        return j["meta"]["imdbRating"].doble
    }

    static func episodios(_ imdb: String) async -> [Episodio] {
        guard let url = URL(string: "https://v3-cinemeta.strem.io/meta/series/\(imdb).json") else { return [] }
        var p = URLRequest(url: url)
        p.timeoutInterval = 10
        guard let (datos, _) = try? await URLSession.shared.data(for: p),
              let r = try? JSONDecoder().decode(Respuesta.self, from: datos) else { return [] }
        let lista: [Episodio] = (r.meta?.videos ?? []).compactMap { v in
            guard let t = v.season, t > 0, let n = v.episode ?? v.number else { return nil }
            return Episodio(temporada: t, numero: n, nombre: v.name ?? v.title ?? "Episodio \(n)", sinopsis: v.overview, imagen: v.thumbnail, fecha: Fechas.leer(v.released))
        }
        return lista.sorted { ($0.temporada, $0.numero) < ($1.temporada, $1.numero) }
    }
}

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

    private static func pedir<T: Decodable>(_ ruta: String, _ parametros: [String: String] = [:], como: T.Type = T.self) async throws -> T {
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
        return try decodificador.decode(T.self, from: datos)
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
    private struct FichaDTO: Decodable {
        struct Genero: Decodable { let id: Int; let name: String }
        struct Temporada: Decodable { let seasonNumber: Int }
        struct Ids: Decodable { let imdbId: String? }
        struct Persona: Decodable { let name: String }
        struct Reparto: Decodable { let cast: [Persona]? }
        let id: Int
        let title: String?
        let name: String?
        let originalTitle: String?
        let originalName: String?
        let posterPath: String?
        let backdropPath: String?
        let overview: String?
        let voteAverage: Double?
        let releaseDate: String?
        let firstAirDate: String?
        let originalLanguage: String?
        let runtime: Int?
        let genres: [Genero]?
        let seasons: [Temporada]?
        let externalIds: Ids?
        let credits: Reparto?
        let recommendations: Pagina?
    }
    private struct TemporadaDTO: Decodable {
        struct Ep: Decodable { let episodeNumber: Int; let name: String?; let overview: String?; let stillPath: String? }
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

    static func ficha(_ tipo: Tipo, _ id: Int) async throws -> Ficha {
        let f: FichaDTO = try await pedir("\(tipo.rawValue)/\(id)", ["append_to_response": "external_ids,credits,recommendations"])
        let fecha = f.releaseDate ?? f.firstAirDate ?? ""
        let sinopsis = f.overview ?? ""
        let titulo = Titulo(tmdb: f.id, tipo: tipo, nombre: f.title ?? f.name ?? "", poster: f.posterPath, fondo: f.backdropPath,
                            sinopsis: sinopsis.isEmpty ? nil : sinopsis, nota: f.voteAverage,
                            anio: fecha.count >= 4 ? String(fecha.prefix(4)) : nil,
                            generos: (f.genres ?? []).map { $0.id }, idioma: f.originalLanguage)
        let imdb = f.externalIds?.imdbId
        return Ficha(titulo: titulo, imdb: (imdb ?? "").isEmpty ? nil : imdb,
                     generos: (f.genres ?? []).map { $0.name }, minutos: f.runtime,
                     temporadas: (f.seasons ?? []).map { $0.seasonNumber }.filter { $0 > 0 },
                     reparto: (f.credits?.cast ?? []).prefix(6).map { $0.name },
                     parecidos: (f.recommendations?.results ?? []).filter { $0.posterPath != nil }.map { $0.titulo(tipo) },
                     original: f.originalTitle ?? f.originalName)
    }

    static func temporada(_ id: Int, _ numero: Int) async throws -> [Episodio] {
        let t: TemporadaDTO = try await pedir("tv/\(id)/season/\(numero)")
        return t.episodes.map {
            Episodio(temporada: numero, numero: $0.episodeNumber, nombre: $0.name ?? "Episodio \($0.episodeNumber)",
                     sinopsis: $0.overview, imagen: imagen($0.stillPath, "w300")?.absoluteString)
        }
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
    }

    static func episodios(_ imdb: String) async -> [Episodio] {
        guard let url = URL(string: "https://v3-cinemeta.strem.io/meta/series/\(imdb).json") else { return [] }
        var p = URLRequest(url: url)
        p.timeoutInterval = 10
        guard let (datos, _) = try? await URLSession.shared.data(for: p),
              let r = try? JSONDecoder().decode(Respuesta.self, from: datos) else { return [] }
        let lista: [Episodio] = (r.meta?.videos ?? []).compactMap { v in
            guard let t = v.season, t > 0, let n = v.episode ?? v.number else { return nil }
            return Episodio(temporada: t, numero: n, nombre: v.name ?? v.title ?? "Episodio \(n)", sinopsis: v.overview, imagen: v.thumbnail)
        }
        return lista.sorted { ($0.temporada, $0.numero) < ($1.temporada, $1.numero) }
    }
}

import Foundation

enum Tipo: String, Codable, Hashable {
    case pelicula = "movie"
    case serie = "tv"
    /// Cómo lo llaman los addons de Stremio.
    var stremio: String { self == .pelicula ? "movie" : "series" }
    /// Cómo lo llama Trakt en las listas.
    var trakt: String { self == .pelicula ? "movies" : "shows" }
}

struct Titulo: Codable, Identifiable, Hashable {
    let tmdb: Int
    let tipo: Tipo
    let nombre: String
    var poster: String?
    var fondo: String?
    var sinopsis: String?
    var nota: Double?
    var anio: String?
    var generos: [Int] = []
    var idioma: String?

    var id: String { "\(tipo.rawValue)-\(tmdb)" }
    var esAnime: Bool { generos.contains(16) && idioma == "ja" }

    // Una ficha es la misma aunque llegue con más o menos datos.
    static func == (a: Titulo, b: Titulo) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct Ficha {
    struct Temporada { let numero: Int; let estreno: Date? }
    let titulo: Titulo
    let imdb: String?
    let generos: [String]
    let minutos: Int?
    let temporadas: [Temporada]
    let reparto: [String]
    let parecidos: [Titulo]
    let original: String?
    let coleccion: Int?
    let trailer: URL?
    let plataformas: [(nombre: String, logo: String)]
    let poscreditos: String?
}

struct Episodio: Identifiable, Hashable {
    let temporada: Int
    let numero: Int
    var nombre: String
    var sinopsis: String?
    var imagen: String?
    var fecha: Date?
    var id: String { "\(temporada)x\(numero)" }
    var sinEmitir: Bool { (fecha ?? .distantPast) > Date() }
}

/// Lo que se quiere ver: un título y, si es serie, su episodio.
struct Pedido: Codable, Hashable {
    let titulo: Titulo
    var imdb: String?
    var temporada: Int?
    var episodio: Int?
    var nombreEpisodio: String?
    var minutos: Int?

    var clave: String {
        if let t = temporada, let e = episodio { return "\(titulo.id):\(t):\(e)" }
        return titulo.id
    }
    var etiqueta: String? {
        guard let t = temporada, let e = episodio else { return nil }
        return "T\(t) · E\(e)"
    }
    var rotulo: String { etiqueta.map { "\(titulo.nombre) · \($0)" } ?? titulo.nombre }

    static func == (a: Pedido, b: Pedido) -> Bool { a.clave == b.clave }
    func hash(into h: inout Hasher) { h.combine(clave) }
}

struct Progreso: Codable, Identifiable {
    var pedido: Pedido
    var segundos: Double
    var duracion: Double
    var fecha: Date
    /// Viene de Trakt: la duración es aproximada y se retoma por la parte vista.
    var deTrakt: Bool = false
    var playback: Int?

    var id: String { pedido.clave }
    var parte: Double { duracion > 0 ? min(1, segundos / duracion) : 0 }
    /// Trakt da por visto lo que pasa del 80 %, y la app igual.
    var terminado: Bool { parte >= 0.8 }
    var quedan: Int { Int(max(0, duracion - segundos) / 60) }
}

/// Algo visto, para el historial.
struct Visto: Codable, Identifiable {
    let id: String
    var trakt: Int?
    let pedido: Pedido
    let fecha: Date
}

/// El siguiente episodio de una serie, o uno que se emite.
struct Emision: Codable, Identifiable {
    let pedido: Pedido
    let fecha: Date
    var id: String { pedido.clave + Fechas.dia(fecha) }
}

struct FilaGuardada: Codable, Identifiable {
    let nombre: String
    var titulos: [Titulo]
    var id: String { nombre }
}

/// Una fuente que puso el usuario: la dirección de un addon, con o sin marcador de servicio.
struct Addon: Codable, Identifiable, Hashable {
    let plantilla: String
    let nombre: String
    let daEnlaces: Bool
    let daSubtitulos: Bool
    var id: String { plantilla }
}

struct Enlace: Identifiable {
    let id = UUID()
    let addon: String
    let nombre: String
    let detalle: String
    let url: URL
    var agente: String?
    var referer: String?
    var bytes: Int64?
    var hash: String?
    var grupo: String?
    var cache: Bool?
    var servicio: Servicio?

    var texto: String { nombre + "\n" + detalle }
}

struct SubtituloExterno: Identifiable, Hashable {
    let id = UUID()
    let idioma: String
    let url: URL
}

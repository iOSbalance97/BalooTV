import Foundation

enum Tipo: String, Codable, Hashable {
    case pelicula = "movie"
    case serie = "tv"
    /// Cómo lo llaman los addons de Stremio.
    var stremio: String { self == .pelicula ? "movie" : "series" }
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
}

struct Ficha {
    let titulo: Titulo
    let imdb: String?
    let generos: [String]
    let minutos: Int?
    let temporadas: [Int]
    let reparto: [String]
    let parecidos: [Titulo]
    let original: String?
}

struct Episodio: Identifiable, Hashable {
    let temporada: Int
    let numero: Int
    var nombre: String
    var sinopsis: String?
    var imagen: String?
    var id: String { "\(temporada)x\(numero)" }
}

/// Lo que se está viendo: un título y, si es serie, su episodio.
struct Pedido: Codable, Hashable {
    let titulo: Titulo
    let imdb: String
    var temporada: Int?
    var episodio: Int?

    var idStremio: String {
        if let t = temporada, let e = episodio { return "\(imdb):\(t):\(e)" }
        return imdb
    }
    var rotulo: String {
        if let t = temporada, let e = episodio { return "\(titulo.nombre) · \(t)x\(String(format: "%02d", e))" }
        return titulo.nombre
    }
}

struct Progreso: Codable, Identifiable {
    let pedido: Pedido
    var segundos: Double
    var duracion: Double
    var fecha: Date
    var id: String { pedido.idStremio }
    var parte: Double { duracion > 0 ? min(1, segundos / duracion) : 0 }
    var terminado: Bool { parte > 0.92 }
}

struct Addon: Codable, Identifiable, Hashable {
    /// Dirección sin `/manifest.json`.
    let base: String
    let nombre: String
    let daEnlaces: Bool
    let daSubtitulos: Bool
    var id: String { base }
}

struct Enlace: Identifiable {
    let id = UUID()
    let addon: String
    let nombre: String
    let detalle: String
    let url: URL
    let agente: String?
    let referer: String?
    let bytes: Int64?

    var texto: String { nombre + "\n" + detalle }
}

struct SubtituloExterno: Identifiable, Hashable {
    let id = UUID()
    let idioma: String
    let url: URL
}

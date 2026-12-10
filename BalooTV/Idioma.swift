import Foundation

enum Idioma: Int, Comparable {
    case castellano = 0, probable, dudoso, otro, latino
    static func < (a: Idioma, b: Idioma) -> Bool { a.rawValue < b.rawValue }

    var etiqueta: String? {
        switch self {
        case .castellano: return "Castellano"
        case .probable: return "Castellano (probable)"
        case .dudoso: return "Puede ser castellano"
        case .latino: return "Latino"
        case .otro: return nil
        }
    }
}

extension String {
    /// Minúsculas y sin acentos, como `normalizar` de BalooTV.
    var normalizado: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es_ES")).lowercased()
    }
    func casa(_ patron: String) -> Bool { range(of: patron, options: .regularExpression) != nil }
    func sin(_ patron: String) -> String { replacingOccurrences(of: patron, with: " ", options: .regularExpression) }
}

/// Las reglas de idioma de BalooTV (`ClasificadorIdioma.kt`), resumidas.
enum Clasificador {
    private static let subtitulos = #"\b(multi ?)?(subs?|subtitles|subtitulos|subtitulado)\b[)\]]?\s*[(\[][^)\]]*[)\]]|💬[^/\n|]*"#
    private static let subCastellano = #"\b(subs?|subtitulos|subtitulad[oa])\b[^a-z0-9]{0,3}((en|al|in)\s+)?(castellano|cast)\b"#
    private static let latino = #"\b(lat|latino|latam|latinoamerica|es-419)\b|🇲🇽"#
    private static let explicito = #"castellano|(?<!dream )\bcast\b"#
    private static let castellano = #"castellano|(?<!dream )\bcast\b|\[esp\]|\besp\b"#
    private static let espanol = #"\bspanish\b|\bespanol\b|\bspa\b|🇪🇸"#
    private static let otras = #"\b(english|eng|french|fre|fra|german|ger|deu|italian|ita|portuguese|por|russian|rus|japanese|jpn|hindi|multi|dubs?)\b"#
    private static let plataforma = #"\bweb\b|web-?dl|webrip|webmux|dlmux|\b(amzn|nf|dsnp|hmax|atvp|cr)\b"#

    static func idioma(_ texto: String) -> Idioma {
        let t = texto.normalizado.sin(subtitulos).sin(subCastellano)
        let cast = t.casa(castellano), spa = t.casa(espanol)
        if t.casa(latino) {
            if t.casa(explicito) { return .probable }
            return cast || spa ? .dudoso : .latino
        }
        if t.casa(explicito) { return .castellano }
        if cast { return .probable }
        if spa { return t.casa(otras) && t.casa(plataforma) ? .dudoso : .probable }
        if t.casa(#"\bdual\b"#) { return .dudoso }
        return .otro
    }

    static func alto(_ texto: String) -> Int {
        let t = texto.normalizado
        if t.casa(#"\b(2160p|4k|uhd)"#) { return 2160 }
        if t.casa(#"\b1080[pi]\b"#) { return 1080 }
        if t.casa(#"\b720p\b"#) { return 720 }
        if t.casa(#"\b(576|480)p\b"#) { return 480 }
        return 0
    }

    /// Qué pista del fichero poner sola, por su nombre. nil: ninguna es claramente de España.
    static func pistaEspanola(_ nombres: [String]) -> Int? {
        func puntos(_ nombre: String) -> Int {
            let t = nombre.normalizado
            if t.casa(#"castellano|espana|\bspain\b|european|es-es"#) { return 3 }
            if t.casa(#"latin|\blat\b|latam|es-419|mexic"#) { return 0 }
            if t.casa(#"espanol|spanish|\bspa\b|\besp\b"#) { return 2 }
            return 0
        }
        let mejor = nombres.indices.max { (puntos(nombres[$0]), -$0) < (puntos(nombres[$1]), -$1) }
        guard let mejor, puntos(nombres[mejor]) > 0 else { return nil }
        return mejor
    }
}

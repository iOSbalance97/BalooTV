import Foundation

/// Los servicios que preparan los enlaces. Las fuentes llevan `{id}` donde va la clave de cada uno.
enum Servicio: String, CaseIterable, Codable, Identifiable {
    case torbox, realdebrid, premiumize, alldebrid
    var id: String { rawValue }
    var marcador: String { "{\(rawValue)}" }
    var nombre: String {
        switch self {
        case .torbox: return "TorBox"
        case .realdebrid: return "Real-Debrid"
        case .premiumize: return "Premiumize"
        case .alldebrid: return "AllDebrid"
        }
    }
    var siglas: String {
        switch self {
        case .torbox: return "TB"
        case .realdebrid: return "RD"
        case .premiumize: return "PM"
        case .alldebrid: return "AD"
        }
    }
    var donde: String {
        switch self {
        case .torbox: return "Está en tu cuenta de TorBox, en Ajustes › API."
        case .realdebrid: return "Está en real-debrid.com/apitoken."
        case .premiumize: return "Está en premiumize.me/account, en «API Key»."
        case .alldebrid: return "Está en alldebrid.com/apikeys, en «API key»."
        }
    }
}

struct ClaveEnUso {
    let servicio: Servicio
    let clave: String
}

/// Las claves guardadas, en el orden de prioridad del usuario.
enum Servicios {
    static var activos: [ClaveEnUso] {
        let guardado = (UserDefaults.standard.string(forKey: "ordenServicios") ?? "").split(separator: ",").compactMap { Servicio(rawValue: String($0)) }
        let todos = guardado + Servicio.allCases.filter { !guardado.contains($0) }
        return todos.compactMap { s in
            guard let c = Llavero.leer("servicio." + s.rawValue), !c.isEmpty else { return nil }
            return ClaveEnUso(servicio: s, clave: c)
        }
    }
    static func ordenar(_ lista: [Servicio]) {
        UserDefaults.standard.set(lista.map { $0.rawValue }.joined(separator: ","), forKey: "ordenServicios")
    }
    static func guardar(_ s: Servicio, _ clave: String?) {
        let orden = activos.map { $0.servicio }
        Llavero.guardar("servicio." + s.rawValue, clave?.limpio)
        ordenar(orden.contains(s) ? orden : orden + [s])
    }

    enum Estado: String {
        case funciona = "Funciona", caducada = "Cuenta caducada", mala = "No reconoce la clave", sinConexion = "Sin conexión"
    }

    /// Pregunta al servicio si la clave vale.
    static func estado(_ s: Servicio, _ clave: String) async -> Estado {
        let bearer = ["Authorization": "Bearer \(clave)"]
        let r: (J, Int)?
        switch s {
        case .torbox: r = await Red.json("https://api.torbox.app/v1/api/user/me", cabeceras: bearer)
        case .realdebrid: r = await Red.json("https://api.real-debrid.com/rest/1.0/user", cabeceras: bearer)
        case .premiumize:
            let c = clave.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? clave
            r = await Red.json("https://www.premiumize.me/api/account/info?apikey=\(c)")
        case .alldebrid: r = await Red.json("https://api.alldebrid.com/v4/user", cabeceras: bearer)
        }
        guard let (j, codigo) = r else { return .sinConexion }
        if codigo == 401 { return .mala }
        if codigo == 403 { return s == .realdebrid ? .caducada : .mala }
        if codigo == 429 || codigo >= 500 { return .sinConexion }
        func segun(_ d: Date?) -> Estado { (d ?? .distantPast) < Date().addingTimeInterval(-86400) ? .caducada : .funciona }
        switch s {
        case .torbox: return segun(Fechas.leer(j["data"]["premium_expires_at"].texto))
        case .realdebrid: return j["type"].texto == "premium" ? segun(Fechas.leer(j["expiration"].texto)) : .caducada
        case .premiumize:
            guard j["status"].texto == "success" else { return .mala }
            return segun(j["premium_until"].doble.map { Date(timeIntervalSince1970: $0) })
        case .alldebrid:
            guard j["status"].texto == "success" else { return (j["error"]["code"].texto ?? "").hasPrefix("AUTH_") ? .mala : .sinConexion }
            return j["data"]["user"]["isPremium"].si ? .funciona : .caducada
        }
    }
}

/// Direcciones de addon con marcadores: `{torbox}` tal cual, escapado o dentro de una configuración en base64.
enum Plantilla {
    private static let pareceBase64 = Rx("^[A-Za-z0-9_+-]{8,}={0,2}$")

    private static func decodificar(_ trozo: String) -> String? {
        guard pareceBase64.casa(trozo) else { return nil }
        var s = trozo.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/").replacingOccurrences(of: "=", with: "")
        while s.count % 4 != 0 { s += "=" }
        guard let d = Data(base64Encoded: s), let t = String(data: d, encoding: .utf8), !t.isEmpty else { return nil }
        // Solo si es texto de verdad.
        return t.unicodeScalars.allSatisfy { $0.value >= 32 || $0 == "\n" || $0 == "\t" } ? t : nil
    }

    private static func codificar(_ texto: String, como original: String) -> String {
        let estandar = Data(texto.utf8).base64EncodedString()
        let urlSegura = original.contains("-") || original.contains("_") || estandar.contains("/")
        if !urlSegura { return estandar }
        let s = estandar.replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        return original.hasSuffix("=") ? s : s.replacingOccurrences(of: "=", with: "")
    }

    private static func escapado(_ s: Servicio) -> String { "%7B\(s.rawValue)%7D" }

    private static func lleva(_ p: String, _ s: Servicio) -> Bool {
        if p.contains(s.marcador) || p.range(of: escapado(s), options: .caseInsensitive) != nil { return true }
        return p.components(separatedBy: "/").contains { decodificar($0)?.contains(s.marcador) == true }
    }

    /// El servicio cuya clave necesita; nil si ninguno.
    static func pide(_ p: String) -> Servicio? { Servicio.allCases.first { lleva(p, $0) } }

    private static func porTrozos(_ p: String, _ cambio: (String) -> String) -> String {
        p.components(separatedBy: "/").map { trozo in
            guard let t = decodificar(trozo) else { return trozo }
            let n = cambio(t)
            return n == t ? trozo : codificar(n, como: trozo)
        }.joined(separator: "/")
    }

    /// La misma fuente escrita para otro servicio; nil si no se sabe adaptar.
    static func variante(_ p: String, _ para: Servicio) -> String? {
        guard let de = pide(p) else { return nil }
        if de == para { return p }
        var r = p.replacingOccurrences(of: "\(de.rawValue)=\(de.marcador)", with: "\(para.rawValue)=\(para.marcador)")
        r = r.replacingOccurrences(of: "\(de.rawValue)=\(escapado(de))", with: "\(para.rawValue)=\(escapado(para))", options: .caseInsensitive)
        let a = de.siglas.lowercased(), b = para.siglas.lowercased()
        r = porTrozos(r) { t in
            guard t.contains(de.marcador), t.contains("\"c\":\"\(a)\"") else { return t }
            return t.replacingOccurrences(of: "\"c\":\"\(a)\"", with: "\"c\":\"\(b)\"").replacingOccurrences(of: de.marcador, with: para.marcador)
        }
        return lleva(r, de) || !lleva(r, para) ? nil : r
    }

    static func rellenar(_ p: String, _ c: ClaveEnUso) -> String {
        let directo = p.replacingOccurrences(of: c.servicio.marcador, with: c.clave)
            .replacingOccurrences(of: escapado(c.servicio), with: c.clave, options: .caseInsensitive)
        return porTrozos(directo) { $0.replacingOccurrences(of: c.servicio.marcador, with: c.clave) }
    }
}

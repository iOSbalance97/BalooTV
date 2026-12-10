import Foundation

/// Un cambio por subir a Trakt.
struct Operacion: Codable, Identifiable {
    var id = UUID()
    let ruta: String
    let metodo: String
    let cuerpo: Data?
    var fallos = 0
}

/// Trakt en los dos sentidos: lo que ves aquí sale en la tele, y al revés.
@MainActor
final class Trakt: ObservableObject {
    static let comun = Trakt()

    struct Sesion: Codable {
        var acceso: String
        var renovar: String
        var caduca: Date
        var usuario: String
    }
    struct Codigo {
        let codigo: String
        let url: URL
    }

    @Published private(set) var sesion: Sesion?
    @Published var codigo: Codigo?
    @Published var aviso: String?
    @Published var sincronizando = false
    weak var almacen: Almacen?
    private var espera: Task<Void, Never>?
    private var subiendo = false

    nonisolated static var clienteId: String { (UserDefaults.standard.string(forKey: "traktId") ?? "").limpio }
    private var secreto: String { Llavero.leer("traktSecreto") ?? "" }
    var vinculada: Bool { sesion != nil }

    private init() {
        if let s = Llavero.leer("trakt"), let x = try? JSONDecoder().decode(Sesion.self, from: Data(s.utf8)) { sesion = x }
    }

    private func guardar(_ s: Sesion?) {
        sesion = s
        Llavero.guardar("trakt", s.flatMap { try? JSONEncoder().encode($0) }.flatMap { String(data: $0, encoding: .utf8) })
    }

    // MARK: peticiones

    private enum Fallo: Error { case red, codigo(Int), sinSesion }

    private struct Respuesta {
        let j: J
        let paginas: Int
    }

    nonisolated private static func mandar(_ ruta: String, _ metodo: String, _ cuerpo: Data?, _ token: String?) async -> (Data, HTTPURLResponse)? {
        guard let url = URL(string: "https://api.trakt.tv/" + ruta) else { return nil }
        var p = URLRequest(url: url)
        p.httpMethod = metodo
        p.httpBody = cuerpo
        p.timeoutInterval = 20
        p.cachePolicy = .reloadIgnoringLocalCacheData
        p.setValue("application/json", forHTTPHeaderField: "Content-Type")
        p.setValue("2", forHTTPHeaderField: "trakt-api-version")
        p.setValue(clienteId, forHTTPHeaderField: "trakt-api-key")
        p.setValue("BalooTV", forHTTPHeaderField: "User-Agent")
        if let token { p.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        guard let (d, r) = try? await URLSession.shared.data(for: p), let h = r as? HTTPURLResponse else { return nil }
        return (d, h)
    }

    private func pedir(_ ruta: String, _ metodo: String = "GET", _ cuerpo: Data? = nil) async throws -> Respuesta {
        guard let s = sesion else { throw Fallo.sinSesion }
        if s.caduca < Date().addingTimeInterval(300) { await renovar() }
        guard var (d, h) = await Self.mandar(ruta, metodo, cuerpo, sesion?.acceso) else { throw Fallo.red }
        if h.statusCode == 401 {
            await renovar()
            guard let t = sesion?.acceso, let otra = await Self.mandar(ruta, metodo, cuerpo, t) else { throw Fallo.codigo(401) }
            (d, h) = otra
        }
        guard (200..<300).contains(h.statusCode) else { throw Fallo.codigo(h.statusCode) }
        return Respuesta(j: J(datos: d), paginas: Int(h.value(forHTTPHeaderField: "X-Pagination-Page-Count") ?? "") ?? 1)
    }

    private func leer(_ ruta: String) async -> [J] { (try? await pedir(ruta))?.j.lista ?? [] }

    private func renovar() async {
        guard let s = sesion else { return }
        let c: [String: Any] = ["refresh_token": s.renovar, "client_id": Self.clienteId, "client_secret": secreto,
                                "redirect_uri": "urn:ietf:wg:oauth:2.0:oob", "grant_type": "refresh_token"]
        guard let (d, h) = await Self.mandar("oauth/token", "POST", try? JSONSerialization.data(withJSONObject: c), nil) else { return }
        // Otra petición ya la renovó mientras tanto.
        guard sesion?.renovar == s.renovar else { return }
        if h.statusCode == 200 { tomar(J(datos: d), usuario: s.usuario) }
        else if [400, 401, 403].contains(h.statusCode) {
            guardar(nil)
            aviso = "Trakt ha cerrado la sesión. Vuelve a vincular en Ajustes."
        }
    }

    private func tomar(_ j: J, usuario: String) {
        guard let a = j["access_token"].texto, let r = j["refresh_token"].texto else { return }
        guardar(Sesion(acceso: a, renovar: r, caduca: Date().addingTimeInterval(j["expires_in"].doble ?? 86400), usuario: usuario))
    }

    // MARK: vincular

    func vincular() {
        espera?.cancel()
        aviso = nil
        espera = Task { await sondear() }
    }

    func cancelar() {
        espera?.cancel()
        codigo = nil
    }

    func desvincular() {
        cancelar()
        guardar(nil)
        almacen?.c.cola = []
    }

    private func sondear() async {
        let c = try? JSONSerialization.data(withJSONObject: ["client_id": Self.clienteId])
        guard let (d, h) = await Self.mandar("oauth/device/code", "POST", c, nil) else { aviso = "No hay conexión con Trakt."; return }
        let j = J(datos: d)
        guard h.statusCode == 200, let dispositivo = j["device_code"].texto, let usuario = j["user_code"].texto else {
            aviso = h.statusCode == 429 ? "Trakt pide esperar unos minutos." : "Trakt no da un código (error \(h.statusCode)). Revisa el Client ID."
            return
        }
        codigo = Codigo(codigo: usuario, url: URL(string: j["verification_url"].texto ?? "") ?? URL(string: "https://trakt.tv/activate")!)
        defer { codigo = nil }
        var cada = j["interval"].doble ?? 5
        let fin = Date().addingTimeInterval(j["expires_in"].doble ?? 600)
        let cuerpo = try? JSONSerialization.data(withJSONObject: ["code": dispositivo, "client_id": Self.clienteId, "client_secret": secreto])
        while Date() < fin {
            try? await Task.sleep(for: .seconds(cada))
            if Task.isCancelled { return }
            guard let (d, h) = await Self.mandar("oauth/device/token", "POST", cuerpo, nil) else { continue }
            switch h.statusCode {
            case 200:
                tomar(J(datos: d), usuario: "")
                if let r = try? await pedir("users/settings"), var s = sesion {
                    s.usuario = r.j["user"]["username"].texto ?? ""
                    guardar(s)
                }
                await sincronizar()
                return
            case 400: continue
            case 429: cada = min(60, cada + 5)
            case 401, 403: aviso = "Trakt no acepta el Client ID o el Client Secret."; return
            case 418: aviso = "Has rechazado la vinculación."; return
            default: aviso = "El código ya no vale. Pide otro."; return
            }
        }
        aviso = "El código ha caducado. Pide otro."
    }

    // MARK: escribir

    /// El cuerpo que espera Trakt para un título o un episodio.
    static func cuerpo(_ t: Titulo, _ temporada: Int? = nil, _ episodio: Int? = nil) -> [String: Any] {
        var x: [String: Any] = ["ids": ["tmdb": t.tmdb]]
        if let temporada, let episodio {
            let e: [String: Any] = ["number": episodio]
            let s: [String: Any] = ["number": temporada, "episodes": [e]]
            x["seasons"] = [s]
        }
        return [t.tipo.trakt: [x]]
    }

    func escribir(_ ruta: String, _ cuerpo: [String: Any]?, metodo: String = "POST") {
        guard vinculada else { return }
        almacen?.c.cola.append(Operacion(ruta: ruta, metodo: metodo, cuerpo: cuerpo.flatMap { try? JSONSerialization.data(withJSONObject: $0) }))
        Task { await subir() }
    }

    /// Sube lo pendiente, un cambio por segundo.
    private func subir() async {
        guard !subiendo, vinculada, let almacen else { return }
        subiendo = true
        defer { subiendo = false }
        while let op = almacen.c.cola.first(where: { $0.fallos < 3 }) {
            do {
                _ = try await pedir(op.ruta, op.metodo, op.cuerpo)
                almacen.c.cola.removeAll { $0.id == op.id }
            } catch Fallo.codigo(let n) {
                if n == 404 || n == 409 { almacen.c.cola.removeAll { $0.id == op.id } }
                else if n == 429 || n >= 500 { return }
                else if let i = almacen.c.cola.firstIndex(where: { $0.id == op.id }) { almacen.c.cola[i].fallos = n == 420 ? 3 : almacen.c.cola[i].fallos + 1 }
            } catch { return }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    func reintentar() {
        guard let almacen else { return }
        for i in almacen.c.cola.indices { almacen.c.cola[i].fallos = 0 }
        Task { await subir() }
    }

    /// Empezar, pausar o parar: así sale en Seguir viendo de la tele.
    func scrobble(_ accion: String, _ p: Pedido, _ parte: Double) {
        guard vinculada else { return }
        var c: [String: Any] = ["progress": min(100, max(0, parte * 100))]
        let ids: [String: Any] = ["ids": ["tmdb": p.titulo.tmdb]]
        if let t = p.temporada, let e = p.episodio {
            c["show"] = ids
            c["episode"] = ["season": t, "number": e]
        } else {
            c["movie"] = ids
        }
        guard let d = try? JSONSerialization.data(withJSONObject: c) else { return }
        Task {
            do { _ = try await pedir("scrobble/" + accion, "POST", d) } catch Fallo.red {
                // Sin red y ya visto: a la cola, para cuando vuelva.
                if accion == "stop" && parte >= 0.8 { escribir("sync/history", Self.cuerpo(p.titulo, p.temporada, p.episodio)) }
            } catch {}
        }
    }

    // MARK: leer

    nonisolated private static func minimo(_ j: J, _ tipo: Tipo) -> Titulo? {
        guard let id = j["ids"]["tmdb"].entero, let n = j["title"].texto else { return nil }
        return Titulo(tmdb: id, tipo: tipo, nombre: n, anio: j["year"].entero.map { String($0) })
    }

    private static var fichas: [String: Titulo] = [:]

    /// Cambia cada título por su ficha en castellano de TMDB.
    static func resolver(_ titulos: [Titulo]) async -> [String: Titulo] {
        var faltan: [Titulo] = []
        var ids = Set<String>()
        for t in titulos where fichas[t.id] == nil && ids.insert(t.id).inserted { faltan.append(t) }
        var i = 0
        while i < faltan.count {
            let tanda = Array(faltan[i..<min(i + 8, faltan.count)])
            i += 8
            await withTaskGroup(of: Titulo?.self) { g in
                for t in tanda {
                    g.addTask {
                        guard let j = try? await TMDB.crudo("\(t.tipo.rawValue)/\(t.tmdb)") else { return nil }
                        return TMDB.titulo(j, t.tipo)
                    }
                }
                for await t in g { if let t { fichas[t.id] = t } }
            }
        }
        return fichas
    }

    nonisolated static func masVistoMes(_ tipo: Tipo) async -> [Titulo]? {
        guard !clienteId.isEmpty, let (d, h) = await mandar("\(tipo.trakt)/watched/monthly?limit=40", "GET", nil, nil), h.statusCode == 200 else { return nil }
        let clave = tipo == .pelicula ? "movie" : "show"
        let l = J(datos: d).lista.compactMap { minimo($0[clave], tipo) }
        let f = await resolver(l)
        return l.compactMap { f[$0.id] }.filter { $0.poster != nil && $0.sinopsis != nil && !$0.esAnime }
    }

    /// Los episodios vistos de una serie, para su ficha.
    func vistosDe(_ t: Titulo, imdb: String) async {
        guard vinculada, let r = try? await pedir("shows/\(imdb)/progress/watched"), let almacen else { return }
        var claves = Set<String>()
        for s in r.j["seasons"].lista {
            guard let n = s["number"].entero else { continue }
            for e in s["episodes"].lista where e["completed"].si {
                if let k = e["number"].entero { claves.insert("\(t.id):\(n):\(k)") }
            }
        }
        if !claves.isSubset(of: almacen.c.vistos) { almacen.c.vistos.formUnion(claves) }
    }

    func sincronizar() async {
        guard vinculada, !sincronizando, let almacen else { return }
        sincronizando = true
        defer { sincronizando = false }
        await subir()
        let cola = almacen.c.cola
        guard let playback = try? await pedir("sync/playback?extended=full") else { return }

        // A medias.
        var remotos: [Progreso] = []
        for x in playback.j.lista {
            let pelicula = x["movie"].hay
            let o = pelicula ? x["movie"] : x["show"]
            guard let t = Self.minimo(o, pelicula ? .pelicula : .serie), let f = Fechas.leer(x["paused_at"].texto) else { continue }
            let e = x["episode"]
            if !pelicula && e["number"].entero == nil { continue }
            let n = x["id"].entero
            if cola.contains(where: { $0.ruta == "sync/playback/\(n ?? -1)" }) { continue }
            let min = (pelicula ? o["runtime"].doble : e["runtime"].doble) ?? o["runtime"].doble ?? 45
            let p = Pedido(titulo: t, imdb: o["ids"]["imdb"].texto, temporada: pelicula ? nil : e["season"].entero,
                           episodio: pelicula ? nil : e["number"].entero, nombreEpisodio: e["title"].texto, minutos: Int(min))
            let d = min * 60
            remotos.append(Progreso(pedido: p, segundos: d * (x["progress"].doble ?? 0) / 100, duracion: d, fecha: f, deTrakt: true, playback: n))
        }

        // Historial: entero la primera vez y luego solo lo nuevo.
        let ultima = almacen.c.historial.filter { $0.trakt != nil }.map { $0.fecha }.max()
        var nuevos: [Visto] = []
        var pagina = 1, paginas = 1
        repeat {
            var ruta = "sync/history?page=\(pagina)&limit=100&extended=full"
            if let u = ultima { ruta += "&start_at=" + Fechas.escribir(u) }
            guard let r = try? await pedir(ruta) else { break }
            paginas = r.paginas
            for x in r.j.lista {
                let pelicula = x["movie"].hay
                let o = pelicula ? x["movie"] : x["show"]
                guard let id = x["id"].entero, let t = Self.minimo(o, pelicula ? .pelicula : .serie), let f = Fechas.leer(x["watched_at"].texto) else { continue }
                let e = x["episode"]
                let p = Pedido(titulo: t, imdb: o["ids"]["imdb"].texto, temporada: pelicula ? nil : e["season"].entero,
                               episodio: pelicula ? nil : e["number"].entero, nombreEpisodio: e["title"].texto)
                nuevos.append(Visto(id: "t\(id)", trakt: id, pedido: p, fecha: f))
            }
            pagina += 1
        } while pagina <= min(paginas, 30)

        // Mi lista.
        var lista: [(Titulo, Date)]? = []
        for tipo in [Tipo.pelicula, .serie] {
            guard let r = try? await pedir("sync/watchlist/\(tipo.trakt)") else { lista = nil; break }
            for x in r.j.lista {
                if let t = Self.minimo(x[tipo == .pelicula ? "movie" : "show"], tipo) { lista?.append((t, Fechas.leer(x["listed_at"].texto) ?? .distantPast)) }
            }
        }
        // Esta semana.
        let ayer = Fechas.dia(Date().addingTimeInterval(-86400))
        var semana: [Emision] = []
        for x in await leer("calendars/my/shows/\(ayer)/8") {
            guard let t = Self.minimo(x["show"], .serie), let f = Fechas.leer(x["first_aired"].texto), f > Calendar.current.startOfDay(for: Date()) else { continue }
            let e = x["episode"]
            semana.append(Emision(pedido: Pedido(titulo: t, imdb: x["show"]["ids"]["imdb"].texto, temporada: e["season"].entero, episodio: e["number"].entero, nombreEpisodio: e["title"].texto), fecha: f))
        }
        // Series ocultas.
        var ocultas: [Titulo] = []
        for seccion in ["progress_watched", "dropped"] {
            ocultas += await leer("users/hidden/\(seccion)?type=show&limit=100").compactMap { Self.minimo($0["show"], .serie) }
        }

        let conFicha = await Self.resolver(remotos.map { $0.pedido.titulo } + (lista ?? []).map { $0.0 } + semana.map { $0.pedido.titulo } + nuevos.prefix(80).map { $0.pedido.titulo } + ocultas)
        func ficha(_ p: Pedido) -> Pedido {
            guard let t = conFicha[p.titulo.id] else { return p }
            return Pedido(titulo: t, imdb: p.imdb, temporada: p.temporada, episodio: p.episodio, nombreEpisodio: p.nombreEpisodio, minutos: p.minutos)
        }

        var n = almacen.c
        let remotosPorId = Dictionary(remotos.map { ($0.id, $0) }, uniquingKeysWith: { a, b in a.fecha > b.fecha ? a : b })
        // Lo que se quitó en otro aparato también se va de aquí.
        n.progreso.removeAll { $0.deTrakt && remotosPorId[$0.id] == nil }
        for (id, x) in remotosPorId {
            var r = x
            r.pedido = ficha(x.pedido)
            if let i = n.progreso.firstIndex(where: { $0.id == id }) {
                if n.progreso[i].fecha.addingTimeInterval(60) < r.fecha || n.progreso[i].deTrakt { n.progreso[i] = r } else { n.progreso[i].playback = r.playback }
            } else {
                n.progreso.append(r)
            }
        }
        let ya = Set(n.historial.map { $0.id })
        let porPoner = nuevos.filter { !ya.contains($0.id) }.map { Visto(id: $0.id, trakt: $0.trakt, pedido: ficha($0.pedido), fecha: $0.fecha) }
        // Lo que se vio aquí y ya llegó a Trakt vuelve con su número: se quita el apunte de aquí.
        n.historial.removeAll { v in v.trakt == nil && porPoner.contains { $0.pedido.clave == v.pedido.clave && abs($0.fecha.timeIntervalSince(v.fecha)) < 6 * 3600 } }
        n.historial = (porPoner + n.historial).sorted { $0.fecha > $1.fecha }
        n.vistos.formUnion(porPoner.map { $0.pedido.clave })
        if let lista, !cola.contains(where: { $0.ruta.hasPrefix("sync/watchlist") }) {
            n.lista = lista.sorted { $0.1 > $1.1 }.map { conFicha[$0.0.id] ?? $0.0 }
        }
        n.semana = semana.map { Emision(pedido: ficha($0.pedido), fecha: $0.fecha) }.sorted { $0.fecha < $1.fecha }
        if !cola.contains(where: { $0.ruta.hasPrefix("users/hidden") }) {
            var ids = Set<String>()
            n.ocultas = ocultas.filter { ids.insert($0.id).inserted }.map { conFicha[$0.id] ?? $0 }
        }
        almacen.c = n

        await siguientes(almacen)
        if almacen.c.diaIdeas != Fechas.dia(Date()) { await ideas(almacen) }
    }

    /// El episodio que toca de cada serie vista hace poco.
    private func siguientes(_ almacen: Almacen) async {
        let desde = Date().addingTimeInterval(-60 * 86400)
        let aMedias = Set(almacen.c.progreso.filter { !$0.terminado }.map { $0.pedido.titulo.id } + almacen.c.ocultas.map { $0.id })
        var ids = Set<String>()
        let series = almacen.c.historial.filter { $0.fecha > desde && $0.pedido.titulo.tipo == .serie && $0.pedido.imdb != nil && !aMedias.contains($0.pedido.titulo.id) && ids.insert($0.pedido.titulo.id).inserted }
        var lista: [Emision] = []
        for v in series.prefix(15) {
            guard let imdb = v.pedido.imdb, let r = try? await pedir("shows/\(imdb)/progress/watched?extended=full") else { continue }
            let e = r.j["next_episode"]
            guard let s = e["season"].entero, let k = e["number"].entero else { continue }
            if let f = Fechas.leer(e["first_aired"].texto), f > Date().addingTimeInterval(7 * 86400) { continue }
            lista.append(Emision(pedido: Pedido(titulo: v.pedido.titulo, imdb: imdb, temporada: s, episodio: k, nombreEpisodio: e["title"].texto), fecha: v.fecha))
        }
        almacen.c.siguientes = lista
    }

    /// Las filas de ideas, una vez al día, y las temporadas por estrenar.
    private func ideas(_ almacen: Almacen) async {
        func titulos(_ ruta: String, _ tipo: Tipo, _ clave: String? = nil) async -> [Titulo] {
            await leer(ruta).compactMap { x in Self.minimo(clave.map { x[$0] } ?? x, tipo) }
        }
        func mezcla(_ a: [Titulo], _ b: [Titulo]) -> [Titulo] {
            var r: [Titulo] = []
            for i in 0..<max(a.count, b.count) {
                if i < a.count { r.append(a[i]) }
                if i < b.count { r.append(b[i]) }
            }
            return r
        }
        let vistasP = await leer("sync/watched/movies"), vistasS = await leer("sync/watched/shows")
        let vistos = Set(vistasP.compactMap { Self.minimo($0["movie"], .pelicula)?.id } + vistasS.compactMap { Self.minimo($0["show"], .serie)?.id })
        almacen.c.vistos.formUnion(vistos.filter { $0.hasPrefix("movie") })
        var filas: [(String, [Titulo])] = []
        let recP = await titulos("recommendations/movies?limit=30&ignore_collected=true&ignore_watchlisted=true", .pelicula)
        let recS = await titulos("recommendations/shows?limit=30&ignore_collected=true&ignore_watchlisted=true", .serie)
        filas.append(("Para ti", mezcla(recP, recS)))
        // «Porque viste»: una película y una serie de lo último, distintas cada día.
        let dia = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        for tipo in [Tipo.pelicula, .serie] {
            var ids = Set<String>()
            let recientes = almacen.c.historial.filter { $0.pedido.titulo.tipo == tipo && $0.pedido.imdb != nil && $0.fecha > Date().addingTimeInterval(-42 * 86400) && ids.insert($0.pedido.titulo.id).inserted }
            guard !recientes.isEmpty else { continue }
            let s = recientes[dia % recientes.count].pedido
            filas.append(("Porque viste \(s.titulo.nombre)", await titulos("\(tipo.trakt)/\(s.imdb ?? "")/related?limit=20", tipo)))
        }
        for (nombre, periodo) in [("Lo más visto de la semana", "weekly"), ("Lo más visto del mes", "monthly")] {
            let p = await titulos("movies/watched/\(periodo)?limit=30", .pelicula, "movie"), s = await titulos("shows/watched/\(periodo)?limit=30", .serie, "show")
            filas.append((nombre, mezcla(p, s)))
        }
        var fuera = vistos.union(almacen.c.lista.map { $0.id }).union(almacen.c.progreso.map { $0.pedido.titulo.id })
        var listas: [FilaGuardada] = []
        for (nombre, ts) in filas {
            let elegidos = Array(ts.filter { !fuera.contains($0.id) }.prefix(10))
            if elegidos.count < 4 { continue }
            fuera.formUnion(elegidos.map { $0.id })
            listas.append(FilaGuardada(nombre: nombre, titulos: elegidos))
        }
        let f = await Self.resolver(listas.flatMap { $0.titulos })
        for i in listas.indices { listas[i].titulos = listas[i].titulos.compactMap { f[$0.id] }.filter { $0.poster != nil } }

        // Temporadas nuevas de lo que sigues.
        var ultimas: [String: (Titulo, Int)] = [:]
        for v in almacen.c.historial {
            guard let t = v.pedido.temporada else { continue }
            let k = v.pedido.titulo.id
            if ultimas[k] == nil { ultimas[k] = (v.pedido.titulo, t) } else if let u = ultimas[k], u.1 < t { ultimas[k] = (u.0, t) }
        }
        var estrenos: [Emision] = []
        var recientes: [(Titulo, Date)] = []
        for (_, x) in ultimas.prefix(40) {
            guard let j = try? await TMDB.crudo("tv/\(x.0.tmdb)"), let t = TMDB.titulo(j, .serie) else { continue }
            for s in j["seasons"].lista where s["season_number"].entero == x.1 + 1 {
                guard let d = s["air_date"].texto.flatMap({ Fechas.dia($0) }) else { continue }
                if d > Date() { estrenos.append(Emision(pedido: Pedido(titulo: t, temporada: x.1 + 1, episodio: 1), fecha: d)) }
                else if d > Date().addingTimeInterval(-42 * 86400) { recientes.append((t, d)) }
            }
        }
        if !recientes.isEmpty { listas.insert(FilaGuardada(nombre: "Ya está aquí la temporada nueva", titulos: recientes.sorted { $0.1 > $1.1 }.map { $0.0 }), at: 0) }
        var n = almacen.c
        n.estrenos = estrenos.sorted { $0.fecha < $1.fecha }
        if !listas.isEmpty {
            n.ideas = listas
            n.diaIdeas = Fechas.dia(Date())
        }
        almacen.c = n
    }
}

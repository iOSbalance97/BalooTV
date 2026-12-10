import Foundation
import SwiftUI

/// Todo lo que guarda la app, en un fichero dentro de su carpeta.
@MainActor
final class Almacen: ObservableObject {
    struct Contenido: Codable {
        var addons: [Addon] = []
        var lista: [Titulo] = []
        var progreso: [Progreso] = []
        var vistos: Set<String> = []
        var historial: [Visto] = []
        var siguientes: [Emision] = []
        var semana: [Emision] = []
        var estrenos: [Emision] = []
        var ideas: [FilaGuardada] = []
        var ocultas: [Titulo] = []
        var cola: [Operacion] = []
        var diaIdeas = ""
    }

    @Published var c = Contenido() { didSet { porGuardar() } }

    nonisolated static var claveTMDB: String { (UserDefaults.standard.string(forKey: "claveTMDB") ?? "").limpio }

    nonisolated static let carpeta: URL = {
        let u = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    private let fichero = Almacen.carpeta.appending(path: "balootv.json")
    private var espera: Task<Void, Never>?

    init() {
        if let d = try? Data(contentsOf: fichero), let x = try? JSONDecoder().decode(Contenido.self, from: d) { c = x }
    }

    /// Junta los cambios seguidos en una sola escritura.
    private func porGuardar() {
        espera?.cancel()
        espera = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { self?.guardar() }
        }
    }

    func guardar() {
        guard let d = try? JSONEncoder().encode(c) else { return }
        try? d.write(to: fichero, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    var addons: [Addon] { c.addons }

    func poner(_ a: Addon) {
        c.addons.removeAll { $0.plantilla == a.plantilla }
        c.addons.append(a)
    }

    // MARK: mi lista

    func enLista(_ t: Titulo) -> Bool { c.lista.contains { $0.id == t.id } }

    func alternar(_ t: Titulo) {
        let estaba = enLista(t)
        if estaba { c.lista.removeAll { $0.id == t.id } } else { c.lista.insert(t, at: 0) }
        Trakt.comun.escribir(estaba ? "sync/watchlist/remove" : "sync/watchlist", Trakt.cuerpo(t))
    }

    // MARK: seguir viendo

    /// Lo último a medias de cada título y el siguiente episodio de cada serie.
    var seguirViendo: [Tarjeta] {
        let fuera = Set(c.ocultas.map { $0.id })
        var ids = Set<String>()
        var todas = c.progreso.filter { !$0.terminado }.map { Tarjeta(pedido: $0.pedido, progreso: $0, fecha: $0.fecha) }
        todas.sort { $0.fecha > $1.fecha }
        todas = todas.filter { !fuera.contains($0.pedido.titulo.id) && ids.insert($0.pedido.titulo.id).inserted }
        for s in c.siguientes where !fuera.contains(s.pedido.titulo.id) && !c.vistos.contains(s.pedido.clave) {
            if ids.insert(s.pedido.titulo.id).inserted { todas.append(Tarjeta(pedido: s.pedido, progreso: nil, fecha: s.fecha)) }
        }
        return todas.sorted { $0.fecha > $1.fecha }
    }

    struct Tarjeta: Identifiable {
        let pedido: Pedido
        let progreso: Progreso?
        let fecha: Date
        var id: String { pedido.clave }
    }

    func avance(_ clave: String) -> Progreso? { c.progreso.first { $0.id == clave } }

    func apuntar(_ p: Pedido, segundos: Double, duracion: Double, siguiente: Pedido? = nil) {
        guard duracion > 60, segundos > 15 else { return }
        let x = Progreso(pedido: p, segundos: segundos, duracion: duracion, fecha: Date())
        var n = c
        n.progreso.removeAll { $0.id == p.clave }
        n.ocultas.removeAll { $0.id == p.titulo.id }
        if x.terminado {
            if n.vistos.insert(p.clave).inserted {
                n.historial.insert(Visto(id: UUID().uuidString, trakt: nil, pedido: p, fecha: Date()), at: 0)
            }
            n.siguientes.removeAll { $0.pedido.titulo.id == p.titulo.id }
            if let s = siguiente { n.siguientes.insert(Emision(pedido: s, fecha: Date()), at: 0) }
        } else {
            n.progreso.append(x)
        }
        if n.progreso.count > 500 { n.progreso.removeFirst(n.progreso.count - 500) }
        c = n
    }

    func quitarDeSeguir(_ t: Titulo) {
        for p in c.progreso where p.pedido.titulo.id == t.id {
            if let n = p.playback { Trakt.comun.escribir("sync/playback/\(n)", nil, metodo: "DELETE") }
        }
        c.progreso.removeAll { $0.pedido.titulo.id == t.id }
        c.siguientes.removeAll { $0.pedido.titulo.id == t.id }
        if t.tipo == .serie {
            c.ocultas.append(t)
            Trakt.comun.escribir("users/hidden/progress_watched", Trakt.cuerpo(t))
        }
    }

    func devolver(_ t: Titulo) {
        c.ocultas.removeAll { $0.id == t.id }
        Trakt.comun.escribir("users/hidden/progress_watched/remove", Trakt.cuerpo(t))
    }

    // MARK: visto

    func visto(_ clave: String) -> Bool { c.vistos.contains(clave) }

    func marcar(_ p: Pedido, _ si: Bool) {
        if si {
            c.vistos.insert(p.clave)
            c.historial.insert(Visto(id: UUID().uuidString, trakt: nil, pedido: p, fecha: Date()), at: 0)
            c.progreso.removeAll { $0.id == p.clave }
            c.siguientes.removeAll { $0.pedido.clave == p.clave }
        } else {
            c.vistos.remove(p.clave)
            c.historial.removeAll { $0.pedido.clave == p.clave }
        }
        Trakt.comun.escribir(si ? "sync/history" : "sync/history/remove", Trakt.cuerpo(p.titulo, p.temporada, p.episodio))
    }

    /// La serie entera.
    func marcarSerie(_ t: Titulo, _ episodios: [Episodio], _ si: Bool) {
        var n = c
        for e in episodios where !e.sinEmitir {
            let clave = "\(t.id):\(e.temporada):\(e.numero)"
            if si { n.vistos.insert(clave) } else { n.vistos.remove(clave) }
        }
        n.progreso.removeAll { $0.pedido.titulo.id == t.id }
        n.siguientes.removeAll { $0.pedido.titulo.id == t.id }
        if !si { n.historial.removeAll { $0.pedido.titulo.id == t.id } }
        c = n
        Trakt.comun.escribir(si ? "sync/history" : "sync/history/remove", Trakt.cuerpo(t))
    }

    func quitarVez(_ v: Visto) {
        c.historial.removeAll { $0.id == v.id }
        if !c.historial.contains(where: { $0.pedido.clave == v.pedido.clave }) { c.vistos.remove(v.pedido.clave) }
        if let n = v.trakt {
            Trakt.comun.escribir("sync/history/remove", ["ids": [n]])
        } else {
            Trakt.comun.escribir("sync/history/remove", Trakt.cuerpo(v.pedido.titulo, v.pedido.temporada, v.pedido.episodio))
        }
    }

    // MARK: copia de seguridad

    struct Copia: Codable {
        var contenido: Contenido
        var ajustes: [String: String]
    }
    private static let claves = ["claveTMDB", "apariencia", "calidadDescarga", "ordenServicios", "generos-movie", "generos-tv"]

    /// Sin las claves de los servicios ni la sesión de Trakt.
    func copia() -> URL? {
        var ajustes: [String: String] = [:]
        for k in Self.claves { if let v = UserDefaults.standard.string(forKey: k) { ajustes[k] = v } }
        guard let d = try? JSONEncoder().encode(Copia(contenido: c, ajustes: ajustes)) else { return nil }
        let u = FileManager.default.temporaryDirectory.appending(path: "BalooTV-copia.json")
        return (try? d.write(to: u)) != nil ? u : nil
    }

    func restaurar(_ u: URL) -> Bool {
        let abierto = u.startAccessingSecurityScopedResource()
        defer { if abierto { u.stopAccessingSecurityScopedResource() } }
        guard let d = try? Data(contentsOf: u), let x = try? JSONDecoder().decode(Copia.self, from: d) else { return false }
        for (k, v) in x.ajustes where Self.claves.contains(k) { UserDefaults.standard.set(v, forKey: k) }
        c = x.contenido
        return true
    }
}

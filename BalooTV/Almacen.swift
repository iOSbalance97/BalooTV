import Foundation
import SwiftUI

/// Todo lo que guarda la app, en un fichero dentro de su carpeta. No sale del iPhone.
@MainActor
final class Almacen: ObservableObject {
    private struct Datos: Codable {
        var addons: [Addon] = []
        var lista: [Titulo] = []
        var progreso: [Progreso] = []
    }

    @Published private(set) var addons: [Addon] = []
    @Published private(set) var lista: [Titulo] = []
    @Published private(set) var progreso: [Progreso] = []

    nonisolated static var claveTMDB: String {
        (UserDefaults.standard.string(forKey: "claveTMDB") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private let fichero: URL = {
        let carpeta = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        return carpeta.appending(path: "balootv.json")
    }()

    init() {
        guard let d = try? Data(contentsOf: fichero), let x = try? JSONDecoder().decode(Datos.self, from: d) else { return }
        addons = x.addons
        lista = x.lista
        progreso = x.progreso
    }

    private func guardar() {
        let x = Datos(addons: addons, lista: lista, progreso: progreso)
        guard let d = try? JSONEncoder().encode(x) else { return }
        try? d.write(to: fichero, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: addons

    func poner(_ a: Addon) {
        addons.removeAll { $0.base == a.base }
        addons.append(a)
        guardar()
    }

    func quitarAddons(_ donde: IndexSet) {
        addons.remove(atOffsets: donde)
        guardar()
    }

    func moverAddons(_ desde: IndexSet, _ hasta: Int) {
        addons.move(fromOffsets: desde, toOffset: hasta)
        guardar()
    }

    // MARK: mi lista

    func enLista(_ t: Titulo) -> Bool { lista.contains { $0.id == t.id } }

    func alternar(_ t: Titulo) {
        if enLista(t) { lista.removeAll { $0.id == t.id } } else { lista.insert(t, at: 0) }
        guardar()
    }

    // MARK: seguir viendo

    /// Lo último a medias de cada título.
    var seguirViendo: [Progreso] {
        var vistos = Set<String>()
        return progreso.sorted { $0.fecha > $1.fecha }.filter { p in
            guard vistos.insert(p.pedido.titulo.id).inserted else { return false }
            return !p.terminado
        }
    }

    func avance(de p: Pedido) -> Progreso? { avance(id: p.idStremio) }
    func avance(id: String) -> Progreso? { progreso.first { $0.id == id } }

    func apuntar(_ p: Pedido, segundos: Double, duracion: Double) {
        guard duracion > 60, segundos > 15 else { return }
        progreso.removeAll { $0.id == p.idStremio }
        progreso.append(Progreso(pedido: p, segundos: segundos, duracion: duracion, fecha: Date()))
        if progreso.count > 1000 { progreso.removeFirst(progreso.count - 1000) }
        guardar()
    }

    func olvidar(_ t: Titulo) {
        progreso.removeAll { $0.pedido.titulo.id == t.id }
        guardar()
    }
}

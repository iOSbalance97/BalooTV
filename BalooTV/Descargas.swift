import Foundation
import SwiftUI

enum EstadoDescarga: String, Codable { case cola, bajando, pausada, fallida, completa }

struct Descarga: Codable, Identifiable {
    var id = UUID()
    let pedido: Pedido
    var linea = ""
    /// La dirección que dio la fuente; al caducar el enlace se vuelve a pedir.
    var origen: URL?
    var estado = EstadoDescarga.cola
    var bytes: Int64 = 0
    var total: Int64 = 0
    var fichero: String?
    var subtitulo: String?
    var causa: String?

    var parte: Double { total > 0 ? Double(bytes) / Double(total) : 0 }
    var url: URL? { fichero.map { Descargas.carpeta.appending(path: $0) } }
}

/// Descargas en segundo plano, de una en una.
@MainActor
final class Descargas: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let comun = Descargas()

    nonisolated static let carpeta: URL = {
        var u = URL.documentsDirectory.appending(path: "Descargas")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? u.setResourceValues(v)
        return u
    }()

    @Published private(set) var lista: [Descarga] = []
    weak var almacen: Almacen?
    /// Lo que iOS pide llamar al terminar en segundo plano.
    var alAcabar: (() -> Void)?

    private let fichero = Almacen.carpeta.appending(path: "descargas.json")
    private var preparando = false
    private var tareas: [UUID: URLSessionDownloadTask] = [:]
    private lazy var sesion: URLSession = {
        let c = URLSessionConfiguration.background(withIdentifier: "app.balootv.ios.descargas")
        c.sessionSendsLaunchEvents = true
        c.isDiscretionary = false
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    private override init() {
        super.init()
        if let d = try? Data(contentsOf: fichero), let x = try? JSONDecoder().decode([Descarga].self, from: d) { lista = x }
    }

    /// Al abrir la app: recupera lo que seguía bajando.
    func arrancar() {
        Task {
            let vivas = await sesion.allTasks
            for t in vivas {
                if let d = t as? URLSessionDownloadTask, let s = t.taskDescription, let id = UUID(uuidString: s) { tareas[id] = d }
            }
            for i in lista.indices where lista[i].estado == .bajando && tareas[lista[i].id] == nil { lista[i].estado = .cola }
            guardar()
            avanzar()
        }
    }

    private func guardar() {
        if let d = try? JSONEncoder().encode(lista) { try? d.write(to: fichero, options: .atomic) }
    }

    private func cambiar(_ id: UUID, _ f: (inout Descarga) -> Void) {
        guard let i = lista.firstIndex(where: { $0.id == id }) else { return }
        f(&lista[i])
    }

    func de(_ clave: String) -> Descarga? { lista.first { $0.pedido.clave == clave } }

    var ocupado: Int64 { lista.reduce(0) { $0 + ($1.estado == .completa ? $1.total : $1.bytes) } }

    func anadir(_ p: Pedido, _ f: Fuente? = nil) {
        if let ya = de(p.clave) {
            if f == nil { reanudar(ya); return }
            borrar(ya)
        }
        lista.append(Descarga(pedido: p, linea: f?.linea ?? "", origen: f?.enlace.url))
        guardar()
        avanzar()
    }

    func pausar(_ d: Descarga) {
        let id = d.id
        cambiar(id) { $0.estado = .pausada }
        let t = tareas.removeValue(forKey: id)
        t?.cancel { datos in
            if let datos { try? datos.write(to: Descargas.reanudacion(id)) }
            Task { @MainActor in Descargas.comun.avanzar() }
        }
        guardar()
        if t == nil { avanzar() }
    }

    func reanudar(_ d: Descarga) {
        guard d.estado == .pausada || d.estado == .fallida else { return }
        cambiar(d.id) { $0.estado = .cola; $0.causa = nil }
        guardar()
        avanzar()
    }

    func borrar(_ d: Descarga) {
        tareas.removeValue(forKey: d.id)?.cancel()
        lista.removeAll { $0.id == d.id }
        for n in [d.fichero, d.subtitulo].compactMap({ $0 }) { try? FileManager.default.removeItem(at: Self.carpeta.appending(path: n)) }
        try? FileManager.default.removeItem(at: Self.reanudacion(d.id))
        guardar()
        avanzar()
    }

    nonisolated private static func reanudacion(_ id: UUID) -> URL { Almacen.carpeta.appending(path: "\(id.uuidString).resume") }

    private func avanzar() {
        guard !preparando, !lista.contains(where: { $0.estado == .bajando }), let d = lista.first(where: { $0.estado == .cola }) else { return }
        preparando = true
        Task {
            await empezar(d)
            preparando = false
            avanzar()
        }
    }

    private func empezar(_ d: Descarga) async {
        let datos = try? Data(contentsOf: Self.reanudacion(d.id))
        try? FileManager.default.removeItem(at: Self.reanudacion(d.id))
        if let datos {
            lanzar(d.id, sesion.downloadTask(withResumeData: datos))
            return
        }
        var final: URL?
        var origen = d.origen, linea = d.linea
        var agente: String?, referer: String?
        if let o = origen {
            if case .lista(let u, _) = await Resolutor.resolver(Enlace(addon: "", nombre: "", detalle: "", url: o)) { final = u }
        }
        var causa = "La fuente ya no responde."
        if final == nil, let almacen {
            var pref = Preferencias()
            if UserDefaults.standard.string(forKey: "calidadDescarga") != "mejor" { pref.altoMaximo = 1080 }
            var fallidas = Set<URL>()
            for _ in 0..<3 {
                let (e, _, _) = await Addons.elegir(d.pedido, almacen.addons, pref, excepto: fallidas)
                guard let m = e.mejor else { causa = e.motivo; break }
                switch await Resolutor.resolver(m.enlace) {
                case .lista(let u, _):
                    final = u
                    origen = m.enlace.url
                    linea = m.linea
                    agente = m.enlace.agente
                    referer = m.enlace.referer
                case .fallo(let c, _):
                    causa = c
                    fallidas.insert(m.enlace.url)
                }
                if final != nil { break }
            }
        }
        // Mientras se buscaba, se pudo pausar o borrar.
        guard let ahora = lista.first(where: { $0.id == d.id }), ahora.estado == .cola else { return }
        guard let final else {
            cambiar(d.id) { $0.estado = .fallida; $0.causa = causa }
            guardar()
            return
        }
        cambiar(d.id) { $0.origen = origen; $0.linea = linea }
        var p = URLRequest(url: final)
        p.setValue(agente ?? Red.agente, forHTTPHeaderField: "User-Agent")
        if let referer { p.setValue(referer, forHTTPHeaderField: "Referer") }
        p.allowsCellularAccess = !((UserDefaults.standard.object(forKey: "soloWifi") as? Bool) ?? true)
        lanzar(d.id, sesion.downloadTask(with: p))
        await bajarSubtitulo(d)
    }

    private func lanzar(_ id: UUID, _ t: URLSessionDownloadTask) {
        t.taskDescription = id.uuidString
        tareas[id] = t
        cambiar(id) { $0.estado = .bajando }
        guardar()
        t.resume()
    }

    private func bajarSubtitulo(_ d: Descarga) async {
        guard let almacen, let s = await Addons.subtitulos(d.pedido, almacen.addons).first,
              let (datos, _) = try? await URLSession.shared.data(from: s.url) else { return }
        let n = "\(d.id.uuidString).srt"
        if (try? datos.write(to: Self.carpeta.appending(path: n))) != nil { cambiar(d.id) { $0.subtitulo = n }; guardar() }
    }

    // MARK: lo que cuenta iOS

    nonisolated func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didWriteData n: Int64, totalBytesWritten b: Int64, totalBytesExpectedToWrite total: Int64) {
        guard let id = t.taskDescription.flatMap({ UUID(uuidString: $0) }) else { return }
        Task { @MainActor in
            let m = Descargas.comun
            guard let i = m.lista.firstIndex(where: { $0.id == id }) else { return }
            // De dos en dos megas, para no repintar sin parar.
            if b - m.lista[i].bytes < 2_000_000 && b != total && b > m.lista[i].bytes { return }
            m.lista[i].bytes = b
            m.lista[i].total = max(0, total)
        }
    }

    nonisolated func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didFinishDownloadingTo sitio: URL) {
        guard let id = t.taskDescription.flatMap({ UUID(uuidString: $0) }) else { return }
        let h = t.response as? HTTPURLResponse
        let codigo = h?.statusCode ?? 0
        var ext = (h?.suggestedFilename as NSString?)?.pathExtension.lowercased() ?? ""
        if !["mkv", "mp4", "avi", "m4v", "mov", "ts", "webm"].contains(ext) { ext = "mkv" }
        let nombre = "\(id.uuidString).\(ext)"
        let destino = Descargas.carpeta.appending(path: nombre)
        // El fichero desaparece al volver de aquí: hay que moverlo ya.
        try? FileManager.default.removeItem(at: destino)
        let bien = (codigo == 200 || codigo == 206) && (try? FileManager.default.moveItem(at: sitio, to: destino)) != nil
        let peso = ((try? FileManager.default.attributesOfItem(atPath: destino.path))?[.size] as? NSNumber)?.int64Value ?? 0
        Task { @MainActor in
            let m = Descargas.comun
            m.tareas.removeValue(forKey: id)
            m.cambiar(id) { d in
                if bien {
                    d.estado = .completa
                    d.fichero = nombre
                    d.bytes = peso
                    d.total = peso
                } else {
                    d.estado = .fallida
                    d.causa = "La fuente respondió \(codigo)."
                }
            }
            m.guardar()
            m.avanzar()
        }
    }

    nonisolated func urlSession(_ s: URLSession, task t: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let id = t.taskDescription.flatMap({ UUID(uuidString: $0) }) else { return }
        let e = error as NSError
        if e.code == NSURLErrorCancelled { return }
        if let d = e.userInfo[NSURLSessionDownloadTaskResumeData] as? Data { try? d.write(to: Descargas.reanudacion(id)) }
        Task { @MainActor in
            let m = Descargas.comun
            m.tareas.removeValue(forKey: id)
            m.cambiar(id) { $0.estado = .fallida; $0.causa = "Se ha cortado la descarga." }
            m.guardar()
            m.avanzar()
        }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in
            Descargas.comun.alAcabar?()
            Descargas.comun.alAcabar = nil
        }
    }
}

import SwiftUI

struct FichaView: View {
    let titulo: Titulo
    @EnvironmentObject private var almacen: Almacen
    @State private var ficha: Ficha?
    @State private var error: String?
    @State private var episodios: [Episodio] = []
    @State private var temporada = 1
    @State private var pedido: PedidoAbierto?

    /// Para abrir la hoja de fuentes con un pedido.
    struct PedidoAbierto: Identifiable {
        let pedido: Pedido
        var id: String { pedido.idStremio }
    }

    private var t: Titulo { ficha?.titulo ?? titulo }
    private var temporadas: [Int] { Array(Set(episodios.map { $0.temporada })).sorted() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                cabecera
                VStack(alignment: .leading, spacing: 14) {
                    Text(t.nombre).font(.title.bold())
                    datos
                    botones
                    if let error { Text(error).foregroundStyle(Tema.texto2) }
                    if let s = t.sinopsis { Text(s).foregroundStyle(Tema.texto2) }
                    if let r = ficha?.reparto, !r.isEmpty {
                        Text("Con " + r.joined(separator: ", ")).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 16)
                if t.tipo == .serie { listaEpisodios }
                if let p = ficha?.parecidos, !p.isEmpty { FilaCarteles(nombre: "Parecidos", titulos: p) }
            }
            .padding(.bottom, 30)
        }
        .background(Tema.fondo.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { almacen.alternar(t) } label: {
                Image(systemName: almacen.enLista(t) ? "bookmark.fill" : "bookmark")
            }
            .accessibilityLabel(almacen.enLista(t) ? "Quitar de Mi lista" : "Añadir a Mi lista")
        }
        .task { await cargar() }
        .sheet(item: $pedido) { p in FuentesView(pedido: p.pedido) }
    }

    private var cabecera: some View {
        Imagen(url: TMDB.imagen(t.fondo ?? t.poster, "w780"))
            .frame(height: 230)
            .overlay {
                LinearGradient(colors: [.clear, Tema.fondo], startPoint: .center, endPoint: .bottom)
            }
    }

    private var datos: some View {
        HStack(spacing: 10) {
            if let n = t.nota, n > 0 {
                Label(String(format: "%.1f", n), systemImage: "star.fill").foregroundStyle(Tema.nota)
            }
            if let a = t.anio { Text(a) }
            if let m = ficha?.minutos, m > 0 { Text("\(m / 60) h \(m % 60) min") }
            Text((ficha?.generos ?? []).prefix(2).joined(separator: ", ")).lineLimit(1)
        }
        .font(.subheadline)
        .foregroundStyle(Tema.texto2)
    }

    @ViewBuilder private var botones: some View {
        if let p = principal {
            Button { abrir(p) } label: {
                Label(rotuloPrincipal(p), systemImage: "play.fill")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(Color.black)
            }
            .buttonStyle(.plain)
        } else if ficha != nil && ficha?.imdb == nil {
            Text("TMDB no tiene el código de IMDb de este título, así que los addons no pueden buscarlo.")
                .font(.footnote).foregroundStyle(Tema.texto2)
        }
    }

    /// La película, o el episodio que toca.
    private var principal: Pedido? {
        guard let imdb = ficha?.imdb else { return nil }
        if t.tipo == .pelicula { return Pedido(titulo: t, imdb: imdb) }
        let ultimo = almacen.progreso.filter { $0.pedido.titulo.id == t.id }.max { $0.fecha < $1.fecha }
        if let ultimo {
            if !ultimo.terminado { return ultimo.pedido }
            if let s = siguiente(de: ultimo.pedido) { return s }
        }
        return episodios.first.map { pedir($0, imdb) }
    }

    private func rotuloPrincipal(_ p: Pedido) -> String {
        let verbo = almacen.avance(de: p).map { !$0.terminado } == true ? "Seguir viendo" : "Reproducir"
        if let a = p.temporada, let b = p.episodio { return "\(verbo) \(a)x\(String(format: "%02d", b))" }
        return verbo
    }

    private func pedir(_ e: Episodio, _ imdb: String) -> Pedido {
        Pedido(titulo: t, imdb: imdb, temporada: e.temporada, episodio: e.numero)
    }

    private func siguiente(de p: Pedido) -> Pedido? {
        guard let i = episodios.firstIndex(where: { $0.temporada == p.temporada && $0.numero == p.episodio }),
              i + 1 < episodios.count else { return nil }
        return pedir(episodios[i + 1], p.imdb)
    }

    private func abrir(_ p: Pedido) { pedido = PedidoAbierto(pedido: p) }

    private var listaEpisodios: some View {
        VStack(alignment: .leading, spacing: 12) {
            if temporadas.count > 1 {
                Picker("Temporada", selection: $temporada) {
                    ForEach(temporadas, id: \.self) { Text("Temporada \($0)").tag($0) }
                }
                .pickerStyle(.menu)
            } else if !episodios.isEmpty {
                Text("Episodios").font(.title3.bold())
            }
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(episodios.filter { $0.temporada == temporada }) { e in
                    Button {
                        if let imdb = ficha?.imdb { abrir(pedir(e, imdb)) }
                    } label: { FilaEpisodio(e: e, progreso: avance(e)) }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 16)
        .task(id: temporada) { await traducir(temporada) }
    }

    private func avance(_ e: Episodio) -> Progreso? {
        guard let imdb = ficha?.imdb else { return nil }
        return almacen.avance(id: "\(imdb):\(e.temporada):\(e.numero)")
    }

    private func cargar() async {
        guard ficha == nil else { return }
        do {
            let f = try await TMDB.ficha(titulo.tipo, titulo.tmdb)
            ficha = f
            error = nil
            guard titulo.tipo == .serie else { return }
            var lista: [Episodio] = []
            if let imdb = f.imdb { lista = await Cinemeta.episodios(imdb) }
            if lista.isEmpty {
                for n in f.temporadas { lista += (try? await TMDB.temporada(f.titulo.tmdb, n)) ?? [] }
            }
            episodios = lista
            let ultimo = almacen.progreso.filter { $0.pedido.titulo.id == titulo.id }.max { $0.fecha < $1.fecha }
            temporada = ultimo?.pedido.temporada ?? temporadas.first ?? 1
            await traducir(temporada)
        } catch let e {
            if !Task.isCancelled { error = e.localizedDescription }
        }
    }

    /// Nombres y sinopsis en castellano de TMDB sobre la numeración de los addons.
    private func traducir(_ n: Int) async {
        guard !episodios.isEmpty, let es = try? await TMDB.temporada(titulo.tmdb, n) else { return }
        let porNumero = Dictionary(es.map { ($0.numero, $0) }, uniquingKeysWith: { a, _ in a })
        for i in episodios.indices where episodios[i].temporada == n {
            guard let x = porNumero[episodios[i].numero] else { continue }
            episodios[i].nombre = x.nombre
            if let s = x.sinopsis, !s.isEmpty { episodios[i].sinopsis = s }
            if let im = x.imagen { episodios[i].imagen = im }
        }
    }
}

struct FilaEpisodio: View {
    let e: Episodio
    let progreso: Progreso?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Imagen(url: e.imagen.flatMap { URL(string: $0) })
                .frame(width: 128, height: 72)
                .overlay(alignment: .bottom) {
                    if let p = progreso, !p.terminado { ProgressView(value: p.parte).tint(Tema.acento).padding(5) }
                }
                .overlay(alignment: .topTrailing) {
                    if progreso?.terminado == true {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.white, Color.green).padding(5)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                Text("\(e.numero). \(e.nombre)").font(.subheadline.weight(.semibold)).lineLimit(2)
                Text(e.sinopsis ?? "").font(.caption).foregroundStyle(Tema.texto2).lineLimit(3)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

/// «Elige fuente»: lo que dan tus addons, con el castellano primero.
struct FuentesView: View {
    let pedido: Pedido
    @EnvironmentObject private var almacen: Almacen
    @Environment(\.dismiss) private var cerrar
    @AppStorage("soloEspanol") private var soloEspanol = false
    @State private var hallazgo: Hallazgo?
    @State private var viendo: Enlace?

    private var enlaces: [Enlace] {
        let todos = hallazgo?.enlaces ?? []
        return soloEspanol ? todos.filter { Clasificador.idioma($0.texto) < .otro } : todos
    }

    var body: some View {
        NavigationStack {
            contenido
                .navigationTitle(pedido.rotulo)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { cerrar() } }
                }
        }
        .preferredColorScheme(.dark)
        .task {
            guard hallazgo == nil else { return }
            hallazgo = await Addons.buscar(pedido, almacen.addons)
        }
        .fullScreenCover(item: $viendo) { e in
            ReproductorView(pedido: pedido, enlace: e).environmentObject(almacen)
        }
    }

    @ViewBuilder private var contenido: some View {
        if !almacen.addons.contains(where: { $0.daEnlaces }) {
            ContentUnavailableView("Aún no hay fuentes", systemImage: "puzzlepiece.extension", description: Text("Añade un addon en Ajustes › Fuentes."))
        } else if hallazgo == nil {
            ProgressView("Buscando…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if enlaces.isEmpty {
            ContentUnavailableView("Nada que reproducir", systemImage: "film.stack", description: Text(motivo))
        } else {
            List(enlaces) { e in
                Button { viendo = e } label: { FilaEnlace(e: e) }
            }
        }
    }

    private var motivo: String {
        guard let h = hallazgo else { return "" }
        if !h.enlaces.isEmpty { return "Hay fuentes, pero ninguna en español. Puedes verlas quitando el filtro en Ajustes." }
        if h.sinDireccion > 0 { return "Tus addons solo dan torrents para esto, y la app necesita enlaces directos." }
        if !h.fallos.isEmpty { return "No responden: " + h.fallos.joined(separator: ", ") }
        return "Tus addons no tienen este título."
    }
}

struct FilaEnlace: View {
    let e: Enlace

    var body: some View {
        let idioma = Clasificador.idioma(e.texto)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(e.nombre).font(.subheadline.weight(.semibold)).lineLimit(2)
                Spacer()
                if let x = idioma.etiqueta {
                    Text(x).font(.caption2.bold()).padding(.horizontal, 8).padding(.vertical, 3)
                        .background(idioma <= .probable ? Tema.acento : Color.gray.opacity(0.4), in: Capsule())
                        .foregroundStyle(Color.white)
                }
            }
            Text(e.detalle).font(.caption).foregroundStyle(.secondary).lineLimit(4)
        }
        .foregroundStyle(Color.primary)
    }
}

import SwiftUI

struct FichaView: View {
    let titulo: Titulo
    @EnvironmentObject private var almacen: Almacen
    @EnvironmentObject private var descargas: Descargas
    @EnvironmentObject private var trakt: Trakt
    @State private var ficha: Ficha?
    @State private var error: String?
    @State private var episodios: [Episodio] = []
    @State private var temporada = 1
    @State private var saga: [Titulo] = []
    @State private var imdb: Double?
    @State private var viendo: Pedido?
    @State private var eligiendo: Pedido?
    @State private var falta: String?

    private var t: Titulo { ficha?.titulo ?? titulo }
    private var temporadas: [Int] { Array(Set(episodios.map { $0.temporada })).sorted() }
    private var deLaTemporada: [Episodio] { episodios.filter { $0.temporada == temporada } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                cabecera
                VStack(alignment: .leading, spacing: 14) {
                    Text(t.nombre).font(.title.bold())
                    datos
                    termina
                    botones
                    if let error {
                        Text(error).foregroundStyle(Tema.texto2)
                        Button("Reintentar") { Task { await cargar() } }
                    }
                    if let s = t.sinopsis { Text(s).foregroundStyle(Tema.texto2) }
                    if let r = ficha?.reparto, !r.isEmpty {
                        Text("Con " + r.joined(separator: ", ")).font(.footnote).foregroundStyle(.secondary)
                    }
                    plataformas
                }
                .padding(.horizontal, 16)
                if t.tipo == .serie { listaEpisodios }
                if saga.count > 1 { FilaCarteles(nombre: "Saga", titulos: saga) }
                if let p = ficha?.parecidos, !p.isEmpty { FilaCarteles(nombre: "Parecidos", titulos: p) }
            }
            .padding(.bottom, 30)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(Tema.fondo.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Acciones(titulo: t, episodios: episodios)
                if let p = principal {
                    Button("Elegir fuente", systemImage: "list.bullet") { comprobar(p) { eligiendo = p } }
                }
            } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("Más acciones")
        }
        .task { await cargar() }
        .fullScreenCover(item: $viendo) { p in ReproductorView(pedido: p, episodios: pedidos) }
        .sheet(item: $eligiendo) { p in FuentesView(pedido: p, episodios: pedidos) }
        .alert("Falta algo", isPresented: Binding(get: { falta != nil }, set: { if !$0 { falta = nil } })) {
            Button("Entendido", role: .cancel) {}
        } message: { Text(falta ?? "") }
    }

    private var cabecera: some View {
        Imagen(url: TMDB.imagen(t.fondo ?? t.poster, "w780"))
            .frame(height: 230)
            .overlay { LinearGradient(colors: [.clear, Tema.fondo], startPoint: .center, endPoint: .bottom) }
    }

    private var datos: some View {
        HStack(spacing: 10) {
            if let n = imdb ?? t.nota, n > 0 {
                Label(String(format: "%.1f", n) + (imdb != nil ? " IMDb" : ""), systemImage: "star.fill").foregroundStyle(Tema.nota)
            }
            if let a = t.anio { Text(a) }
            Text((ficha?.generos ?? []).prefix(2).joined(separator: ", ")).lineLimit(1)
        }
        .font(.subheadline)
        .foregroundStyle(Tema.texto2)
    }

    @ViewBuilder private var termina: some View {
        if t.tipo == .pelicula, let m = ficha?.minutos, m > 0 {
            let a = almacen.avance(t.id).flatMap { $0.terminado ? nil : $0 }
            let quedan = a?.quedan ?? m
            VStack(alignment: .leading, spacing: 4) {
                Text((a == nil ? Textos.duracion(m) : Textos.queda(quedan)) + " · termina a las " + Fechas.hora(Date().addingTimeInterval(Double(quedan) * 60)))
                if let p = ficha?.poscreditos { Label(p, systemImage: "film.stack") }
            }
            .font(.subheadline)
            .foregroundStyle(Tema.texto2)
        }
    }

    @ViewBuilder private var plataformas: some View {
        if let l = ficha?.plataformas, !l.isEmpty {
            HStack(spacing: 8) {
                Text("Disponible en").font(.footnote).foregroundStyle(.secondary)
                ForEach(Array(l.enumerated()), id: \.offset) { _, p in
                    Imagen(url: TMDB.imagen(p.logo, "w92")).frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 6)).accessibilityLabel(p.nombre)
                }
            }
        }
    }

    @ViewBuilder private var botones: some View {
        if let p = principal {
            Button { comprobar(p) { viendo = p } } label: {
                Label(rotuloPrincipal(p), systemImage: "play.fill")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13)
                    .background(Color.primary, in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(Tema.fondo)
            }
            .buttonStyle(.plain)
        } else if ficha != nil && ficha?.imdb == nil {
            Text("TMDB no tiene el código de IMDb de este título, así que las fuentes no pueden buscarlo.")
                .font(.footnote).foregroundStyle(Tema.texto2)
        }
        HStack(spacing: 10) {
            let dentro = almacen.enLista(t)
            secundario(dentro ? "Quitar" : "Apuntar", dentro ? "bookmark.fill" : "bookmark") { almacen.alternar(t) }
            if t.tipo == .pelicula {
                let vista = almacen.visto(t.id)
                secundario(vista ? "Vista" : "Visto", vista ? "checkmark.circle.fill" : "checkmark") {
                    almacen.marcar(Pedido(titulo: t, imdb: ficha?.imdb), !vista)
                }
                if let p = principal { botonDescarga(p) }
            }
            if let u = ficha?.trailer {
                Link(destination: u) { etiqueta("Tráiler", "play.rectangle") }.buttonStyle(.plain)
            }
        }
    }

    private func etiqueta(_ texto: String, _ icono: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icono).font(.headline)
            Text(texto).font(.caption)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 9)
        .background(Tema.translucido, in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
    }

    private func secundario(_ texto: String, _ icono: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { etiqueta(texto, icono) }.buttonStyle(.plain)
    }

    @ViewBuilder private func botonDescarga(_ p: Pedido) -> some View {
        if let d = descargas.de(p.clave) {
            switch d.estado {
            case .completa: secundario("Descargada", "checkmark.circle.fill") { viendo = p }
            case .bajando, .cola: secundario(d.estado == .cola ? "En cola" : "\(Int(d.parte * 100)) %", "arrow.down.circle") { descargas.pausar(d) }
            case .pausada, .fallida: secundario(d.estado == .pausada ? "En pausa" : "Reintentar", "arrow.clockwise") { descargas.reanudar(d) }
            }
        } else {
            secundario("Descargar", "arrow.down.circle") { comprobar(p) { descargas.anadir(p) } }
        }
    }

    /// Si falta la clave o las fuentes, lo dice en vez de buscar.
    private func comprobar(_ p: Pedido, _ seguir: () -> Void) {
        if descargas.de(p.clave)?.estado == .completa { seguir(); return }
        if !almacen.addons.contains(where: { $0.daEnlaces }) {
            falta = "BalooTV no trae contenido: reproduce lo que tú conectas. Pega las direcciones de tus fuentes en Ajustes."
        } else if !Addons.origenes(almacen.addons).contains(where: { $0.daEnlaces }) {
            falta = "Tus fuentes necesitan la clave de tu servicio. Ponla en Ajustes, en Servicios."
        } else {
            seguir()
        }
    }

    // MARK: qué se reproduce

    private func pedir(_ e: Episodio) -> Pedido {
        Pedido(titulo: t, imdb: ficha?.imdb, temporada: e.temporada, episodio: e.numero, nombreEpisodio: e.nombre, minutos: ficha?.minutos)
    }

    /// Todos los episodios, para pasar al siguiente.
    private var pedidos: [Pedido] { episodios.filter { !$0.sinEmitir }.map { pedir($0) } }

    /// La película, o el episodio que toca.
    private var principal: Pedido? {
        guard let ficha, ficha.imdb != nil else { return nil }
        if t.tipo == .pelicula { return Pedido(titulo: t, imdb: ficha.imdb, minutos: ficha.minutos) }
        let aMedias = almacen.c.progreso.filter { $0.pedido.titulo.id == t.id && !$0.terminado }.max { $0.fecha < $1.fecha }
        if let p = aMedias?.pedido, let e = episodios.first(where: { $0.temporada == p.temporada && $0.numero == p.episodio }) { return pedir(e) }
        let emitidos = episodios.filter { !$0.sinEmitir }
        if let ultimo = emitidos.lastIndex(where: { almacen.visto("\(t.id):\($0.temporada):\($0.numero)") }) {
            if ultimo + 1 < emitidos.count { return pedir(emitidos[ultimo + 1]) }
        }
        return emitidos.first.map { pedir($0) }
    }

    private func rotuloPrincipal(_ p: Pedido) -> String {
        let a = almacen.avance(p.clave)
        let verbo = a != nil && a?.terminado == false ? "Seguir viendo" : "Reproducir"
        return [verbo, p.etiqueta].compactMap { $0 }.joined(separator: " ")
    }

    // MARK: episodios

    private var listaEpisodios: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Episodios").font(.title3.bold())
                Spacer()
                if temporadas.count > 1 {
                    Picker("Temporada", selection: $temporada) {
                        ForEach(temporadas, id: \.self) { Text("Temporada \($0)").tag($0) }
                    }
                    .pickerStyle(.menu)
                }
            }
            if ficha != nil && episodios.isEmpty { Text("No se han podido leer los episodios.").foregroundStyle(Tema.texto2) }
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(deLaTemporada) { e in episodio(e) }
            }
            let faltan = deLaTemporada.filter { e in !e.sinEmitir && descargas.de(pedir(e).clave) == nil }
            if !faltan.isEmpty, let p = principal {
                Button {
                    comprobar(p) { for e in faltan { descargas.anadir(pedir(e)) } }
                } label: { etiqueta("Descargar la temporada (\(faltan.count))", "arrow.down.circle") }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .task(id: temporada) { await traducir(temporada) }
    }

    private func episodio(_ e: Episodio) -> some View {
        let p = pedir(e)
        let visto = almacen.visto(p.clave)
        return Button { comprobar(p) { viendo = p } } label: {
            FilaEpisodio(e: e, progreso: almacen.avance(p.clave), visto: visto, descarga: descargas.de(p.clave))
        }
        .buttonStyle(.plain)
        .disabled(e.sinEmitir)
        .contextMenu {
            Button(visto ? "Marcar como no visto" : "Marcar como visto", systemImage: visto ? "eye.slash" : "eye") { almacen.marcar(p, !visto) }
            Button("Elegir fuente", systemImage: "list.bullet") { comprobar(p) { eligiendo = p } }
            if let d = descargas.de(p.clave) {
                Button("Borrar la descarga", systemImage: "trash", role: .destructive) { descargas.borrar(d) }
            } else {
                Button("Descargar", systemImage: "arrow.down.circle") { comprobar(p) { descargas.anadir(p) } }
            }
        }
    }

    // MARK: cargar

    private func cargar() async {
        guard ficha == nil else { return }
        do {
            let f = try await TMDB.ficha(titulo.tipo, titulo.tmdb)
            ficha = f
            error = nil
            if let c = f.coleccion { saga = await TMDB.saga(c) }
            if titulo.tipo == .serie {
                let lista = await Episodios.de(f.titulo, f)
                episodios = lista
                let ultimo = almacen.c.progreso.filter { $0.pedido.titulo.id == titulo.id }.max { $0.fecha < $1.fecha }
                temporada = ultimo?.pedido.temporada ?? principal?.temporada ?? temporadas.first ?? 1
                await traducir(temporada)
                if let i = f.imdb { await trakt.vistosDe(f.titulo, imdb: i) }
            }
            if let i = f.imdb { imdb = await Cinemeta.nota(i, f.titulo.tipo) }
        } catch let e {
            if !Task.isCancelled { error = e.localizedDescription }
        }
    }

    /// Nombres y sinopsis en castellano de TMDB sobre la numeración de los addons.
    private func traducir(_ n: Int) async {
        guard !episodios.isEmpty, let es = try? await TMDB.temporada(titulo.tmdb, n) else { return }
        let porNumero = Dictionary(es.map { ($0.numero, $0) }, uniquingKeysWith: { a, _ in a })
        var lista = episodios
        for i in lista.indices where lista[i].temporada == n {
            guard let x = porNumero[lista[i].numero] else { continue }
            lista[i].nombre = x.nombre
            if let s = x.sinopsis, !s.isEmpty { lista[i].sinopsis = s }
            if let im = x.imagen { lista[i].imagen = im }
        }
        episodios = lista
    }
}

struct FilaEpisodio: View {
    let e: Episodio
    let progreso: Progreso?
    let visto: Bool
    let descarga: Descarga?

    private var pie: String {
        if e.sinEmitir, let f = e.fecha { return "Sale el \(Fechas.corta(f))" }
        return e.sinopsis ?? ""
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Imagen(url: e.imagen.flatMap { URL(string: $0) })
                .frame(width: 128, height: 72)
                .overlay(alignment: .bottom) {
                    if let p = progreso, !p.terminado { ProgressView(value: p.parte).tint(Tema.acento).padding(5) }
                }
                .overlay(alignment: .topTrailing) {
                    if visto { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.white, Color.green).padding(5) }
                }
                .overlay(alignment: .topLeading) {
                    if let d = descarga {
                        Image(systemName: d.estado == .completa ? "arrow.down.circle.fill" : "arrow.down.circle.dotted").foregroundStyle(Color.white).padding(5)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                Text("\(e.numero). \(e.nombre)").font(.subheadline.weight(.semibold)).lineLimit(2)
                Text(pie).font(.caption).foregroundStyle(Tema.texto2).lineLimit(3)
            }
            Spacer(minLength: 0)
        }
        .opacity(e.sinEmitir ? 0.5 : 1)
        .contentShape(Rectangle())
    }
}

/// «Elegir fuente», antes de reproducir o para descargar una en concreto.
struct FuentesView: View {
    let pedido: Pedido
    let episodios: [Pedido]
    @EnvironmentObject private var almacen: Almacen
    @EnvironmentObject private var descargas: Descargas
    @Environment(\.dismiss) private var cerrar
    @State private var lista: [Fuente]?
    @State private var motivo = ""
    @State private var viendo: Fuente?

    var body: some View {
        NavigationStack {
            Group {
                if let lista {
                    if lista.isEmpty {
                        ContentUnavailableView("Nada que reproducir", systemImage: "film.stack", description: Text(motivo))
                    } else {
                        List(lista) { f in
                            Button { viendo = f } label: { FilaFuente(f: f, suena: false) }
                                .swipeActions {
                                    Button("Descargar", systemImage: "arrow.down.circle") { descargas.anadir(pedido, f); cerrar() }.tint(Tema.acento)
                                }
                        }
                    }
                } else {
                    ProgressView("Buscando…").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle(pedido.rotulo)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { cerrar() } } }
        }
        .task {
            guard lista == nil else { return }
            let (e, h, _) = await Addons.elegir(pedido, almacen.addons, Preferencias())
            lista = e.lista
            motivo = e.motivo
            if e.lista.isEmpty && h.sinDireccion > 0 { motivo = "Tus fuentes solo dan torrents para esto, y la app necesita enlaces directos." }
            if e.lista.isEmpty && !h.fallos.isEmpty { motivo = "No responden: " + h.fallos.joined(separator: ", ") }
        }
        .fullScreenCover(item: $viendo) { f in ReproductorView(pedido: pedido, episodios: episodios, elegida: f) }
    }
}

struct FilaFuente: View {
    let f: Fuente
    let suena: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(f.linea).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                Text(f.pie).font(.caption).foregroundStyle(.secondary)
                Text(f.enlace.detalle.isEmpty ? f.enlace.nombre : f.enlace.detalle).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            if suena { Image(systemName: "checkmark").foregroundStyle(Tema.acento) }
        }
    }
}

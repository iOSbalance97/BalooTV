import SwiftUI

/// Mira si hay una versión nueva en las Releases del repositorio.
@MainActor
final class Actualizador: ObservableObject {
    @Published var nueva: (nombre: String, url: URL)?

    func mirar() async {
        guard let (j, codigo) = await Red.json("https://api.github.com/repos/iOSbalance97/BalooTV/releases/latest"), codigo == 200,
              let etiqueta = j["tag_name"].texto, let n = Int(etiqueta.components(separatedBy: "-").last ?? ""),
              let mia = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""), n > mia,
              etiqueta != UserDefaults.standard.string(forKey: "versionSaltada"),
              let url = URL(string: j["html_url"].texto ?? "") else { return }
        nueva = (nombre: etiqueta, url: url)
    }

    func saltar() {
        UserDefaults.standard.set(nueva?.nombre, forKey: "versionSaltada")
        nueva = nil
    }
}

struct Inicio: View {
    @EnvironmentObject private var almacen: Almacen
    @EnvironmentObject private var trakt: Trakt
    @StateObject private var actualizador = Actualizador()

    private var filas: [Fila] {
        func con(_ f: Fila, _ nombre: String) -> Fila {
            Fila(id: f.id, nombre: nombre, tipo: f.tipo, orden: f.orden, extra: f.extra, estrenoDias: f.estrenoDias,
                 temporadaAnime: f.temporadaAnime, tendencia: f.tendencia, anime: f.anime, aniList: f.aniList)
        }
        let p = Catalogo.peliculas, s = Catalogo.series
        return [con(p[0], "Estrenos de cine"), con(s[0], "Estrenos de series"), con(p[1], "Películas más vistas"), con(s[1], "Series más vistas"),
                con(Catalogo.filasAnime[0], "Anime de esta temporada"), con(p[3], "Películas imprescindibles"), con(s[3], "Series imprescindibles")]
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                if let n = actualizador.nueva { banda(n.url) }
                let seguir = almacen.seguirViendo
                if !seguir.isEmpty { SeguirViendo(lista: seguir) }
                ForEach(almacen.c.ideas) { f in FilaCarteles(nombre: f.nombre, titulos: f.titulos) }
                let semana = almacen.c.semana.filter { $0.fecha > Calendar.current.startOfDay(for: Date()) }
                if !semana.isEmpty { FilaEmisiones(nombre: "Episodios de esta semana", lista: semana) }
                let estrenos = almacen.c.estrenos.filter { $0.fecha > Date() }
                if !estrenos.isEmpty { FilaEmisiones(nombre: "Próximos estrenos", lista: estrenos) }
                if !almacen.c.historial.isEmpty { ultimos }
                ForEach(filas) { FilaCatalogo(fila: $0) }
            }
            .padding(.vertical, 12)
        }
        .refreshable { await trakt.sincronizar() }
        .background(Tema.fondo.ignoresSafeArea())
        .navigationTitle("BalooTV")
        .toolbar {
            NavigationLink { Ajustes() } label: { Image(systemName: "gearshape") }.accessibilityLabel("Ajustes")
        }
        .task { await actualizador.mirar() }
    }

    private func banda(_ url: URL) -> some View {
        HStack {
            Text("Hay una versión nueva").font(.subheadline.weight(.semibold))
            Spacer()
            Button("Más tarde") { actualizador.saltar() }
            Link("Descargar", destination: url).bold()
        }
        .padding(14)
        .background(Tema.superficie, in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 16)
    }

    private var ultimos: some View {
        var ids = Set<String>()
        let l = almacen.c.historial.prefix(60).map { $0.pedido.titulo }.filter { $0.poster != nil && ids.insert($0.id).inserted }
        return VStack(alignment: .leading, spacing: 6) {
            NavigationLink { HistorialView() } label: {
                HStack {
                    Text("Lo último que has visto").font(.title3.bold())
                    Image(systemName: "chevron.right").font(.subheadline.bold())
                }
                .padding(.horizontal, 16)
            }
            .buttonStyle(.plain)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(Array(l.prefix(15))) { t in NavigationLink(value: t) { Cartel(titulo: t, ancho: 90) }.buttonStyle(.plain) }
                }
                .padding(.horizontal, 16)
            }
            .frame(height: 138)
        }
    }
}

struct SeguirViendo: View {
    let lista: [Almacen.Tarjeta]
    @EnvironmentObject private var almacen: Almacen
    @State private var viendo: Pedido?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Seguir viendo").font(.title3.bold()).padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(lista) { x in
                        NavigationLink(value: x.pedido.titulo) { TarjetaEnCurso(x: x) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Reproducir", systemImage: "play.fill") { viendo = x.pedido }
                                Button("Marcar como visto", systemImage: "eye") { almacen.marcar(x.pedido, true) }
                                Button("Quitar de Seguir viendo", systemImage: "xmark", role: .destructive) { almacen.quitarDeSeguir(x.pedido.titulo) }
                            }
                    }
                }
                .padding(.horizontal, 16)
            }
            .frame(height: 178)
        }
        .fullScreenCover(item: $viendo) { ReproductorView(pedido: $0) }
    }
}

extension Pedido: Identifiable {
    var id: String { clave }
}

struct TarjetaEnCurso: View {
    let x: Almacen.Tarjeta

    private var pie: String {
        let queda = x.progreso.map { $0.quedan < 1 ? "menos de 1 min" : Textos.duracion($0.quedan) } ?? "Siguiente episodio"
        return [x.pedido.etiqueta, queda].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Imagen(url: TMDB.imagen(x.pedido.titulo.fondo ?? x.pedido.titulo.poster, "w780"))
                .frame(width: 230, height: 129)
                .overlay(alignment: .bottom) {
                    if let p = x.progreso { ProgressView(value: p.parte).tint(Tema.acento).padding(8) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
            Text(x.pedido.titulo.nombre).font(.footnote.weight(.semibold)).lineLimit(1)
            Text(pie).font(.caption).foregroundStyle(Tema.texto2).lineLimit(1)
        }
        .frame(width: 230, alignment: .leading)
    }
}

struct FilaEmisiones: View {
    let nombre: String
    let lista: [Emision]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(nombre).font(.title3.bold()).padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 10) {
                    ForEach(lista) { e in
                        NavigationLink(value: e.pedido.titulo) {
                            VStack(alignment: .leading, spacing: 3) {
                                Cartel(titulo: e.pedido.titulo)
                                Text(Fechas.corta(e.fecha)).font(.caption.weight(.semibold))
                                Text(e.pedido.etiqueta ?? "").font(.caption2).foregroundStyle(Tema.texto2)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
            .frame(height: 208)
        }
    }
}

struct CatalogoView: View {
    @State private var portada = Portada.peliculas
    @State private var plataforma: Int?
    @AppStorage("modoAvanzado") private var avanzado = false
    @AppStorage("generos-movie") private var generosP = ""
    @AppStorage("generos-tv") private var generosS = ""

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                Picker("Apartado", selection: $portada) {
                    ForEach(Portada.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                if portada != .anime { plataformas }
                ForEach(Catalogo.filas(portada, plataforma: plataforma)) { f in
                    FilaCatalogo(fila: f, plataforma: portada == .anime ? nil : plataforma)
                }
            }
            .padding(.vertical, 12)
            .id("\(avanzado)\(generosP)\(generosS)")
        }
        .background(Tema.fondo.ignoresSafeArea())
        .navigationTitle("Catálogo")
    }

    private var plataformas: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("Todas", nil)
                ForEach(Catalogo.plataformas) { chip($0.nombre, $0.id) }
            }
            .padding(.horizontal, 16)
        }
    }

    private func chip(_ nombre: String, _ id: Int?) -> some View {
        let elegido = plataforma == id
        return Button { plataforma = id } label: {
            Text(nombre).font(.subheadline.weight(.medium))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(elegido ? Color.primary : Tema.translucido, in: Capsule())
                .foregroundStyle(elegido ? Tema.fondo : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

struct MiLista: View {
    @EnvironmentObject private var almacen: Almacen
    @EnvironmentObject private var trakt: Trakt

    var body: some View {
        ScrollView {
            if almacen.c.lista.isEmpty {
                ContentUnavailableView("Aún no tienes nada apuntado", systemImage: "bookmark", description: Text("Busca un título y pulsa Apuntar en su ficha."))
                    .padding(.top, 80)
            } else {
                Rejilla(titulos: almacen.c.lista)
            }
        }
        .refreshable { await trakt.sincronizar() }
        .background(Tema.fondo.ignoresSafeArea())
        .navigationTitle("Mi lista")
    }
}

struct Buscar: View {
    @State private var texto = ""
    @State private var peliculas: [Titulo] = []
    @State private var series: [Titulo] = []
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let error { Text(error).foregroundStyle(Tema.texto2).padding(16) }
                if !peliculas.isEmpty { FilaCarteles(nombre: "Películas", titulos: peliculas) }
                if !series.isEmpty { FilaCarteles(nombre: "Series", titulos: series) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
        }
        .background(Tema.fondo.ignoresSafeArea())
        .navigationTitle("Buscar")
        .searchable(text: $texto, placement: .navigationBarDrawer(displayMode: .always), prompt: "Películas, series y anime")
        .task(id: texto) { await buscar() }
    }

    private func buscar() async {
        error = nil
        let t = texto.limpio
        guard t.count > 1 else { peliculas = []; series = []; return }
        try? await Task.sleep(for: .milliseconds(350))
        if Task.isCancelled { return }
        do {
            async let p = TMDB.buscar(t, .pelicula)
            async let s = TMDB.buscar(t, .serie)
            let (a, b) = try await (p, s)
            peliculas = a
            series = b
            if a.isEmpty && b.isEmpty { error = "No hay nada con ese nombre." }
        } catch let e {
            if !Task.isCancelled { error = e.localizedDescription }
        }
    }
}

struct HistorialView: View {
    @EnvironmentObject private var almacen: Almacen
    @State private var texto = ""
    @State private var tipo: Tipo?

    private struct Mes: Identifiable {
        let mes: String
        var vistos: [Visto]
        var id: String { mes }
    }

    private var meses: [Mes] {
        let t = texto.normalizado
        var r: [Mes] = []
        for v in almacen.c.historial {
            if let tipo, v.pedido.titulo.tipo != tipo { continue }
            if !t.isEmpty && !v.pedido.titulo.nombre.normalizado.contains(t) { continue }
            let m = Fechas.mes(v.fecha)
            if r.last?.mes == m { r[r.count - 1].vistos.append(v) } else { r.append(Mes(mes: m, vistos: [v])) }
        }
        return r
    }

    var body: some View {
        List {
            Picker("Tipo", selection: $tipo) {
                Text("Todo").tag(Tipo?.none)
                Text("Películas").tag(Tipo?.some(.pelicula))
                Text("Series").tag(Tipo?.some(.serie))
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            ForEach(meses) { m in
                Section(m.mes) {
                    ForEach(m.vistos) { v in
                        NavigationLink(value: v.pedido.titulo) { fila(v) }
                            .swipeActions {
                                Button("No visto", role: .destructive) { almacen.quitarVez(v) }
                            }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Tema.fondo.ignoresSafeArea())
        .navigationTitle("Historial")
        .searchable(text: $texto, prompt: "Buscar en tu historial")
        .overlay {
            if almacen.c.historial.isEmpty { ContentUnavailableView("Nada todavía", systemImage: "clock", description: Text("Lo que veas o marques como visto aparecerá aquí.")) }
        }
    }

    private func fila(_ v: Visto) -> some View {
        HStack(spacing: 12) {
            Imagen(url: TMDB.imagen(v.pedido.titulo.poster, "w154")).frame(width: 44, height: 66).clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(v.pedido.titulo.nombre).font(.subheadline.weight(.semibold))
                if let e = v.pedido.etiqueta { Text([e, v.pedido.nombreEpisodio].compactMap { $0 }.joined(separator: " · ")).font(.caption) }
                Text(Fechas.corta(v.fecha) + ", " + Fechas.hora(v.fecha)).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct DescargasView: View {
    @EnvironmentObject private var descargas: Descargas
    @State private var viendo: Pedido?

    var body: some View {
        List {
            ForEach(descargas.lista) { d in
                fila(d)
                    .contentShape(Rectangle())
                    .onTapGesture { if d.estado == .completa { viendo = d.pedido } }
                    .swipeActions {
                        Button("Borrar", role: .destructive) { descargas.borrar(d) }
                    }
            }
            if descargas.ocupado > 0 {
                Text("Ocupan \(Textos.tamano(descargas.ocupado))").font(.footnote).foregroundStyle(.secondary).listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Tema.fondo.ignoresSafeArea())
        .navigationTitle("Descargas")
        .overlay {
            if descargas.lista.isEmpty {
                ContentUnavailableView("Nada descargado", systemImage: "arrow.down.circle", description: Text("Lo que descargues desde la ficha aparece aquí y se puede ver sin conexión."))
            }
        }
        .fullScreenCover(item: $viendo) { ReproductorView(pedido: $0) }
    }

    private func estado(_ d: Descarga) -> String {
        switch d.estado {
        case .cola: return "En cola"
        case .bajando: return d.total > 0 ? "\(Int(d.parte * 100)) % · \(Textos.tamano(d.bytes)) de \(Textos.tamano(d.total))" : "Bajando · \(Textos.tamano(d.bytes))"
        case .pausada: return "En pausa"
        case .fallida: return d.causa ?? "Ha fallado"
        case .completa: return Textos.tamano(d.total)
        }
    }

    private func fila(_ d: Descarga) -> some View {
        HStack(spacing: 12) {
            Imagen(url: TMDB.imagen(d.pedido.titulo.poster, "w154")).frame(width: 50, height: 75).clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 3) {
                Text(d.pedido.rotulo).font(.subheadline.weight(.semibold)).lineLimit(2)
                if !d.linea.isEmpty { Text(d.linea).font(.caption).foregroundStyle(.secondary) }
                Text(estado(d)).font(.caption).foregroundStyle(d.estado == .fallida ? Color.red : Color.secondary)
                if d.estado == .bajando || d.estado == .pausada { ProgressView(value: d.parte).tint(Tema.acento) }
            }
            Spacer()
            switch d.estado {
            case .bajando, .cola: icono("pause.circle", "Pausar") { descargas.pausar(d) }
            case .pausada, .fallida: icono("arrow.clockwise.circle", "Seguir descargando") { descargas.reanudar(d) }
            case .completa: icono("play.circle.fill", "Ver") { viendo = d.pedido }
            }
        }
    }

    private func icono(_ n: String, _ texto: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Image(systemName: n).font(.title2) }.buttonStyle(.borderless).accessibilityLabel(texto)
    }
}

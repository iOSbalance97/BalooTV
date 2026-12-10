import SwiftUI

extension Color {
    /// Un color para el modo oscuro y otro para el claro.
    init(oscuro: UInt32, claro: UInt32) {
        func c(_ h: UInt32) -> UIColor {
            UIColor(red: CGFloat(h >> 16 & 0xFF) / 255, green: CGFloat(h >> 8 & 0xFF) / 255, blue: CGFloat(h & 0xFF) / 255, alpha: 1)
        }
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? c(oscuro) : c(claro) })
    }
}

enum Tema {
    static let fondo = Color(oscuro: 0x0E0E10, claro: 0xF4F3F1)
    static let superficie = Color(oscuro: 0x1B1B1F, claro: 0xFFFFFF)
    static let acento = Color(oscuro: 0xC8762E, claro: 0xC8762E)
    static let nota = Color(oscuro: 0xF5C518, claro: 0xB98F00)
    static let texto2 = Color.primary.opacity(0.70)
    static let translucido = Color.primary.opacity(0.10)
}

struct Cartel: View {
    let titulo: Titulo
    var ancho: CGFloat? = 112
    @EnvironmentObject private var almacen: Almacen

    var body: some View {
        Imagen(url: TMDB.imagen(titulo.poster))
            .aspectRatio(2 / 3, contentMode: .fit)
            .frame(width: ancho)
            .overlay {
                if titulo.poster == nil { Text(titulo.nombre).font(.caption).multilineTextAlignment(.center).padding(6) }
            }
            .overlay(alignment: .topTrailing) {
                if almacen.visto(titulo.id) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.white, Color.green).padding(6)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .accessibilityLabel(titulo.nombre)
            .contextMenu { Acciones(titulo: titulo) }
    }
}

/// El menú de la pulsación larga sobre un título.
struct Acciones: View {
    let titulo: Titulo
    var episodios: [Episodio] = []
    @EnvironmentObject private var almacen: Almacen

    private var enCurso: Bool { almacen.seguirViendo.contains { $0.pedido.titulo.id == titulo.id } }

    var body: some View {
        let dentro = almacen.enLista(titulo)
        Button(dentro ? "Quitar de Mi lista" : "Añadir a Mi lista", systemImage: dentro ? "bookmark.slash" : "bookmark") { almacen.alternar(titulo) }
        if titulo.tipo == .pelicula {
            let vista = almacen.visto(titulo.id)
            Button(vista ? "Marcar como no vista" : "Marcar como vista", systemImage: vista ? "eye.slash" : "eye") {
                almacen.marcar(Pedido(titulo: titulo), !vista)
            }
        } else {
            Button("Marcar la serie entera vista", systemImage: "eye") { Task { await serie(true) } }
            Button("Marcar la serie como no vista", systemImage: "eye.slash") { Task { await serie(false) } }
        }
        if enCurso {
            Button("Quitar de Seguir viendo", systemImage: "xmark", role: .destructive) { almacen.quitarDeSeguir(titulo) }
        }
    }

    private func serie(_ si: Bool) async {
        var lista = episodios
        if lista.isEmpty { lista = await Episodios.de(titulo) }
        almacen.marcarSerie(titulo, lista, si)
    }
}

enum Episodios {
    /// Todos los episodios de una serie, como los numeran los addons (o TMDB, si Cinemeta no la tiene).
    static func de(_ t: Titulo, _ ficha: Ficha? = nil) async -> [Episodio] {
        var f = ficha
        if f == nil { f = try? await TMDB.ficha(t.tipo, t.tmdb) }
        guard let f else { return [] }
        var lista: [Episodio] = []
        if let imdb = f.imdb { lista = await Cinemeta.episodios(imdb) }
        if lista.isEmpty {
            for n in f.temporadas { lista += (try? await TMDB.temporada(t.tmdb, n.numero)) ?? [] }
        }
        return lista
    }
}

struct Imagen: View {
    let url: URL?

    var body: some View {
        Color.primary.opacity(0.06)
            .overlay {
                AsyncImage(url: url) { fase in
                    if let img = fase.image { img.resizable().scaledToFill() }
                }
            }
            .clipped()
    }
}

struct FilaCarteles: View {
    let nombre: String
    let titulos: [Titulo]
    var verTodo: VerTodo?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(nombre).font(.title3.bold())
                Spacer()
                if let verTodo {
                    NavigationLink(value: verTodo) { Text("Ver todo").font(.subheadline) }
                }
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(titulos) { t in
                        NavigationLink(value: t) { Cartel(titulo: t) }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
            .frame(height: 168)
        }
    }
}

struct Rejilla: View {
    let titulos: [Titulo]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
            ForEach(titulos) { t in
                NavigationLink(value: t) { Cartel(titulo: t, ancho: nil) }.buttonStyle(.plain)
            }
        }
        .padding(16)
    }
}

/// Una fila que se carga sola al aparecer.
struct FilaCatalogo: View {
    let fila: Fila
    var plataforma: Int?
    @State private var titulos: [Titulo]?
    @State private var error: String?

    var body: some View {
        Group {
            if let error {
                VStack(alignment: .leading, spacing: 6) {
                    Text(fila.nombre).font(.title3.bold())
                    Button("\(error) Toca para reintentar.") { Task { await cargar() } }
                        .font(.footnote).tint(Tema.acento)
                }
                .padding(.horizontal, 16)
            } else if let titulos {
                if !titulos.isEmpty { FilaCarteles(nombre: fila.nombre, titulos: titulos, verTodo: fila.aniList == nil ? VerTodo(fila: fila, plataforma: plataforma) : nil) }
            } else {
                FilaCarteles(nombre: fila.nombre, titulos: []).redacted(reason: .placeholder)
            }
        }
        .task(id: "\(fila.id)-\(plataforma ?? 0)") { await cargar() }
    }

    private func cargar() async {
        error = nil
        do {
            let a = try await Catalogo.cargar(fila, plataforma: plataforma)
            titulos = a
            // La segunda página alarga la fila; si falla, vale con la primera.
            if let b = try? await Catalogo.cargar(fila, plataforma: plataforma, pagina: 2) {
                let ya = Set(a.map { $0.id })
                titulos = a + b.filter { !ya.contains($0.id) }
            }
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch let e {
            error = e.localizedDescription
        }
    }
}

struct VerTodo: Hashable {
    let fila: Fila
    let plataforma: Int?
}

/// Una fila entera, en rejilla y sin fin.
struct VerTodoView: View {
    let que: VerTodo
    @State private var titulos: [Titulo] = []
    @State private var pagina = 0
    @State private var fin = false

    var body: some View {
        ScrollView {
            Rejilla(titulos: titulos)
            if !fin { ProgressView().padding(30).id(pagina).task { await mas() } }
        }
        .background(Tema.fondo.ignoresSafeArea())
        .navigationTitle(que.fila.nombre)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func mas() async {
        for _ in 0..<2 {
            guard let nuevos = try? await Catalogo.cargar(que.fila, plataforma: que.plataforma, pagina: pagina + 1) else { break }
            let ya = Set(titulos.map { $0.id })
            titulos += nuevos.filter { !ya.contains($0.id) }
            pagina += 1
            if nuevos.isEmpty || pagina >= 25 { fin = true; return }
        }
    }
}

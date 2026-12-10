import SwiftUI

struct Inicio: View {
    @EnvironmentObject private var almacen: Almacen

    private var filas: [Fila] {
        [Catalogo.peliculas[0], Catalogo.series[0], Catalogo.peliculas[1], Catalogo.series[1], Catalogo.filasAnime[0], Catalogo.peliculas[3], Catalogo.series[3]]
    }

    private func nombre(_ f: Fila) -> String {
        if f.anime { return "Anime de esta temporada" }
        return f.nombre + (f.tipo == .pelicula ? " · Películas" : " · Series")
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                if !almacen.seguirViendo.isEmpty { SeguirViendo(lista: almacen.seguirViendo) }
                ForEach(filas) { f in
                    FilaCatalogo(fila: Fila(id: f.id, nombre: nombre(f), tipo: f.tipo, orden: f.orden, extra: f.extra,
                                            estrenoDias: f.estrenoDias, temporadaAnime: f.temporadaAnime,
                                            tendencia: f.tendencia, anime: f.anime))
                }
            }
            .padding(.vertical, 12)
        }
        .background(Tema.fondo.ignoresSafeArea())
        .navigationTitle("BalooTV")
    }
}

struct SeguirViendo: View {
    let lista: [Progreso]
    @EnvironmentObject private var almacen: Almacen

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Seguir viendo").font(.title3.bold()).padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(lista) { p in
                        NavigationLink(value: p.pedido.titulo) { TarjetaEnCurso(p: p) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Quitar de Seguir viendo", systemImage: "xmark", role: .destructive) {
                                    almacen.olvidar(p.pedido.titulo)
                                }
                            }
                    }
                }
                .padding(.horizontal, 16)
            }
            .frame(height: 165)
        }
    }
}

struct TarjetaEnCurso: View {
    let p: Progreso

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Imagen(url: TMDB.imagen(p.pedido.titulo.fondo ?? p.pedido.titulo.poster, "w780"))
                .frame(width: 230, height: 129)
                .overlay(alignment: .bottom) {
                    ProgressView(value: p.parte).tint(Tema.acento).padding(8)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
            Text(p.pedido.rotulo).font(.footnote.weight(.medium)).lineLimit(1).frame(width: 230, alignment: .leading)
        }
    }
}

struct CatalogoView: View {
    @State private var portada = Portada.peliculas
    @State private var plataforma: Int?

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
                .background(elegido ? Color.white : Color.white.opacity(0.10), in: Capsule())
                .foregroundStyle(elegido ? Color.black : Color.white)
        }
        .buttonStyle(.plain)
    }
}

struct MiLista: View {
    @EnvironmentObject private var almacen: Almacen

    var body: some View {
        ScrollView {
            if almacen.lista.isEmpty {
                ContentUnavailableView("Tu lista está vacía", systemImage: "bookmark", description: Text("Guarda títulos desde su ficha."))
                    .padding(.top, 80)
            } else {
                Rejilla(titulos: almacen.lista)
            }
        }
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
        let t = texto.trimmingCharacters(in: .whitespaces)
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

struct Ajustes: View {
    @EnvironmentObject private var almacen: Almacen
    @AppStorage("claveTMDB") private var clave = ""
    @AppStorage("soloEspanol") private var soloEspanol = false
    @State private var direccion = ""
    @State private var ocupado = false
    @State private var mensaje: String?

    var body: some View {
        Form {
            Section {
                ForEach(almacen.addons) { a in
                    VStack(alignment: .leading) {
                        Text(a.nombre)
                        // Solo el sitio: el resto de la dirección puede llevar una clave.
                        Text(URL(string: a.base)?.host ?? "").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .onDelete { almacen.quitarAddons($0) }
                .onMove { almacen.moverAddons($0, $1) }
                TextField("Dirección del addon (manifest.json)", text: $direccion)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Button(ocupado ? "Comprobando…" : "Añadir addon") { Task { await anadir() } }
                    .disabled(ocupado || direccion.isEmpty)
                if let mensaje { Text(mensaje).font(.footnote).foregroundStyle(.secondary) }
            } header: {
                Text("Fuentes")
            } footer: {
                Text("BalooTV no trae contenido ni fuentes: reproduce lo que tú conectes y tengas derecho a ver.")
            }
            Section("Reproducción") {
                Toggle("Enseñar solo fuentes en español", isOn: $soloEspanol)
            }
            Section("TMDB") {
                SecureField("Clave de TMDB", text: $clave)
            }
            Section {
                Text("BalooTV para iOS, basada en BalooTV y NuvioTV. Licencia GPL-3.0. Usa la API de TMDB, pero TMDB no la respalda ni la certifica.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Tema.fondo.ignoresSafeArea())
        .navigationTitle("Ajustes")
        .toolbar { EditButton() }
    }

    private func anadir() async {
        ocupado = true
        defer { ocupado = false }
        do {
            let a = try await Addons.instalar(direccion)
            almacen.poner(a)
            direccion = ""
            mensaje = a.daEnlaces || a.daSubtitulos ? "\(a.nombre), añadido." : "\(a.nombre), añadido, pero no da vídeos ni subtítulos."
        } catch let e {
            mensaje = e.localizedDescription
        }
    }
}
